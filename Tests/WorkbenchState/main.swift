import Foundation

// Paths is compiled without the UI, user preferences or a live iCloud container.
struct Flag { let value = false }
struct ICloudManager {
    static let shared = ICloudManager()
    let useiCloud = Flag()
}

func checkState() throws {
    let exceptions = ["10.0.0.0/8", "10.0.0.0/8", " 192.168.0.0/16 ", "172.16.0.0/12",
                      "0.0.0.0/0", "10.0.0.0/7", "203.0.113.0/24", "office.example", "*.local"]
    precondition(WorkbenchRuntime.privateRouteExclusions(enabled: false, proxyExceptions: exceptions).isEmpty)
    precondition(WorkbenchRuntime.privateRouteExclusions(enabled: true, proxyExceptions: exceptions)
                 == ["10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16"])
    precondition(WorkbenchRuntime.privateRouteExclusions(enabled: true, proxyExceptions: ["10.0.0.0/8"])
                 == ["10.0.0.0/8"])
    precondition(WorkbenchRuntime.privateRouteExclusions(enabled: true, proxyExceptions: []).isEmpty)

    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let old = root.appendingPathComponent("source", isDirectory: true)
    let target = root.appendingPathComponent("target", isDirectory: true)
    let subscriptions = root.appendingPathComponent("metadata", isDirectory: true)
    defer { try? fm.removeItem(at: root) }
    for directory in [old, subscriptions] {
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
    }
    let profile = "Monitor - Sample.yaml"
    let payload = Data("mode: rule\n".utf8)
    let excluded = [".runtime.yaml", ".tun_dns_snapshot.json", "cache.db", "core.log", "runtime.lock"]
    for name in [profile, ".profile_mixin.yaml"] + excluded {
        try payload.write(to: old.appendingPathComponent(name))
    }
    try Data("{}".utf8).write(to: subscriptions.appendingPathComponent(profile + ".json"))
    try fm.createSymbolicLink(at: old.appendingPathComponent("alias.yaml"), withDestinationURL: old.appendingPathComponent(profile))
    try Paths.prepareWorkbenchDirectory(importDirectory: old, workbenchDirectory: target, oldSubscriptions: subscriptions)
    for name in excluded + ["alias.yaml"] {
        precondition(!fm.fileExists(atPath: target.appendingPathComponent(name).path))
    }
    let migrated = target.appendingPathComponent(profile)
    let contents = try Data(contentsOf: migrated)
    precondition(contents == payload)
    precondition(fm.fileExists(atPath: target.appendingPathComponent(".profile_mixin.yaml").path))
    precondition(fm.fileExists(atPath: target.appendingPathComponent(".workbench-subscriptions/" + profile + ".json").path))
    try Data("modified".utf8).write(to: migrated)
    try Paths.prepareWorkbenchDirectory(importDirectory: old, workbenchDirectory: target)
    let kept = try Data(contentsOf: migrated)
    let untouched = try Data(contentsOf: old.appendingPathComponent(profile))
    precondition(kept == Data("modified".utf8) && untouched == payload)
    precondition(Paths.dnsSnapshotURL.deletingLastPathComponent().lastPathComponent == "clashwb")

    // A brand new installation must not inspect or import any neighbouring profile.
    let local = root.appendingPathComponent("local")
    let library = root.appendingPathComponent("Library")
    try fm.createDirectory(at: library, withIntermediateDirectories: true)
    try Paths.prepareWorkbenchDirectory(workbenchDirectory: local)
    let cleanFiles = try fm.contentsOfDirectory(atPath: local.path)
    precondition(cleanFiles.isEmpty)
    func plan(dns: Bool = false, tunnel: Bool = false, known: Bool = false) -> WorkbenchRuntime.Launch {
        WorkbenchRuntime.plan(home: local, library: library, pendingDNS: dns,
                              tunnelRequested: tunnel, previouslyAuthorized: known)
    }
    precondition(plan() == .local)
    precondition(plan(dns: true) == .verifyPreviousSession)
    precondition(plan(tunnel: true) == .verifyPreviousSession)
    precondition(plan(known: true) == .verifyPreviousSession)
    let tools = library.appendingPathComponent("PrivilegedHelperTools")
    try fm.createDirectory(at: tools, withIntermediateDirectories: true)
    let unrelated = tools.appendingPathComponent("other.Helper")
    try payload.write(to: unrelated)
    precondition(plan() == .local)
    for flag in [local.appendingPathComponent(".tun_dns_snapshot.json"),
                 local.appendingPathComponent(".enhanced_config.test.yaml"),
                 tools.appendingPathComponent(WorkbenchRuntime.helperID),
                 tools.appendingPathComponent(WorkbenchRuntime.helperID + ".trust.plist"),
                 tools.appendingPathComponent(WorkbenchRuntime.helperID + ".mihomo_core"),
                 library.appendingPathComponent("LaunchDaemons/" + WorkbenchRuntime.helperID + ".plist")] {
        try fm.createDirectory(at: flag.deletingLastPathComponent(), withIntermediateDirectories: true)
        try payload.write(to: flag)
        precondition(plan() == .verifyPreviousSession)
        try fm.removeItem(at: flag)
        precondition(plan() == .local)
    }
    let broken = tools.appendingPathComponent(WorkbenchRuntime.helperID)
    func fallback(dns: Bool = false, tunnel: Bool = false, proxy: Bool = false, absent: Bool = true) -> Bool {
        WorkbenchRuntime.canStartLocalAfterUpgrade(home: local, library: library, pendingDNS: dns,
            tunnelRequested: tunnel, pendingProxyRestore: proxy, coreAbsent: { absent })
    }
    let staleProfile = local.appendingPathComponent(".enhanced_config.previous.yaml")
    try payload.write(to: staleProfile)
    try payload.write(to: broken)
    precondition(plan(known: true) == .verifyPreviousSession && fallback())
    precondition(!fallback(dns: true) && !fallback(tunnel: true) && !fallback(proxy: true))
    precondition(!fallback(absent: false))
    let journal = local.appendingPathComponent(".tun_dns_snapshot.json")
    try payload.write(to: journal)
    precondition(!fallback())
    try fm.removeItem(at: journal)
    try fm.removeItem(at: broken)
    try fm.removeItem(at: staleProfile)
    precondition(WorkbenchRuntime.couldBeExternalCore("io.github.raspbe"))
    precondition(WorkbenchRuntime.couldBeExternalCore(WorkbenchRuntime.helperID + ".mihomo_core"))
    precondition(WorkbenchRuntime.couldBeExternalCore("mihomo_core"))
    precondition(!WorkbenchRuntime.couldBeExternalCore("ClashWorkbench"))
    try fm.createSymbolicLink(at: broken, withDestinationURL: local.appendingPathComponent("absent"))
    precondition(!fallback())
    precondition(plan() == .verifyPreviousSession)
    try fm.removeItem(at: broken)
    let busy = PortConflictParser.ports(in: "Proxy port handoff timed out before bind readiness was confirmed for 17890/tcp, 17890/udp, 7890/tcp.")
    precondition(busy == [17890, 7890])
    precondition(WorkbenchRuntime.State.portsBusy(busy).notice?.contains("17890") == true)
    precondition(WorkbenchRuntime.State.running.notice == nil)
    print("Clean start, no implicit import, recovery journals, helper ownership and port conflicts passed.")

    let lock = root.appendingPathComponent("locks/runtime.lock")
    let first = RuntimeControlLease(lockURL: lock)
    let second = RuntimeControlLease(lockURL: lock)
    guard case .occupied = first.acquire(existingOwner: { 99 }) else { fatalError("Legacy owner ignored") }
    guard case .acquired = first.acquire(existingOwner: { nil }) else { fatalError("Lock unavailable") }
    guard case .occupied = second.acquire(existingOwner: { nil }) else { fatalError("Double acquisition") }
    first.release()
    guard case .acquired = second.acquire(existingOwner: { nil }) else { fatalError("Lock not released") }
    second.release()

    for arch in ["arm64", "x86_64"] {
        let name = "Clash-Workbench-macOS-\(arch).zip"
        let feed = Data("""
            [{"tag_name":"v0.1.4-preview","draft":false,"prerelease":true,
              "assets":[{"name":"\(name)","state":"uploaded","size":123}]}]
            """.utf8)
        let update = try WorkbenchUpdateChecker.selectUpdate(in: feed, installedVersion: "v0.1.3-preview", architecture: arch)
        precondition(update?.downloadURL.lastPathComponent == name)
        let same = try WorkbenchUpdateChecker.selectUpdate(in: feed, installedVersion: "v0.1.4-preview", architecture: arch)
        precondition(same == nil)
        let other = try WorkbenchUpdateChecker.selectUpdate(in: feed, installedVersion: "v0.1.3-preview", architecture: arch == "arm64" ? "x86_64" : "arm64")
        precondition(other == nil)
    }
    print("Migration, launch ownership, DNS isolation and both release architectures passed.")
}
try checkState()
