import Foundation
import Security
import SystemConfiguration

/// Network preferences only. No daemon, executable authorization, DNS or tunnel access.
/// The reference stays in this process. Obtaining it is always a user operation.
final class WorkbenchProxySession {
    private static let lock = NSLock()
    private static var active: WorkbenchProxySession?
    static var current: WorkbenchProxySession? {
        lock.lock()
        defer { lock.unlock() }
        return active
    }

    static func use(_ session: WorkbenchProxySession) {
        lock.lock()
        active = session
        lock.unlock()
    }

    private let authorization: AuthorizationRef
    private init(_ ref: AuthorizationRef) { authorization = ref }
    deinit { AuthorizationFree(authorization, []) }

    static func request(_ reply: @escaping (WorkbenchProxySession?, OSStatus) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            var ref: AuthorizationRef?
            let status = "system.preferences.network".withCString { name -> OSStatus in
                var item = AuthorizationItem(name: name, valueLength: 0, value: nil, flags: 0)
                return withUnsafeMutablePointer(to: &item) { pointer -> OSStatus in
                    var rights = AuthorizationRights(count: 1, items: pointer)
                    return AuthorizationCreate(&rights, nil, [.interactionAllowed, .extendRights, .preAuthorize], &ref)
                }
            }
            let session = ref.map { WorkbenchProxySession($0) }
            DispatchQueue.main.async { reply(status == errAuthorizationSuccess ? session : nil, status) }
        }
    }

    // The manager still owns serialization, snapshots, termination and readback.
    func client(httpPort: Int, socksPort: Int) -> SystemProxyHelperClient {
        SystemProxyHelperClient(
            getCurrentProxySetting: { reply in reply(Self.snapshot()) },
            enable: { port, socks, filter, exceptions, reply in
                reply(self.apply(.enable(Int(port), Int(socks), exceptions), filter: filter))
            },
            disable: { filter, reply in reply(self.apply(.disable(httpPort, socksPort), filter: filter)) },
            restore: { port, socks, info, filter, reply in
                reply(self.apply(.restore(Int(port), Int(socks), info), filter: filter))
            }
        )
    }

    typealias DictionaryValue = [String: Any]
    typealias Services = [String: DictionaryValue]
    enum Mutation {
        case enable(Int, Int, [String])
        case disable(Int, Int)
        case restore(Int, Int, DictionaryValue)
    }
    struct Change {
        let id: String
        let before: DictionaryValue?
        let after: DictionaryValue?
    }
    enum Failure: Error { case invalid, busy, unavailable, changed, write, verify }

    private static func services(_ preferences: SCPreferences) throws -> Services {
        guard let services = SCPreferencesGetValue(preferences, kSCPrefNetworkServices) as? Services,
              !services.isEmpty else { throw Failure.unavailable }
        return services
    }

    static func snapshot() -> DictionaryValue {
        guard let preferences = SCPreferencesCreate(nil, "Clash Workbench" as CFString, nil),
              let services = try? services(preferences) else {
            return [SystemProxyOperationPolicy.captureErrorKey: "Cannot read system proxy settings"]
        }
        var result: DictionaryValue = [SystemProxyOperationPolicy.capturedServiceIDsKey: Array(services.keys)]
        for (id, service) in services {
            if let proxy = service["Proxies"] as? DictionaryValue { result[id] = proxy }
        }
        return result
    }

    private static func equal(_ lhs: DictionaryValue?, _ rhs: DictionaryValue?) -> Bool {
        guard let lhs, let rhs else { return lhs == nil && rhs == nil }
        return NSDictionary(dictionary: lhs).isEqual(to: rhs)
    }

    /// Compute changes separately so cancellation, bypass preservation and
    /// ownership checks can be tested without changing the runner's network.
    static func changes(_ operation: Mutation, in services: Services, filter: Bool) throws -> [Change] {
        var changes: [Change] = []
        var eligible = false
        for (id, service) in services {
            guard !id.isEmpty, !id.contains("/") else { throw Failure.invalid }
            let interface = service["Interface"] as? DictionaryValue
            let hardware = interface?["Hardware"] as? String ?? ""
            if filter && !["AirPort", "Wi-Fi", "Ethernet"].contains(hardware) { continue }
            eligible = true
            let previous = service["Proxies"] as? DictionaryValue
            if service["Proxies"] != nil && previous == nil { throw Failure.invalid }
            var target: DictionaryValue?
            switch operation {
            case let .enable(http, socks, exceptions):
                guard (1...65535).contains(http), (1...65535).contains(socks) else { throw Failure.invalid }
                var value = previous ?? [:]
                let original = value["ExceptionsList"] as? [String] ?? []
                var seen = Set<String>()
                value["ExceptionsList"] = (original + exceptions).filter { seen.insert($0.lowercased()).inserted }
                for key in ["HTTP", "HTTPS", "SOCKS"] {
                    value[key + "Enable"] = 1
                    value[key + "Proxy"] = "127.0.0.1"
                    value[key + "Port"] = key == "SOCKS" ? socks : http
                }
                value["ExcludeSimpleHostnames"] = 1
                value["ProxyAutoConfigEnable"] = 0
                value["ProxyAutoDiscoveryEnable"] = 0
                target = value
            case let .disable(http, socks):
                guard var value = previous,
                      SystemProxyOperationPolicy.matchesActiveSystemProxy(value, httpPort: http, socksPort: socks)
                else { continue }
                for key in ["HTTPEnable", "HTTPSEnable", "SOCKSEnable"] { value[key] = 0 }
                target = value
            case let .restore(http, socks, snapshot):
                let captured = snapshot[SystemProxyOperationPolicy.capturedServiceIDsKey] as? [String] ?? []
                guard captured.contains(id) || snapshot[id] != nil else { continue }
                target = snapshot[id] as? DictionaryValue
                if snapshot[id] != nil && target == nil { throw Failure.invalid }
                if equal(previous, target) { continue }
                guard let live = previous,
                      SystemProxyOperationPolicy.matchesActiveSystemProxy(live, httpPort: http, socksPort: socks)
                else { throw Failure.changed }
            }
            if !equal(previous, target) { changes.append(Change(id: id, before: previous, after: target)) }
        }
        if !eligible { throw Failure.unavailable }
        return changes
    }

    private static func stage(_ changes: [Change], in prefs: SCPreferences, rollback: Bool) throws {
        for change in changes {
            let path = ("/NetworkServices/" + change.id + "/Proxies") as CFString
            if let value = rollback ? change.before : change.after {
                guard SCPreferencesPathSetValue(prefs, path, value as CFDictionary) else { throw Failure.write }
            } else if SCPreferencesPathGetValue(prefs, path) != nil {
                guard SCPreferencesPathRemoveValue(prefs, path) else { throw Failure.write }
            }
        }
    }

    private func apply(_ operation: Mutation, filter: Bool) -> String? {
        do {
            guard let prefs = SCPreferencesCreateWithAuthorization(nil, "Clash Workbench" as CFString, nil, authorization)
            else { throw Failure.unavailable }
            guard SCPreferencesLock(prefs, false) else { throw Failure.busy }
            defer { SCPreferencesUnlock(prefs) }
            let changes = try Self.changes(operation, in: Self.services(prefs), filter: filter)
            if changes.isEmpty { return nil }
            try Self.stage(changes, in: prefs, rollback: false)
            guard SCPreferencesCommitChanges(prefs) else { throw Failure.write }
            do {
                guard SCPreferencesApplyChanges(prefs) else { throw Failure.write }
                SCPreferencesSynchronize(prefs)
                let result = try Self.services(prefs)
                guard changes.allSatisfy({ Self.equal(result[$0.id]?["Proxies"] as? DictionaryValue, $0.after) })
                else { throw Failure.verify }
            } catch {
                // Still holding the same preferences lock. Revert only the entries we wrote.
                try Self.stage(changes, in: prefs, rollback: true)
                guard SCPreferencesCommitChanges(prefs), SCPreferencesApplyChanges(prefs) else {
                    return "Network preferences rollback could not be confirmed"
                }
                throw error
            }
            return nil
        } catch {
            return "System proxy transaction failed: \(error)"
        }
    }
}

