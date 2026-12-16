import SwiftUI

enum WorkbenchResources {
    static let bundle: Bundle = {
        #if SWIFT_PACKAGE
        Bundle.module
        #else
        Bundle.main
        #endif
    }()
}

/// Bridge to the existing Workbench lifecycle. Reads of traffic and connections
/// use the currently owned, authenticated loopback controller.
@MainActor public struct WorkbenchHost {
    public struct Endpoint: Equatable, Sendable {
        public let address: URL
        public let secret: String
        public init(address: URL, secret: String) {
            self.address = address
            self.secret = secret
        }
    }

    public struct Status: Equatable, Sendable {
        public let enhancedMode: Bool
        public let systemProxy: Bool
        public let canToggleEnhancedMode: Bool
        public let canToggleSystemProxy: Bool
        public let running: Bool
        public let configuration: String
        public let updateVersion: String?
        public let runtimeNotice: String?
        public let canRetry: Bool

        public init(enhancedMode: Bool, systemProxy: Bool, canToggleEnhancedMode: Bool,
                    canToggleSystemProxy: Bool, running: Bool, configuration: String, updateVersion: String? = nil,
                    runtimeNotice: String? = nil, canRetry: Bool = false) {
            self.enhancedMode = enhancedMode
            self.systemProxy = systemProxy
            self.canToggleEnhancedMode = canToggleEnhancedMode
            self.canToggleSystemProxy = canToggleSystemProxy
            self.running = running
            self.configuration = configuration
            self.updateVersion = updateVersion
            self.runtimeNotice = runtimeNotice
            self.canRetry = canRetry
        }
    }

    public enum Action {
        case toggleEnhancedMode, toggleSystemProxy, reloadConfiguration, retryRuntime
        case editConfiguration, editCustomRules, manageSubscriptions, settings, checkForUpdates
    }

    public let configurationDirectory: URL
    let endpoint: () -> Endpoint?
    let status: () -> Status
    let perform: (Action) -> Void
    let activateProfile: (String) async -> Bool
    let selectNode: (String, String) -> Bool

    public init(configurationDirectory: URL, endpoint: @escaping () -> Endpoint?, status: @escaping () -> Status,
                perform: @escaping (Action) -> Void, activateProfile: @escaping (String) async -> Bool,
                selectNode: @escaping (String, String) -> Bool) {
        self.configurationDirectory = configurationDirectory
        self.endpoint = endpoint
        self.status = status
        self.perform = perform
        self.activateProfile = activateProfile
        self.selectNode = selectNode
    }
}

@MainActor public struct WorkbenchDashboard: View {
    private let host: WorkbenchHost?
    public init(host: WorkbenchHost) { self.host = host }
    public var body: some View { AppearanceHost(host: host) }
}

struct NativeControls: View {
    let host: WorkbenchHost
    let surface: Color
    let visible: Bool
    var connections: [Connection]? = nil
    @State private var status: WorkbenchHost.Status?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("代理引擎").font(.headline)
                    if let status {
                        Label(status.configuration, systemImage: "doc.text")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                if let status {
                    Button { host.perform(.toggleEnhancedMode) } label: {
                        Label(status.enhancedMode ? "TUN 已开启" : "TUN 已关闭",
                              systemImage: status.enhancedMode ? "shield.checkered" : "shield")
                    }
                    .disabled(!status.canToggleEnhancedMode)
                    .help("切换 Workbench 增强模式")
                    Button { host.perform(.toggleSystemProxy) } label: {
                        Label(status.systemProxy ? "系统代理已开启" : "系统代理已关闭", systemImage: "network")
                    }
                    .disabled(!status.canToggleSystemProxy)
                }
                Button("重载配置") { host.perform(.reloadConfiguration) }
                    .disabled(status?.running != true)
                Button { host.perform(.checkForUpdates) } label: { Image(systemName: "arrow.down.circle") }
                    .help(NSLocalizedString("Check for Workbench Updates…", comment: ""))
                    .accessibilityLabel(NSLocalizedString("Check for Workbench Updates…", comment: ""))
                Button { host.perform(.settings) } label: { Image(systemName: "gearshape") }
                    .help("打开 Workbench 设置").accessibilityLabel("打开 Workbench 设置")
            }
            if let status, let notice = status.runtimeNotice {
                HStack {
                    Label(notice, systemImage: "info.circle").font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if status.canRetry {
                        Button("重试") { host.perform(.retryRuntime) }
                    }
                }
            }
            if let status, status.running {
                ProxyLaunchPanel(host: host, surface: surface, overview: status, connections: connections)
            }
            if let version = status?.updateVersion {
                Button { host.perform(.checkForUpdates) } label: {
                    Label(String(format: NSLocalizedString("Workbench %@ available", comment: ""), version),
                          systemImage: "arrow.down.circle.fill")
                }
                .buttonStyle(.link)
            }
        }
        .buttonStyle(.bordered)
        .padding(14)
        .background(surface, in: RoundedRectangle(cornerRadius: 12))
        .task(id: visible) {
            guard visible else { return }
            while !Task.isCancelled {
                let current = host.status()
                if status != current { status = current }
                do { try await Task.sleep(for: .seconds(1), tolerance: .milliseconds(150)) } catch { return }
            }
        }
    }
}
