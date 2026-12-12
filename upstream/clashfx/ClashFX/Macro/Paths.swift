import Darwin
import Foundation

let kClashFXConfigFolderPath = "\(NSHomeDirectory())/.config/clashfx/"
let kConfigFolderPath = Paths.isWorkbenchEdition ? "\(NSHomeDirectory())/.config/clashwb/" : kClashFXConfigFolderPath
let kLegacyConfigFolderPath = "\(NSHomeDirectory())/.config/clash/"

let kDefaultConfigFilePath = "\(kConfigFolderPath)config.yaml"
let kProfileMixinFileName = ".profile_mixin.yaml"
let kICloudProfileMixinFileName = "Profile Mixin.yaml"
let kProfileMixinFilePath = "\(kConfigFolderPath)\(kProfileMixinFileName)"

enum Paths {
    static var isWorkbenchEdition: Bool {
        Bundle.main.object(forInfoDictionaryKey: "ClashWorkbenchEdition") as? Bool == true
    }

    // Both editions can recover the same system DNS state after a restart.
    static var sharedDNSSnapshotURL: URL {
        URL(fileURLWithPath: kClashFXConfigFolderPath, isDirectory: true).appendingPathComponent(".tun_dns_snapshot.json")
    }

    static func localConfigPath(for name: String) -> String {
        return "\(kConfigFolderPath)\(configFileName(for: name))"
    }

    static func configFileName(for name: String) -> String {
        return "\(name).yaml"
    }

