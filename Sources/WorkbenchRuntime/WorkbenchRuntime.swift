import Foundation
import Darwin

/// Workbench owns the in-process engine. Privileged host integration is optional.
/// Failure to inspect a prior installation must never be treated as proof of absence.
public enum WorkbenchRuntime {
    public static let bundleID = "io.github.raspberrysun.clashworkbench"
    public static let helperID = bundleID + ".Helper"
    public enum Launch: Equatable { case local, verifyPreviousSession }
    public enum PrivilegedAction: Equatable { case systemProxy, tunnel, recover }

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

    /// Keep UI state independent from the privileged helper's readiness.
    public enum State: Equatable {
        case starting, recovering, running, needsRecovery, failed, portsBusy([Int])
        public var notice: String? {
            switch self {
            case .starting, .running: return nil
            case .recovering: return "正在核对上次的隧道和 DNS 状态…"
            case .needsRecovery: return "上次的网络状态尚未确认。请检查 Workbench 辅助程序后重试。"
            case .failed: return "内核启动失败。请检查配置文件和端口设置后重试。"
            case .portsBusy(let ports):
                let detail = ports.map(String.init).joined(separator: "、")
                return "代理端口 " + detail + " 已被占用。请在设置中更换端口或释放端口后重试。"
            }
        }
    }
}
