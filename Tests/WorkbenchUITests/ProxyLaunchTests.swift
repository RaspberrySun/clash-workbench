import XCTest
import AppKit
@testable import WorkbenchUI

final class ProxyLaunchTests: XCTestCase {
    private func proxy(_ body: String) throws -> LocalLaunchProxy {
        try JSONDecoder().decode(LocalLaunchProxy.self, from: Data(body.utf8))
    }

    func testEffectivePortAndInvalidProfiles() throws {
        XCTAssertEqual(try proxy(#"{"mixed-port":7890,"port":8010}"#).address, "http://127.0.0.1:7890")
        XCTAssertEqual(try proxy(#"{"mixed-port":0,"port":17890}"#).port, 17890)
        for value in [#"{"socks-port":7891}"#, #"{"port":0}"#, #"{"mixed-port":65536}"#] {
            XCTAssertThrowsError(try proxy(value))
        }
    }

    func testDiagnosticDoesNotClaimWebSocketSuccess() {
        XCTAssertEqual(LocalLaunchProxy.describe(status: 0, reply: "200:403"), "HTTP 403")
        XCTAssertEqual(LocalLaunchProxy.describe(status: 0, reply: "000:200"), "隧道未确认")
        XCTAssertEqual(LocalLaunchProxy.describe(status: 28, reply: "200:000"), "连接超时")
    }

    func testOnlyClassifyDesktopConnectionsWithEvidence() {
        func flow(_ app: String, _ host: String, _ chain: [String]) -> Connection {
            Connection(id: "local", metadata: .init(host: host, destinationIP: nil, process: "Helper",
                processPath: "/Applications/\(app).app/Contents/MacOS/Helper"),
                chains: chain, rule: nil, rulePayload: nil, upload: nil, download: nil)
        }
        let direct = flow("ChatGPT", "ws.chatgpt.com", ["DIRECT", "fallback"])
        let blocked = flow("ChatGPT", "chatgpt.com", ["REJECT-DROP"])
        let routed = flow("ChatGPT", "WS.ChatGPT.COM", ["node", "group"])
        XCTAssertEqual(ChatGPTRoute.classify([]), .unknown)
        XCTAssertEqual(ChatGPTRoute.classify([
            flow("Browser", "ws.chatgpt.com", ["DIRECT"]),
            flow("ChatGPT", "ws.chatgpt.com.invalid", ["DIRECT"]),
            flow("ChatGPT", "chatgpt.com", [])
        ]), .unknown)
        XCTAssertEqual(ChatGPTRoute.classify([routed]), .observed)
        XCTAssertEqual(ChatGPTRoute.classify([routed, direct]), .direct)
        XCTAssertEqual(ChatGPTRoute.classify([direct, routed, blocked]), .blocked)
        XCTAssertEqual(ChatGPTRoute.classify([blocked, direct]), .blocked)
        let executor = Connection(id: "work", metadata: .init(host: ChatGPTRoute.workHost,
            destinationIP: nil, process: "codex",
            processPath: "/Applications/ChatGPT.app/Contents/Resources/CodexCLI.app/Contents/MacOS/codex"),
            chains: ["node", "group"], rule: nil, rulePayload: nil, upload: nil, download: nil)
        XCTAssertEqual(ChatGPTRoute.classify([routed, blocked], workOnly: true), .unknown)
        XCTAssertEqual(ChatGPTRoute.classify([executor, direct], workOnly: true), .observed)
        XCTAssertEqual(ChatGPTRoute.classify([flow("Browser", ChatGPTRoute.workHost, ["node"])], workOnly: true), .unknown)
        XCTAssertEqual(ChatGPTRoute.classify([flow("ChatGPT", ChatGPTRoute.workHost + ".invalid", ["node"])]), .unknown)
        XCTAssertEqual(ChatGPTRoute.classify([executor, flow("ChatGPT", ChatGPTRoute.workHost, ["DIRECT"])], workOnly: true), .direct)
        XCTAssertEqual(ChatGPTRoute.classify([executor, flow("ChatGPT", ChatGPTRoute.workHost, ["REJECT"])], workOnly: true), .blocked)
    }

    @MainActor func testLaunchSettingsAreScoped() async throws {
        let target = try proxy(#"{"mixed-port":7890}"#)
        let environment = ProcessInfo.processInfo.environment
        let config = target.configuration(chromium: true)
        XCTAssertFalse(config.createsNewApplicationInstance)
        XCTAssertEqual(config.arguments, ["--proxy-server=http://127.0.0.1:7890"])
        XCTAssertEqual(config.environment["HTTPS_PROXY"], target.address)
        XCTAssertEqual(config.environment["http_proxy"], target.address)
        XCTAssertEqual(config.environment["ALL_PROXY"], target.address)
        XCTAssertTrue(config.environment["NO_PROXY"]?.contains("127.0.0.1") == true)
        XCTAssertTrue(target.configuration(chromium: false).arguments.isEmpty)
        XCTAssertEqual(ProcessInfo.processInfo.environment, environment)
    }

    /// A disposable .app records only whether it received both proxy inputs.
    /// No real application, remote endpoint, proxy service or user profile is used.
    @MainActor func testDisposableAppReceivesProxy() async throws {
        guard ProcessInfo.processInfo.environment["RUNNER_ENVIRONMENT"] == "github-hosted"
        else { throw XCTSkip("only on disposable hosted Macs") }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let app = root.appendingPathComponent("WBFixture.app")
        let contents = app.appendingPathComponent("Contents")
        let macOS = contents.appendingPathComponent("MacOS")
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let id = "test.workbench.launch.t" + UUID().uuidString
        let plist: [String: Any] = ["CFBundleExecutable":"WBFixture", "CFBundleIdentifier":id,
                                    "CFBundlePackageType":"APPL", "CFBundleName":"WBFixture",
                                    "CFBundleVersion":"1", "LSUIElement":true]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: contents.appendingPathComponent("Info.plist"))
        let source = root.appendingPathComponent("fixture.m")
        let code = """
        #import <AppKit/AppKit.h>
        int main(void) {
            @autoreleasepool {
                [NSApplication sharedApplication];
                [NSApp finishLaunching];
                NSProcessInfo *p = NSProcessInfo.processInfo;
                BOOL ok = [p.environment[@"HTTPS_PROXY"] isEqual:@"http://127.0.0.1:17890"] &&
                    [p.arguments containsObject:@"--proxy-server=http://127.0.0.1:17890"];
                NSURL *root = NSBundle.mainBundle.bundleURL.URLByDeletingLastPathComponent;
                [(ok ? @"passed" : @"failed") writeToURL:[root URLByAppendingPathComponent:@"result"]
                    atomically:YES encoding:NSUTF8StringEncoding error:NULL];
                [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1]];
            }
            return 0;
        }
        """
        try code.write(to: source, atomically: true, encoding: .utf8)
        let compiler = Process()
        compiler.executableURL = URL(fileURLWithPath: "/usr/bin/clang")
        compiler.arguments = ["-framework","AppKit",source.path,"-o",macOS.appendingPathComponent("WBFixture").path]
        try compiler.run()
        compiler.waitUntilExit()
        guard compiler.terminationStatus == 0 else { return XCTFail("Could not build test app") }
        let config = try proxy(#"{"mixed-port":17890}"#).configuration(chromium: true)
        let task = try await NSWorkspace.shared.openApplication(at: app, configuration: config)
        XCTAssertEqual(task.bundleIdentifier, id)
        let flag = root.appendingPathComponent("result")
        for _ in 0..<70 where !FileManager.default.fileExists(atPath: flag.path) {
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        XCTAssertEqual(try String(contentsOf: flag, encoding: .utf8), "passed")
        for _ in 0..<30 where !task.isTerminated { try await Task.sleep(nanoseconds: 100_000_000) }
    }
}
