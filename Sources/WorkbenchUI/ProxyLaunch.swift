import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers
import WorkbenchRuntime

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
        guard ChatGPTRoute.probeHosts.contains(host) else { return "不支持" }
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

/// The controller can only see flows it received. Absence, a browser tab,
/// or a successful HTTP probe cannot establish the desktop Work session state.
enum ChatGPTRoute: Equatable {
    case unknown, observed, direct, blocked

    static let workHost = "codex-cloud-environments.chatgpt.com"
    static let probeHosts = [workHost, "ws.chatgpt.com", "chatgpt.com"]

    static func classify(_ flows: [Connection], workOnly: Bool = false) -> Self {
        var result = Self.unknown
        for flow in flows {
            guard let name = flow.metadata.host?.lowercased(),
                  probeHosts.contains(name), !workOnly || name == workHost,
                  let chain = flow.chains, !chain.isEmpty else { continue }
            let desktop = flow.application.name.lowercased() == "chatgpt"
            guard desktop else { continue }
            if chain.contains("REJECT") || chain.contains("REJECT-DROP") { return .blocked }
            if chain.contains("DIRECT") { result = .direct }
            else if result == .unknown { result = .observed }
        }
        return result
    }
}

@MainActor struct ProxyLaunchPanel: View {
    let host: WorkbenchHost
    let surface: Color
    var overview: WorkbenchHost.Status? = nil
    var connections: [Connection]? = nil
    @State private var message: String?
    @State private var busy = false
    @AppStorage("WorkbenchLastExplicitProxyAppID") private var lastID = ""
    @AppStorage("WorkbenchChatGPTGuideVisible") private var showGuide = true
    @AppStorage("WorkbenchChatGPTLaunchInstance") private var launchedInstance = ""
    @AppStorage(WorkbenchRuntime.preservePrivateRoutesKey) private var preservePrivateRoutes = false
    @State private var chatURL: URL?
    @State private var chatInstance: String?
    @State private var showTunnelChoice = false
    @State private var pending: PendingLaunch?

    private struct PendingLaunch: Identifiable {
        let id = UUID()
        let app: URL
        let bundleID: String
        let endpoint: WorkbenchHost.Endpoint
        let profile: String
        let original: NSRunningApplication
        let deadline = Date().addingTimeInterval(60)
    }

    private static let chatIDs = ["com.openai.chat", "com.openai.chatgpt", "com.openai.codex"]

    private static func isChat(_ url: URL, id: String) -> Bool {
        url.lastPathComponent.lowercased() == "chatgpt.app" && chatIDs.contains(id.lowercased())
    }

    private static func instance(_ app: NSRunningApplication) -> String {
        guard let date = app.launchDate else { return "" }
        return "\(app.processIdentifier)@\(date.timeIntervalSince1970)"
    }

