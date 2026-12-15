"""Compile the real button action with fake authorization, and the real preference planner with fixtures."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
app = root / "Platforms/macOS/ClashFX"
delegate = (app / "AppDelegate.swift").read_text()
live = (app / "General/Managers/SystemProxyManager+Live.swift").read_text()
manager = (app / "General/Managers/SystemProxyManager.swift").read_text()
policy = (app / "General/Utils/SystemProxyOperationPolicy.swift").read_text()
action = delegate.split("@IBAction func actionSetSystemProxy", 1)[1].split("    private func performSystemProxyToggle()", 1)[0]
action = "func actionSetSystemProxy" + action
assert "case .toggleSystemProxy: self.actionSetSystemProxy(nil)" in delegate
assert "authorizeWorkbenchIfNeeded(.systemProxy)" not in delegate
assert "showInstallHelperAlert" not in action and "requestAuthorization" not in action
assert "authorizeWorkbenchIfNeeded(.tunnel)" in delegate and "authorizeWorkbenchIfNeeded(.recover)" in delegate
assert "system.preferences.network" in live and "kAuthorizationRightExecute" not in live
assert "SCPreferencesCreateWithAuthorization" in live and "session.client(" in live
button = """
import Foundation
import Security
class Flag { var value = false }
class ConfigManager {
    static let shared = ConfigManager()
    static var selectConfigName = "example"
    var proxyPortAutoSet = false, isRunning = true
    let isProxySetByOtherVariable = Flag()
}
enum Settings { static var claudeProxyLockEnabled = false }
enum RemoteControlManager { static var selectConfig: String? }
class PrivilegedHelperManager {
    static let shared = PrivilegedHelperManager()
    let isHelperCheckFinished = Flag()
}
class WorkbenchProxySession {
    static var current: WorkbenchProxySession?
    static var calls = 0
    static var completion: ((WorkbenchProxySession?,OSStatus) -> Void)?
    static func request(_ reply: @escaping (WorkbenchProxySession?, OSStatus) -> Void) {
        calls += 1
        completion = reply
    }
    static func use(_ s: WorkbenchProxySession) { current = s }
}
class Host {
    var ownsRuntimeControl = true, isConfigUpdating = false, isEnhancedModeTransitionInProgress = false
    var userSystemProxyChangeInProgress = false, isTerminating = false, isRestarting = false
    var claudeLockChange: String?, systemProxyNotice: String?
    var isCoreConfigSnapshotVerified = true, runtimeCoreSessionID = 1, enhancedModeGeneration = 0
    var count = 0
    func performSystemProxyToggle() { count += 1 }
    func presentClaudeProxyLockProtectionNotice() { fatalError() }
""" + action + """
}
let host = Host()
host.actionSetSystemProxy(nil)
host.actionSetSystemProxy(nil)
precondition(WorkbenchProxySession.calls == 1 && host.count == 0)
WorkbenchProxySession.completion?(nil, errAuthorizationCanceled)
precondition(host.count == 0 && host.systemProxyNotice != nil && WorkbenchProxySession.current == nil)
host.actionSetSystemProxy(nil)
host.runtimeCoreSessionID += 1
WorkbenchProxySession.completion?(WorkbenchProxySession(), 0)
precondition(host.count == 0 && WorkbenchProxySession.current == nil)
host.actionSetSystemProxy(nil)
WorkbenchProxySession.completion?(WorkbenchProxySession(), 0)
precondition(WorkbenchProxySession.current != nil && host.count == 1)
WorkbenchProxySession.current = nil
PrivilegedHelperManager.shared.isHelperCheckFinished.value = true
host.actionSetSystemProxy(nil)
precondition(host.count == 2 && WorkbenchProxySession.calls == 3)
print("PASS system proxy button: no installer dependency, deny, stale approval, allow, double-click and verified helper reuse")
"""

planner = manager.split("struct SystemProxyDependencies", 1)[0] + policy + "\n" + live.split("/// App-only wiring.", 1)[0] + """
typealias Native = WorkbenchProxySession
let prior: [String: Any] = ["ExceptionsList": ["intranet.example", "localhost"], "ProxyAutoConfigEnable": 1]
var services: Native.Services = [
    "wifi": ["Interface": ["Hardware": "AirPort"], "Proxies": prior],
    "vpn": ["Interface": ["Hardware": "VPN"]],
    "lan": ["Interface": ["Hardware": "Ethernet"]]
]
let operation = Native.Mutation.enable(7890, 7890, ["localhost", "example.local"])
let changes = try Native.changes(operation, in: services, filter: true)
precondition(Set(changes.map { $0.id }) == Set(["wifi", "lan"]))
for c in changes { services[c.id]?["Proxies"] = c.after }
let active = services["wifi"]!["Proxies"] as! [String: Any]
precondition(SystemProxyOperationPolicy.matchesActiveSystemProxy(active, httpPort: 7890, socksPort: 7890))
precondition(active["ExceptionsList"] as? [String] == ["intranet.example", "localhost", "example.local"])
let snapshot: [String: Any] = [SystemProxyOperationPolicy.capturedServiceIDsKey: ["wifi", "lan"], "wifi": prior]
let restore = Native.Mutation.restore(7890, 7890, snapshot)
let restored = try Native.changes(restore, in: services, filter: true)
precondition(restored.count == 2 && restored.contains { $0.id == "lan" && $0.after == nil })
precondition(restored.contains { $0.id == "wifi" && NSDictionary(dictionary: prior).isEqual(to: $0.after!) })
let otherPort = try Native.changes(.disable(7891, 7891), in: services, filter: true)
precondition(otherPort.isEmpty)
services["wifi"]?["Proxies"] = ["HTTPProxy":"unrelated.example"]
do { _ = try Native.changes(restore, in: services, filter: true); fatalError("overwriting external settings") }
catch Native.Failure.changed {}
// Retry after another client has restored the original settings. Service order
// is immaterial. Missing keys, a changed proxy or an incomplete read must block.
typealias Gate = SystemProxyOperationPolicy
let ids = Gate.capturedServiceIDsKey
let same: [String: Any] = [ids: ["lan", "wifi"], "wifi": prior]
precondition(Gate.alreadyRestoredAtStartup(saved: snapshot, live: same))
for invalid: [String: Any] in [
    [:], [Gate.captureErrorKey: "unavailable"], [ids: [String]()], [ids: ["wifi"], "wifi": prior],
    [ids: ["wifi","lan","extra"], "wifi": prior], [ids: ["wifi","lan","wifi"], "wifi": prior],
    [ids: ["wifi","lan"], "wifi": active], [ids: ["wifi","lan"], "wifi": prior, "lan": [:]],
    [ids: ["wifi","lan"], "wifi": prior, Gate.captureErrorKey: "partial"],
    [ids: ["wifi","lan"], "wifi": "malformed"]
] {
    precondition(!Gate.alreadyRestoredAtStartup(saved: snapshot, live: invalid))
    precondition(!Gate.alreadyRestoredAtStartup(saved: invalid, live: same))
}
print("PASS startup recovery: restored settings, active proxy, changed services and incomplete snapshots")
print("PASS native proxy plan: 7890, bypass merge, VPN isolation, snapshot restore, external changes")
"""
with tempfile.TemporaryDirectory() as temp:
    for case, source in [("proxyButton",button), ("proxyPlan",planner)]:
        main = Path(temp) / "main.swift"
        main.write_text(source)
        executable = Path(temp) / case
        subprocess.run(["swiftc", str(main), "-o", str(executable)], check=True)
        subprocess.run([str(executable)], check=True)
