import Foundation
import Darwin

/// Workbench owns the in-process engine. Privileged host integration is optional.
/// Failure to inspect a prior installation must never be treated as proof of absence.
public enum WorkbenchRuntime {
    public static let bundleID = "io.github.raspberrysun.clashworkbench"
    public static let helperID = bundleID + ".Helper"
    public static let preservePrivateRoutesKey = "WorkbenchPreservePrivateRoutes"

    /// Only mirror exact RFC 1918 blocks already excluded from the system proxy.
    /// Never convert arbitrary domains, public prefixes or a default route into
    /// a system-wide bypass. Manual TUN exclusions are managed separately.
    public static func privateRouteExclusions(enabled: Bool, proxyExceptions: [String]) -> [String] {
        guard enabled else { return [] }
        let entries = Set(proxyExceptions.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) })
        return ["10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16"].filter(entries.contains)
    }

    public enum Launch: Equatable { case local, verifyPreviousSession }
    public enum PrivilegedAction: Equatable { case tunnel, recover }

    public static func plan(home: URL, library: URL = URL(fileURLWithPath: "/Library"),
                            pendingDNS: Bool, tunnelRequested: Bool, previouslyAuthorized: Bool) -> Launch {
        guard !pendingDNS, !tunnelRequested, !previouslyAuthorized else { return .verifyPreviousSession }
        let helper = library.appendingPathComponent("PrivilegedHelperTools/" + helperID).path
        let artifacts = [helper, helper + ".mihomo_core", helper + ".trust.plist",
                         library.appendingPathComponent("LaunchDaemons/" + helperID + ".plist").path,
                         home.appendingPathComponent(".tun_dns_snapshot.json").path]
        for path in artifacts {
            var info = stat()
            guard lstat(path, &info) == -1, errno == ENOENT else { return .verifyPreviousSession }
        }
        guard let entries = try? FileManager.default.contentsOfDirectory(atPath: home.path),
              !entries.contains(where: { $0.hasPrefix(".enhanced_config.") }) else {
            return .verifyPreviousSession
        }
        return .local
    }

    /// An upgrade can leave an incompatible helper and old generated YAMLs.
    /// Never use that helper for a privileged operation. A local-only handoff
    /// also requires an independent, read-only check for a live external core.
    public static func canStartLocalAfterUpgrade(
        home: URL, library: URL = URL(fileURLWithPath: "/Library"),
        pendingDNS: Bool, tunnelRequested: Bool, pendingProxyRestore: Bool
    ) -> Bool {
        return canStartLocalAfterUpgrade(
            home: home, library: library, pendingDNS: pendingDNS,
            tunnelRequested: tunnelRequested, pendingProxyRestore: pendingProxyRestore,
            coreAbsent: externalCoreAbsent
        )
    }

    // Only the runtime tests inject process evidence. The host always uses the kernel probe.
    static func canStartLocalAfterUpgrade(
        home: URL, library: URL = URL(fileURLWithPath: "/Library"),
        pendingDNS: Bool, tunnelRequested: Bool, pendingProxyRestore: Bool,
        coreAbsent: () -> Bool
    ) -> Bool {
        guard !pendingDNS, !tunnelRequested, !pendingProxyRestore else { return false }
        var info = stat()
        guard lstat(home.appendingPathComponent(".tun_dns_snapshot.json").path, &info) == -1,
              errno == ENOENT,
              let files = try? FileManager.default.contentsOfDirectory(atPath: home.path) else { return false }
        let helper = library.appendingPathComponent("PrivilegedHelperTools/" + helperID).path
        let installed = [helper, helper + ".mihomo_core", helper + ".trust.plist",
                         library.appendingPathComponent("LaunchDaemons/" + helperID + ".plist").path]
        for path in installed {
            if lstat(path, &info) == -1 {
                guard errno == ENOENT else { return false }
            } else if info.st_mode & S_IFMT != S_IFREG { return false }
        }
        for entry in files where entry.hasPrefix(".enhanced_config.") {
            guard lstat(home.appendingPathComponent(entry).path, &info) == 0,
                  info.st_mode & S_IFMT == S_IFREG else { return false }
        }
        return coreAbsent()
    }

    // KERN_PROC_ALL includes root-owned processes. Read only kernel names,
    // never command lines. Reject ambiguous, truncated helper/core names too.
    static func couldBeExternalCore(_ name: String) -> Bool {
        let binary = helperID + ".mihomo_core"
        return name.isEmpty || binary.hasPrefix(name) || name.hasSuffix("mihomo_core")
    }

    private static func externalCoreAbsent() -> Bool {
        var query: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        var size = 0
        let stride = MemoryLayout<kinfo_proc>.stride
        guard sysctl(&query, 4, nil, &size, nil, 0) == 0, size > 0 else { return false }
        var rows = [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 64)
        size = rows.count * stride
        let result = rows.withUnsafeMutableBytes { sysctl(&query, 4, $0.baseAddress, &size, nil, 0) }
        guard result == 0, size % stride == 0, size / stride <= rows.count else { return false }
        var sawInit = false, sawSelf = false
        for row in rows.prefix(size / stride) where row.kp_proc.p_pid > 0 {
            let pid = row.kp_proc.p_pid
            if pid == 1 { sawInit = true }
            if pid == getpid() { sawSelf = true }
            let name = withUnsafeBytes(of: row.kp_proc.p_comm) {
                String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self)
            }
            if couldBeExternalCore(name) { return false }
        }
        return sawInit && sawSelf
    }

    /// Keep UI state independent from the privileged helper's readiness.
    public enum State: Equatable {
        case starting, recovering, running, needsRecovery, failed, portsBusy([Int])
        public var notice: String? {
            switch self {
            case .starting, .running: return nil
            case .recovering: return "正在核对上次的隧道和 DNS 状态…"
            case .needsRecovery: return "无法确认上次的隧道或网络设置已恢复。重试时可能需要管理员授权，以检查随应用附带的辅助程序。"
            case .failed: return "内核启动失败。请检查配置文件和端口设置后重试。"
            case .portsBusy(let ports):
                let detail = ports.map(String.init).joined(separator: "、")
                return "代理端口 " + detail + " 已被占用。请在设置中更换端口或释放端口后重试。"
            }
        }
    }
}