    private func refreshChat() {
        guard overview != nil, showGuide else { return }
        for id in Self.chatIDs {
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: id)
                .first { !$0.isTerminated }
            guard let url = running?.bundleURL ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: id),
                  Self.isChat(url, id: id), Bundle(url: url)?.bundleIdentifier?.lowercased() == id else { continue }
            let next = running.map { Self.instance($0) }
            if next != chatInstance && !busy { message = nil }
            chatURL = url
            chatInstance = next
            return
        }
        chatURL = nil
        chatInstance = nil
    }

    private var savedApp: URL? {
        guard !lastID.isEmpty else { return nil }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: lastID)
    }

    @ViewBuilder var body: some View {
        if let status = overview {
            if showGuide {
                Group {
                    if let url = chatURL { guide(url, status: status) }
                    else { Color.clear.frame(height: 0) }
                }
                .onAppear { refreshChat() }
                .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in refreshChat() }
                .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in refreshChat() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refreshChat() }
                .task(id: pending?.id) { if let request = pending { await waitForQuit(request) } }
                .onDisappear { pending = nil }
            }
        } else {
            launchPanel
        }
    }

    private func guidance(_ status: WorkbenchHost.Status) -> String {
        if pending != nil { return "请在 60 秒内保存工作并按 ⌘Q 退出 ChatGPT。退出后仅重开一次，离开概览可取消。" }
        let flows = connections ?? []
        switch ChatGPTRoute.classify(flows, workOnly: true) {
        case .blocked: return "Work 的连接被规则拒绝。请在「连接」中检查 Work 的分流规则。"
        case .direct: return "Work 正在直连。请检查分流规则，确保 Work 使用可用的代理节点。"
        case .observed: return "已看到 ChatGPT 的 Work 流量经过代理。请在 Work 中确认能否发送消息。"
        case .unknown: break
        }
        if let message { return message }
        switch ChatGPTRoute.classify(flows) {
        case .blocked: return "当前有 ChatGPT 连接被规则拒绝。请先检查分流规则，打开 TUN 也会执行这些规则。"
        case .direct: return "当前有 ChatGPT 连接命中 DIRECT。若 Work 一直重连，请在「连接」核对规则并选择可用代理。"
        case .observed, .unknown: break
        }
        if status.enhancedMode { return "TUN 已开启，可从 Dock 正常启动。暂未识别到 Work 流量，请打开 Work 会话确认。" }
        if let instance = chatInstance {
            if !instance.isEmpty && instance == launchedInstance {
                return "本次已传入代理参数。请在 Work 中确认连接，从 Dock 再次启动时需重新选择代理方式。"
            }
            return "暂未识别到 Work 流量。若一直重连，可开启 TUN 或通过代理重开 ChatGPT。"
        }
        return "Work 长连接可能不跟随系统代理。使用内网 VPN 时，建议从此处启动 ChatGPT，保留现有网络设置。"
    }

    private func guide(_ url: URL, status: WorkbenchHost.Status) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Divider()
            HStack {
                Label("ChatGPT 与 Work", systemImage: "network").font(.headline)
                Spacer()
                if pending != nil {
                    Button("取消等待") { pending = nil; message = nil }
                } else {
                    if !status.enhancedMode {
                        if chatInstance == nil {
                            Button("通过代理启动 ChatGPT") { launch(url) }.buttonStyle(.borderedProminent)
                        } else {
                            Button("等我退出后用代理重开") { arm(url) }
                        }
                        Button("从 Dock 使用 TUN…") { showTunnelChoice = true }
                            .disabled(!status.canToggleEnhancedMode)
                    }
                    Button { showGuide = false } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain).help("隐藏，可在「应用代理」中恢复")
                        .accessibilityLabel("隐藏 ChatGPT 提示")
                }
            }.disabled(busy)
            Text(guidance(status)).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .alert("从 Dock 启动时使用 TUN？", isPresented: $showTunnelChoice) {
            Button("取消", role: .cancel) {}
            Button("开启 TUN") {
                let current = host.status()
                guard current.running, !current.enhancedMode, current.canToggleEnhancedMode else { return }
                message = nil
                host.perform(.toggleEnhancedMode)
            }
        } message: {
            Text("TUN 会接管整机路由和 DNS，可能需要管理员授权。开启后仍按当前分流规则转发。" +
                 (preservePrivateRoutes
                  ? "已选择在自动生成的 TUN 配置中保留系统代理例外里的私有网段。请检查内网 DNS 和 VPN。"
                  : "如需保留内网 VPN，可先在「应用代理」选择保留私有网段，并检查内网 DNS。"))
        }
    }

    private func arm(_ url: URL) {
        guard !busy, pending == nil, let id = Bundle(url: url)?.bundleIdentifier, Self.isChat(url, id: id),
              let original = NSRunningApplication.runningApplications(withBundleIdentifier: id)
                .first(where: { !$0.isTerminated && $0.bundleURL == url }),
              let endpoint = host.endpoint(), host.status().running else {
            refreshChat()
            message = "请检查代理引擎和应用位置后重试。"
            return
        }
        message = nil
        pending = PendingLaunch(app: url, bundleID: id, endpoint: endpoint,
                                profile: host.status().configuration, original: original)
    }

    // Only the user can quit ChatGPT. Never terminate a process, persist a
    // pending launch, or reopen after a profile/controller change.
    private func waitForQuit(_ request: PendingLaunch) async {
        while !Task.isCancelled, pending?.id == request.id {
            let status = host.status()
            guard Date() < request.deadline, status.running, host.endpoint() == request.endpoint,
                  status.configuration == request.profile else {
                pending = nil
                message = "等待已结束或代理配置有变，未自动启动。"
                return
            }
            if request.original.isTerminated {
                pending = nil
                guard Bundle(url: request.app)?.bundleIdentifier == request.bundleID,
                      NSRunningApplication.runningApplications(withBundleIdentifier: request.bundleID)
                        .allSatisfy({ $0.isTerminated }) else {
                    refreshChat()
                    message = "应用位置或运行状态已变化，未重复启动。"
                    return
                }
                refreshChat()
                launch(request.app, afterQuit: request)
                return
            }
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
        }
    }

    private var launchPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Label("通过代理启动", systemImage: "app.badge.checkmark").font(.headline)
                Spacer()
                Button("检测 ChatGPT") { check() }
                    .help("经本地代理检测 ChatGPT、WebSocket 服务和 Work 的 HTTPS 响应，不发送登录信息")
                if let app = savedApp {
                    Button("启动 " + app.deletingPathExtension().lastPathComponent) { launch(app) }
                        .buttonStyle(.borderedProminent)
                }
                Button(savedApp == nil ? "选择并启动应用…" : "更换应用…") { choose() }
            }
            .disabled(busy)
            Text(message ?? "适用于未跟随系统代理的应用。请先完全退出目标应用，再从这里启动。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            Toggle("TUN 保留系统代理例外中的私有网段", isOn: $preservePrivateRoutes)
                .toggleStyle(.checkbox)
            Text("仅同步 10.0.0.0/8、172.16.0.0/12、192.168.0.0/16 中已列入例外的网段。下次开启 TUN 时生效，自定义 TUN 配置除外。内网域名仍需配置 DNS 分流。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !showGuide {
                Button("恢复概览中的 ChatGPT 提示") { showGuide = true }.buttonStyle(.link)
            }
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
        message = "正在经 Workbench 检测 Work 和 ChatGPT 的 HTTPS 连接…"
        Task {
            defer { busy = false }
            guard let proxy = try? await current() else {
                message = "无法读取本机 HTTP 代理端口。请检查 Workbench 引擎和当前配置。"
                return
            }
            let result = await Task.detached(priority: .utility) {
                ChatGPTRoute.probeHosts.map { $0 + " " + proxy.probe($0) }.joined(separator: " · ")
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

    private func launch(_ url: URL, afterQuit request: PendingLaunch? = nil) {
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
            if let request, host.endpoint() != request.endpoint || host.status().configuration != request.profile ||
                Date() >= request.deadline || id != request.bundleID {
                message = "等待已结束或代理配置有变，未自动启动。"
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
                if Self.isChat(url, id: id) {
                    launchedInstance = Self.instance(opened)
                    refreshChat()
                }
                message = "已向 \(name) 传入 \(proxy.address)。请在「连接」中核对流量。以后从这里启动才能再次传入参数。"
            } catch {
                message = "macOS 未能启动 \(name)。请检查应用位置和打开权限。"
            }
        }
    }
}