/// App-only wiring. This source is deliberately excluded from the unhosted tests.
extension SystemProxyManager {
    static let shared = SystemProxyManager(dependencies: SystemProxyDependencies(
        defaults: .standard,
        helper: { failure in
            if let session = WorkbenchProxySession.current {
                let config = ConfigManager.shared.currentConfig
                return session.client(httpPort: config?.usedHttpPort ?? 0, socksPort: config?.usedSocksPort ?? 0)
            }
            guard PrivilegedHelperManager.shared.isHelperCheckFinished.value,
                  let remote = PrivilegedHelperManager.shared.helper(failture: failure) else { return nil }
            return SystemProxyHelperClient(
                getCurrentProxySetting: { reply in remote.getCurrentProxySetting { reply($0) } },
                enable: { port, socks, filter, ignore, reply in
                    remote.enableProxy(withPort: port, socksPort: socks, pac: nil,
                                       filterInterface: filter, ignoreList: ignore, error: reply)
                },
                disable: { filter, reply in remote.disableProxy(withFilterInterface: filter, reply: reply) },
                restore: { port, socks, info, filter, reply in
                    remote.restoreProxy(withCurrentPort: port, socksPort: socks, info: info,
                                        filterInterface: filter, error: reply)
                }
            )
        },
        currentPorts: {
            (ConfigManager.shared.currentConfig?.usedHttpPort ?? 0,
             ConfigManager.shared.currentConfig?.usedSocksPort ?? 0)
        },
        shouldSuspend: { SSIDSuspendTool.shared.shouldSuspend() },
        disableRestoreProxy: { Settings.disableRestoreProxy },
        filterInterface: { Settings.filterInterface },
        proxyIgnoreList: { Settings.proxyIgnoreList },
        liveSystemPointsToClashFX: {
            SystemProxyOperationPolicy.isClashFXOwnedSnapshot(
                ["active": NetworkChangeNotifier.getRawProxySetting()],
                httpPort: ConfigManager.shared.currentConfig?.usedHttpPort ?? 0,
                socksPort: ConfigManager.shared.currentConfig?.usedSocksPort ?? 0
            )
        },
        canControlRuntime: { AppDelegate.shared.ownsRuntimeControl }
    ))
}
