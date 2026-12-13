import Darwin
import Foundation

public struct WorkbenchUpdate: Sendable {
    public let version: String
    public let pageURL: URL
    public let downloadURL: URL
}

public enum WorkbenchUpdateChecker {
    public enum CheckError: Error {
        case missingInstalledVersion
        case invalidResponse
        case httpStatus(Int)
    }

    private static let releaseFeed = URL(string: "https://api.github.com/repos/RaspberrySun/clash-workbench/releases?per_page=30")!
    private static let project = URL(string: "https://github.com/RaspberrySun/clash-workbench")!
    public static var releasesURL: URL { project.appendingPathComponent("releases") }

    public static var installedVersion: String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "ClashWorkbenchVersion") as? String,
              Version(value) != nil else { return nil }
        return value
    }

    public static func check() async throws -> WorkbenchUpdate? {
        guard let installedVersion else { throw CheckError.missingInstalledVersion }
        #if arch(arm64)
        let architecture = "arm64"
        #elseif arch(x86_64)
        var translated: Int32 = 0
        var length = MemoryLayout.size(ofValue: translated)
        sysctlbyname("sysctl.proc_translated", &translated, &length, nil, 0)
        let architecture = translated == 1 ? "arm64" : "x86_64"
        #else
        #error("Workbench release checks require a supported macOS architecture")
        #endif

        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 12
        let session = URLSession(configuration: configuration, delegate: ReleaseFeedDelegate(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        var request = URLRequest(url: releaseFeed)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Clash-Workbench", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.url == releaseFeed else {
            throw CheckError.invalidResponse
        }
        guard http.statusCode == 200 else { throw CheckError.httpStatus(http.statusCode) }
        return try selectUpdate(in: data, installedVersion: installedVersion, architecture: architecture)
    }

    static func selectUpdate(in data: Data, installedVersion: String, architecture: String) throws -> WorkbenchUpdate? {
        guard let installed = Version(installedVersion) else { throw CheckError.missingInstalledVersion }
        guard architecture == "arm64" || architecture == "x86_64" else { throw CheckError.invalidResponse }
        let assetName = "Clash-Workbench-macOS-\(architecture).zip"
        let releases = try JSONDecoder().decode([Release].self, from: data)
        let candidates = releases.compactMap { release -> (Version, WorkbenchUpdate)? in
            guard !release.draft,
                  let version = Version(release.tag), installed < version,
                  release.prerelease == !version.prerelease.isEmpty,
                  !release.prerelease || !installed.prerelease.isEmpty,
                  release.assets.contains(where: { $0.name == assetName && $0.state == "uploaded" && $0.size > 0 })
            else { return nil }

            return (version, WorkbenchUpdate(
                version: release.tag,
                pageURL: releasesURL.appendingPathComponent("tag").appendingPathComponent(release.tag),
                downloadURL: releasesURL.appendingPathComponent("download").appendingPathComponent(release.tag)
                    .appendingPathComponent(assetName)
            ))
        }
        return candidates.max { $0.0 < $1.0 }?.1
    }

    private struct Release: Decodable {
        struct Asset: Decodable {
            let name: String
            let state: String
            let size: Int
        }

        let tag: String
        let draft: Bool
        let prerelease: Bool
        let assets: [Asset]

        enum CodingKeys: String, CodingKey {
            case tag = "tag_name"
            case draft, prerelease, assets
        }
    }

    private final class ReleaseFeedDelegate: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    private struct Version: Comparable {
        let numbers: [Substring]
        let prerelease: [Substring]

        init?(_ value: String) {
            let tag = value.first == "v" ? value.dropFirst() : value[...]
            let build = tag.split(separator: "+", omittingEmptySubsequences: false)
            guard build.count <= 2,
                  build.count == 1 || Self.identifiers(build[1]).allSatisfy(Self.isIdentifier) else { return nil }

            let core = build[0].split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
            let numbers = Self.identifiers(core[0])
            let prerelease = core.count == 2 ? Self.identifiers(core[1]) : []
            guard numbers.count == 3, numbers.allSatisfy(Self.isVersionNumber),
                  prerelease.allSatisfy({ Self.isIdentifier($0) && (!Self.isNumeric($0) || Self.isVersionNumber($0)) })
            else { return nil }
            self.numbers = numbers
            self.prerelease = prerelease
        }

        static func < (lhs: Self, rhs: Self) -> Bool {
            for (left, right) in zip(lhs.numbers, rhs.numbers) where left != right {
                return numberPrecedes(left, right)
            }
            if lhs.prerelease.isEmpty || rhs.prerelease.isEmpty {
                return !lhs.prerelease.isEmpty && rhs.prerelease.isEmpty
            }
            for (left, right) in zip(lhs.prerelease, rhs.prerelease) where left != right {
                let leftNumeric = isNumeric(left)
                let rightNumeric = isNumeric(right)
                if leftNumeric != rightNumeric { return leftNumeric }
                return leftNumeric ? numberPrecedes(left, right) : left < right
            }
            return lhs.prerelease.count < rhs.prerelease.count
        }

        private static func identifiers(_ value: Substring) -> [Substring] {
            value.split(separator: ".", omittingEmptySubsequences: false)
        }

        private static func isIdentifier(_ value: Substring) -> Bool {
            !value.isEmpty && value.utf8.allSatisfy {
                (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45
            }
        }

        private static func isNumeric(_ value: Substring) -> Bool {
            !value.isEmpty && value.utf8.allSatisfy { (48...57).contains($0) }
        }

        private static func isVersionNumber(_ value: Substring) -> Bool {
            isNumeric(value) && (value.count == 1 || value.first != "0")
        }

        private static func numberPrecedes(_ lhs: Substring, _ rhs: Substring) -> Bool {
            lhs.count == rhs.count ? lhs < rhs : lhs.count < rhs.count
        }
    }
}
