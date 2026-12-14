import Foundation

// Paths is compiled without the UI, user preferences or a live iCloud container.
private struct Flag { let value = false }
struct ICloudManager {
    static let shared = ICloudManager()
    fileprivate let useiCloud = Flag()
}

func checkState() throws {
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
    try Paths.prepareWorkbenchDirectory(clashFXDirectory: old, workbenchDirectory: target, oldSubscriptions: subscriptions)
    for name in excluded + ["alias.yaml"] {
        precondition(!fm.fileExists(atPath: target.appendingPathComponent(name).path))
    }
    let migrated = target.appendingPathComponent(profile)
    let contents = try Data(contentsOf: migrated)
    precondition(contents == payload)
    precondition(fm.fileExists(atPath: target.appendingPathComponent(".profile_mixin.yaml").path))
    precondition(fm.fileExists(atPath: target.appendingPathComponent(".workbench-subscriptions/" + profile + ".json").path))
    try Data("modified".utf8).write(to: migrated)
    try Paths.prepareWorkbenchDirectory(clashFXDirectory: old, workbenchDirectory: target)
    let kept = try Data(contentsOf: migrated)
    let untouched = try Data(contentsOf: old.appendingPathComponent(profile))
    precondition(kept == Data("modified".utf8) && untouched == payload)
    precondition(Paths.dnsSnapshotURL.deletingLastPathComponent().lastPathComponent == "clashwb")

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
