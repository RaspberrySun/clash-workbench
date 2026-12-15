import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Read the running engine, not an on-disk profile or the system-wide proxy.
struct LocalLaunchProxy: Decodable, Equatable, Sendable {
    let port: Int
    var address: String { "http://127.0.0.1:\(port)" }
    enum Keys: String, CodingKey { case mixed = "mixed-port", http = "port" }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: Keys.self)
        let mixed = try values.decodeIfPresent(Int.self, forKey: .mixed) ?? 0
        let http = try values.decodeIfPresent(Int.self, forKey: .http) ?? 0
        let candidate = mixed > 0 ? mixed : http
        guard (1...65535).contains(candidate) else { throw URLError(.badURL) }
        port = candidate
    }

    var environment: [String: String] {
        var result: [String: String] = [:]
        for key in ["HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY"] {
            result[key] = address
            result[key.lowercased()] = address
        }
        result["NO_PROXY"] = "localhost,127.0.0.1,::1,[::1]"
        result["no_proxy"] = result["NO_PROXY"]
        return result
    }

    @MainActor func configuration(chromium: Bool) -> NSWorkspace.OpenConfiguration {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = false
        config.environment = environment
        if chromium { config.arguments = ["--proxy-server=" + address] }
        return config
    }

    /// Only an explicit diagnostic sends requests. No credentials, redirects,
    /// shared cookie jar, .curlrc, or fallback to the system proxy.
    func probe(_ host: String) -> String {
        guard host == "chatgpt.com" || host == "ws.chatgpt.com" else { return "不支持" }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
        task.arguments = ["-q", "--silent", "--head", "--http1.1", "--noproxy", "",
                          "--proxy", address, "--connect-timeout", "4", "--max-time", "7",
                          "--output", "/dev/null", "--write-out", "%{http_connect}:%{http_code}",
                          "https://\(host)/"]
        task.environment = [:]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { return "无法启动检测" }
        task.waitUntilExit()
        let reply = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        return Self.describe(status: task.terminationStatus, reply: reply)
    }

    static func describe(status: Int32, reply: String) -> String {
        guard status == 0, reply.hasPrefix("200:"),
              let code = Int(reply.dropFirst(4)), (100...599).contains(code) else {
            switch status {
            case 7: return "本地代理未连接"
            case 28: return "连接超时"
            case 35, 60: return "TLS 失败"
            default: return "隧道未确认"
            }
        }
        return "HTTP \(code)"
    }
}

@MainActor struct ProxyLaunchPanel: View {
    let host: WorkbenchHost
    let surface: Color
    @State private var message: String?
    @State private var busy = false
    @AppStorage("WorkbenchLastExplicitProxyAppID") private var lastID = ""

    private var savedApp: URL? {
        guard !lastID.isEmpty else { return nil }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: lastID)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Label("通过代理启动", systemImage: "app.badge.checkmark").font(.headline)
                Spacer()
                Button("检测 ChatGPT") { check() }
                    .help("经本地代理检测 chatgpt.com 和 ws.chatgpt.com 的 HTTPS 连接，不发送登录信息")
                if let app = savedApp {
                    Button("启动 " + app.deletingPathExtension().lastPathComponent) { launch(app) }
                        .buttonStyle(.borderedProminent)
                }
                Button(savedApp == nil ? "选择并启动应用…" : "更换应用…") { choose() }
            }
            .disabled(busy)
            Text(message ?? "适用于未跟随系统代理的应用。请先完全退出目标应用，再从这里启动。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(14).background(surface, in: RoundedRectangle(cornerRadius: 14))
    }

    private func current() async throws -> LocalLaunchProxy {
        let state = host.status()
        guard state.running, let endpoint = host.endpoint(),
              let controller = Controller.direct(address: endpoint.address, secret: endpoint.secret)
        else { throw URLError(.notConnectedToInternet) }
        let proxy: LocalLaunchProxy = try await controller.get("configs")
        guard host.endpoint() == endpoint, host.status().running,
              host.status().configuration == state.configuration else { throw URLError(.cancelled) }
        return proxy
    }

    private func check() {
        guard !busy else { return }
        busy = true
        message = "正在经 Workbench 检测两个 HTTPS 地址…"
        Task {
            defer { busy = false }
            guard let proxy = try? await current() else {
                message = "无法读取本机 HTTP 代理端口。请检查 Workbench 引擎和当前配置。"
                return
            }
            let result = await Task.detached(priority: .utility) {
                ["chatgpt.com", "ws.chatgpt.com"].map { $0 + " " + proxy.probe($0) }.joined(separator: " · ")
            }.value
            guard (try? await current()) == proxy else {
                message = "代理端口已变化，请重新检测。"
                return
            }
            message = "端口 \(proxy.port) · \(result)。仅检测 HTTPS，未验证 Work 登录或 WebSocket 握手。"
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "通过代理启动"
        if panel.runModal() == .OK, let url = panel.url { launch(url) }
    }

    private func launch(_ url: URL) {
        guard !busy, url.isFileURL, url.pathExtension.lowercased() == "app",
              let app = Bundle(url: url), let id = app.bundleIdentifier, id != Bundle.main.bundleIdentifier else {
            message = "请选择其他本地应用。"
            return
        }
        let name = url.deletingPathExtension().lastPathComponent
        busy = true
        Task {
            defer { busy = false }
            guard let proxy = try? await current() else {
                message = "代理引擎尚未就绪，应用未启动。"
                return
            }
            guard NSRunningApplication.runningApplications(withBundleIdentifier: id).allSatisfy({ $0.isTerminated }) else {
                message = "请先保存工作，在 \(name) 按 ⌘Q 完全退出后重试。已有进程不能重新加载启动参数。"
                return
            }
            let electron = FileManager.default.fileExists(atPath: url.appendingPathComponent("Contents/Frameworks/Electron Framework.framework").path)
            let config = proxy.configuration(chromium: electron || ["chatgpt", "codex"].contains(name.lowercased()))
            do {
                let opened = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
                guard opened.bundleIdentifier == id else { throw URLError(.cannotOpenFile) }
                lastID = id
                message = "已向 \(name) 传入 \(proxy.address)。请在「连接」中核对流量。以后从这里启动才能再次传入参数。"
            } catch {
                message = "macOS 未能启动 \(name)。请检查应用位置和打开权限。"
            }
        }
    }
}