    static var profileMixinPath: String {
        if !isWorkbenchEdition, ICloudManager.shared.useiCloud.value,
           var url = FileManager.default.url(forUbiquityContainerIdentifier: nil) {
            url.appendPathComponent("Documents")
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: nil)
            return iCloudProfileMixinURL(in: url).path
        }
        return kProfileMixinFilePath
    }

    static func iCloudProfileMixinURL(in documentsURL: URL) -> URL {
        documentsURL.appendingPathComponent(kICloudProfileMixinFileName)
    }

    static func legacyICloudProfileMixinURL(in documentsURL: URL) -> URL {
        documentsURL.appendingPathComponent(kProfileMixinFileName)
    }

    static func isProfileMixinFileName(_ fileName: String) -> Bool {
        fileName == kProfileMixinFileName || fileName == kICloudProfileMixinFileName
    }

    static func migrateFromLegacyIfNeeded() {
        guard !isWorkbenchEdition else { return }
        let fm = FileManager.default
        var isDir: ObjCBool = true

        guard !fm.fileExists(atPath: kConfigFolderPath, isDirectory: &isDir) else { return }
        guard fm.fileExists(atPath: kLegacyConfigFolderPath, isDirectory: &isDir), isDir.boolValue else { return }

        do {
            try fm.copyItem(atPath: kLegacyConfigFolderPath, toPath: kConfigFolderPath)
            NSLog("[ClashFX] Migrated config from %@ to %@", kLegacyConfigFolderPath, kConfigFolderPath)
        } catch {
            NSLog("[ClashFX] Config migration failed: %@", error.localizedDescription)
        }
    }

    static func prepareWorkbenchDirectory(iCloudDocuments: URL? = nil) throws {
        guard isWorkbenchEdition else { return }
        let applicationSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        try prepareWorkbenchDirectory(
            clashFXDirectory: URL(fileURLWithPath: kClashFXConfigFolderPath, isDirectory: true),
            workbenchDirectory: URL(fileURLWithPath: kConfigFolderPath, isDirectory: true),
            iCloudDocuments: iCloudDocuments,
            oldSubscriptions: applicationSupport?.appendingPathComponent("Clash Monitor/Subscriptions", isDirectory: true)
        )
    }

    static func prepareWorkbenchDirectory(
        clashFXDirectory: URL,
        workbenchDirectory: URL,
        iCloudDocuments: URL? = nil,
        oldSubscriptions: URL? = nil
    ) throws {
        if try workbenchDirectoryExists(at: workbenchDirectory) { return }

        let destination = workbenchDirectory.resolvingSymlinksInPath().standardizedFileURL
        for source in [clashFXDirectory, iCloudDocuments, oldSubscriptions].compactMap({ $0 }) {
            guard !destination.pathComponents.starts(with: source.resolvingSymlinksInPath().standardizedFileURL.pathComponents) else {
                throw CocoaError(.fileWriteInvalidFileName, userInfo: [NSURLErrorKey: workbenchDirectory])
            }
        }

        let fm = FileManager.default
        let parent = workbenchDirectory.deletingLastPathComponent()
        let staging = parent.appendingPathComponent(".clashwb-migration-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: parent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try fm.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: staging) }

        // An active iCloud profile takes precedence over an older local copy with the same name.
        if let cloud = iCloudDocuments, try itemType(at: cloud) == .typeDirectory {
            let mixin = staging.appendingPathComponent(kProfileMixinFileName)
            for name in [kICloudProfileMixinFileName, kProfileMixinFileName] {
                let source = cloud.appendingPathComponent(name)
                if try itemType(at: source) == .typeRegular {
                    try copyRegularFile(from: source, to: mixin)
                    if try itemType(at: mixin) == .typeRegular { break }
                }
            }
            try copyConfiguration(from: cloud, to: staging, root: .iCloud)
        }
        if try itemType(at: clashFXDirectory) == .typeDirectory {
            try copyConfiguration(from: clashFXDirectory, to: staging, root: .local)
        }
        if let oldSubscriptions, try itemType(at: oldSubscriptions) == .typeDirectory {
            try copySubscriptions(from: oldSubscriptions, to: staging)
        }

        // The new root appears only once the migration is complete. A concurrent launch can win
        // the rename, but can never have its directory or changes replaced by this launch.
        if renamex_np(staging.path, workbenchDirectory.path, UInt32(RENAME_EXCL)) != 0 {
            let error = errno
            if error == EEXIST, try workbenchDirectoryExists(at: workbenchDirectory) { return }
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(error), userInfo: [NSURLErrorKey: workbenchDirectory])
        }
    }

    private enum ConfigurationRoot {
        case local, iCloud
    }

    private static func copyConfiguration(from source: URL, to destination: URL, root: ConfigurationRoot? = nil) throws {
        let fm = FileManager.default
        let contents = try fm.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
        for item in contents where isPersistent(item.lastPathComponent, atRoot: root != nil) {
            let target = destination.appendingPathComponent(item.lastPathComponent)
            let targetType = try itemType(at: target)
            switch try itemType(at: item) {
            case .typeDirectory where targetType == nil || targetType == .typeDirectory:
                if targetType == nil {
                    try fm.createDirectory(at: target, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
                }
                try copyConfiguration(from: item, to: target)
            case .typeRegular where targetType == nil:
                if root == .iCloud, !isProfile(item) || isProfileMixinFileName(item.lastPathComponent) { continue }
                try copyRegularFile(from: item, to: target)
            default:
                continue
            }
        }
    }

    private static func copySubscriptions(from source: URL, to staging: URL) throws {
        let fm = FileManager.default
        let profiles = try fm.contentsOfDirectory(at: staging, includingPropertiesForKeys: nil)
        let target = staging.appendingPathComponent(".workbench-subscriptions", isDirectory: true)
        for profile in profiles where isProfile(profile) && profile.lastPathComponent.hasPrefix("Monitor - ") {
            let name = profile.lastPathComponent + ".json"
            let metadata = source.appendingPathComponent(name)
            guard try itemType(at: profile) == .typeRegular, try itemType(at: metadata) == .typeRegular else { continue }
            if try itemType(at: target) == nil {
                try fm.createDirectory(at: target, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            }
            try copyRegularFile(from: metadata, to: target.appendingPathComponent(name))
        }
    }

    private static func isProfile(_ url: URL) -> Bool {
        ["yaml", "yml"].contains(url.pathExtension.lowercased())
    }

    private static func isPersistent(_ name: String, atRoot: Bool) -> Bool {
        let lower = name.lowercased()
        if [".runtime", ".enhanced", ".source_config", ".tun_dns_snapshot", ".claude_lock_check",
            ".mihomo_core", "cache.db", "dashboard-old-", ".clashwb-migration-"].contains(where: lower.hasPrefix) {
            return false
        }
        if ["cache", ".cache", "caches", "logs", "locks", ".ds_store", ".workbench-subscriptions"].contains(lower) {
            return false
        }
        if atRoot, ["dashboard", "country.mmdb", "geosite.dat", "geoip.dat", "geoip.metadb", "geolite2-country.mmdb"].contains(lower) {
            return false
        }
        let ext = (lower as NSString).pathExtension
        return !["db", "db-wal", "db-shm", "db-journal", "sqlite", "sqlite3", "sqlite-wal", "sqlite-shm",
                 "sqlite3-wal", "sqlite3-shm", "lock", "log", "pid", "sock", "tmp", "icloud"].contains(ext)
            && !lower.contains(".log.")
    }

    private static func workbenchDirectoryExists(at url: URL) throws -> Bool {
        guard let type = try itemType(at: url) else { return false }
        guard type == .typeDirectory else {
            throw CocoaError(.fileWriteFileExists, userInfo: [NSURLErrorKey: url])
        }
        return true
    }

    private static func itemType(at url: URL) throws -> FileAttributeType? {
        do {
            return try FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            return nil
        }
    }

    private static func copyRegularFile(from source: URL, to destination: URL) throws {
        // If a legacy process replaces the file while we copy, do not follow a new symlink
        // or wait on a special file such as a FIFO.
        let input = open(source.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        if input < 0 {
            let error = errno
            if error == ENOENT || error == ELOOP { return }
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(error), userInfo: [NSURLErrorKey: source])
        }
        let reader = FileHandle(fileDescriptor: input, closeOnDealloc: true)
        defer { try? reader.close() }
        var metadata = stat()
        guard fstat(input, &metadata) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSURLErrorKey: source])
        }
        guard (metadata.st_mode & S_IFMT) == S_IFREG else { return }

        let output = open(destination.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, mode_t(0o600))
        guard output >= 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSURLErrorKey: destination])
        }
        let writer = FileHandle(fileDescriptor: output, closeOnDealloc: true)
        while let data = try reader.read(upToCount: 256 * 1024), !data.isEmpty {
            try writer.write(contentsOf: data)
        }
        try writer.close()
    }
}
