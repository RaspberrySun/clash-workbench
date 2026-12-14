import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: Self { self }
    var title: String {
        switch self { case .system: "跟随系统"; case .light: "浅色"; case .dark: "深色" }
    }
    var symbol: String {
        switch self { case .system: "circle.lefthalf.filled"; case .light: "sun.max"; case .dark: "moon" }
    }
    var scheme: ColorScheme? {
        switch self { case .system: nil; case .light: .light; case .dark: .dark }
    }
}

struct AppearanceHost: View {
    let host: WorkbenchHost?
    @AppStorage("monitorAppearance") private var appearance: Appearance = .system
    @State private var inheritedScheme = Self.scheme(for: NSApplication.shared.effectiveAppearance)

    var body: some View {
        Dashboard(appearance: $appearance, host: host)
            .environment(\.colorScheme, appearance.scheme ?? inheritedScheme)
            .background(EffectiveAppearanceObserver { scheme in
                if appearance == .system { inheritedScheme = scheme }
            })
            .task(id: appearance) {
                switch appearance {
                case .system: NSApplication.shared.appearance = nil
                case .light: NSApplication.shared.appearance = NSAppearance(named: .aqua)
                case .dark: NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
                }
                if appearance == .system {
                    inheritedScheme = Self.scheme(for: NSApplication.shared.effectiveAppearance)
                }
            }
    }

    fileprivate static func scheme(for appearance: NSAppearance) -> ColorScheme {
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light
    }
}

private struct EffectiveAppearanceObserver: NSViewRepresentable {
    var onChange: (ColorScheme) -> Void

    func makeNSView(context: Context) -> Probe {
        let view = Probe()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ view: Probe, context: Context) {
        view.onChange = onChange
    }

    final class Probe: NSView {
        var onChange: ((ColorScheme) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            report()
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            report()
        }

        private func report() {
            // Defer delivery until SwiftUI finishes updating the hosting window.
            Task { @MainActor [weak self] in
                guard let self, window != nil else { return }
                onChange?(AppearanceHost.scheme(for: effectiveAppearance))
            }
        }
    }
}

struct AppearanceButtons: View {
    @Binding var selection: Appearance

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Appearance.allCases) { option in
                Button {
                    selection = option
                } label: {
                    Image(systemName: option.symbol)
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 32, height: 29)
                        .foregroundStyle(selection == option ? Color.white : Color.primary)
                        .background(selection == option ? Color.accentColor : .clear,
                                    in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(option.title)
                .accessibilityLabel(option.title)
                .accessibilityAddTraits(selection == option ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("外观")
    }
}

struct ProfileFile: Identifiable, Sendable {
    let url: URL
    var id: URL { url }
    var name: String { url.deletingPathExtension().lastPathComponent }
    var isManaged: Bool { name.hasPrefix("Monitor - ") }
    var title: String { isManaged ? String(name.dropFirst(10)) : name }
}

struct ProfileSummary: Decodable, Sendable {
    struct Item: Decodable, Sendable {
        let name: String
        let type: String
        let members: [String]
    }
    let mode: String
    let dns: String
    let tunnel: Bool
    let groups: [Item]
    let proxies: [Item]
    let rules: [String]
}

struct ProfileStore {
    let root: URL
    let metadata: URL
    static let standalone = Self(
        root: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/clashwb"),
        metadata: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/clashwb/.workbench-subscriptions")
    )
    private static let limit = 8 * 1024 * 1024

    func files() -> [ProfileFile] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey]
        let contents = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? []
        return contents.compactMap { url in
            guard ["yaml", "yml"].contains(url.pathExtension.lowercased()),
                  let values = try? url.resourceValues(forKeys: keys),
                  values.isRegularFile == true, values.isSymbolicLink != true else { return nil }
            return ProfileFile(url: root.appendingPathComponent(url.lastPathComponent, isDirectory: false))
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    func source(for file: ProfileFile) -> URL? {
        guard file.isManaged,
              let data = try? Data(contentsOf: metadataURL(for: file)),
              let url = try? JSONDecoder().decode(URL.self, from: data),
              valid(url) else { return nil }
        return url
    }

    func inspect(_ file: ProfileFile) throws -> ProfileSummary {
        try Self.inspect(data: read(file.url))
    }

    static func inspect(data: Data) throws -> ProfileSummary {
        let script = #"""
        require 'yaml'
        require 'json'
        conf = YAML.safe_load(STDIN.read, aliases: false)
        abort unless conf.is_a?(Hash) && %w[proxies proxy-providers proxy-groups rules].any? { |key| conf.key?(key) }
        item = ->(entry) {
          next unless entry.is_a?(Hash)
          {name: entry['name'].to_s, type: entry['type'].to_s,
           members: (Array(entry['proxies']) + Array(entry['use'])).select { |x| x.is_a?(String) }}
        }
        dns = conf['dns'].is_a?(Hash) ? conf['dns'] : {}
        tun = conf['tun'].is_a?(Hash) ? conf['tun'] : {}
        puts JSON.generate({
          mode: conf['mode'].to_s,
          dns: dns['enable'] ? (dns['enhanced-mode'] || '已启用').to_s : '未启用',
          tunnel: tun['enable'] == true,
          groups: Array(conf['proxy-groups']).map(&item).compact,
          proxies: Array(conf['proxies']).map(&item).compact,
          rules: Array(conf['rules']).select { |x| x.is_a?(String) }
        })
        """#
        return try decodeYAML(data, script: script, as: ProfileSummary.self)
    }

    static func decodeYAML<Value: Decodable>(_ data: Data, script: String, as type: Value.Type) throws -> Value {
        guard !data.isEmpty, data.count <= limit, String(data: data, encoding: .utf8) != nil else {
            throw ProfileError.invalid
        }
        // Read the process output before waiting so a large response cannot fill its pipe.
        let work = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: work) }
        let input = work.appendingPathComponent("input")
        try data.write(to: input)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ruby")
        // Finder can launch a GUI without a locale. Ruby then parses the -e
        // source as US-ASCII even if the input YAML is valid UTF-8.
        process.environment = ["PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8", "LC_ALL": "en_US.UTF-8"]
        process.arguments = ["-e", script]
        process.standardInput = try FileHandle(forReadingFrom: input)
        process.standardError = FileHandle.nullDevice
        let output = Pipe()
        process.standardOutput = output
        try process.run()
        let result = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw ProfileError.invalid }
        return try JSONDecoder().decode(type, from: result)
    }

    func importLocal(_ source: URL, replacing file: ProfileFile? = nil) throws -> ProfileFile {
        let name = source.deletingPathExtension().lastPathComponent
        return try save(read(source), title: name, replacing: file, subscription: nil)
    }

    func importSubscription(_ url: URL, title: String, replacing file: ProfileFile? = nil) async throws -> ProfileFile {
        guard valid(url) else { throw ProfileError.insecureURL }
        let delegate = HTTPSOnly()
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (bytes, response) = try await session.bytes(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ProfileError.download
        }
        var received = Data()
        for try await byte in bytes {
            guard received.count < Self.limit else { throw ProfileError.invalid }
            received.append(byte)
        }
        return try save(received, title: title, replacing: file, subscription: url)
    }

    func trash(_ file: ProfileFile) throws {
        guard isWritable(file) else { throw ProfileError.protected }
        try FileManager.default.trashItem(at: file.url, resultingItemURL: nil)
        try? FileManager.default.removeItem(at: metadataURL(for: file))
    }

    private func save(_ data: Data, title: String, replacing file: ProfileFile?, subscription: URL?) throws -> ProfileFile {
        _ = try Self.inspect(data: data)
        let fm = FileManager.default
        let label = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty, label.utf8.count <= 180,
              label.rangeOfCharacter(from: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)) == nil else {
            throw ProfileError.invalidName
        }
        try fm.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let target: ProfileFile
        if let file {
            guard isWritable(file) else { throw ProfileError.protected }
            target = file
        } else {
            var url = root.appendingPathComponent("Monitor - \(label).yaml")
            var index = 2
            while fm.fileExists(atPath: url.path) {
                url = root.appendingPathComponent("Monitor - \(label) (\(index)).yaml")
                index += 1
            }
            target = ProfileFile(url: url)
        }
        let sourceFile = metadataURL(for: target)
        let previousSource = try? Data(contentsOf: sourceFile)
        if let subscription {
            try fm.createDirectory(at: metadata, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try writePrivate(try JSONEncoder().encode(subscription), to: sourceFile)
        }
        do {
            try writePrivate(data, to: target.url)
        } catch {
            if subscription != nil {
                if let previousSource { try? writePrivate(previousSource, to: sourceFile) }
                else { try? fm.removeItem(at: sourceFile) }
            }
            throw error
        }
        if subscription == nil { try? fm.removeItem(at: sourceFile) }
        return target
    }

    private func writePrivate(_ data: Data, to url: URL) throws {
        let temp = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).tmp")
        let fm = FileManager.default
        guard fm.createFile(atPath: temp.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw ProfileError.cannotWrite
        }
        defer { try? fm.removeItem(at: temp) }
        if rename(temp.path, url.path) != 0 { throw ProfileError.cannotWrite }
    }

    private func read(_ url: URL) throws -> Data {
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard values.isRegularFile == true, let size = values.fileSize, size <= Self.limit else { throw ProfileError.invalid }
        return try Data(contentsOf: url)
    }

    private func metadataURL(for file: ProfileFile) -> URL {
        metadata.appendingPathComponent(file.url.lastPathComponent + ".json")
    }

    private func isWritable(_ file: ProfileFile) -> Bool {
        file.isManaged && files().contains { $0.url.standardizedFileURL == file.url.standardizedFileURL }
    }

    private func valid(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host != nil && url.user == nil && url.password == nil
    }

    private final class HTTPSOnly: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            let old = task.currentRequest?.url
            let next = request.url
            completionHandler(next?.scheme == "https" && next?.host == old?.host ? request : nil)
        }
    }
}

enum ProfileError: LocalizedError {
    case invalid, invalidName, insecureURL, download, protected, cannotWrite
    var errorDescription: String? {
        switch self {
        case .invalid: "无法读取配置。请选择 UTF-8 编码的 Clash YAML 文件，大小不超过 8 MB。"
        case .invalidName: "请输入有效的配置名称。"
        case .insecureURL: "请输入有效的 HTTPS 订阅地址。"
        case .download: "订阅服务器未返回可用的配置。"
        case .protected: "这份配置由 Workbench 管理，请在 Workbench 中操作。"
        case .cannotWrite: "无法保存配置文件。"
        }
    }
}

struct ProfilesPage: View {
    @Binding var appearance: Appearance
    let surface: Color
    let host: WorkbenchHost?
    private var store: ProfileStore {
        guard let directory = host?.configurationDirectory else { return .standalone }
        let metadata = directory.appendingPathComponent(".workbench-subscriptions", isDirectory: true)
        return ProfileStore(root: directory, metadata: metadata)
    }
    private var configurationOwner: String { "Workbench 管理" }
    @State private var files: [ProfileFile] = []
    @State private var selected: URL?
    @State private var summary: ProfileSummary?
    @State private var tab = 0
    @State private var query = ""
    @State private var importingSubscription = false
    @State private var subscriptionName = ""
    @State private var subscriptionURL = ""
    @State private var confirmingTrash = false
    @State private var busy = false
    @State private var reading = false
    @State private var message: String?
    @State private var failed = false

    private var current: ProfileFile? { files.first { $0.id == selected } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Menu {
                    Button("本地 YAML 文件") { chooseLocal() }
                    Button("HTTPS 订阅") { importingSubscription = true }
                } label: { Label("导入", systemImage: "plus") }
                Button {
                    let previous = selected
                    reload()
                    if selected == previous, let file = current { Task { await preview(file) } }
                } label: {
                    Label("重新扫描", systemImage: "arrow.clockwise")
                }
                Button("打开配置文件夹") { NSWorkspace.shared.open(store.root) }
                if let host {
                    Button("订阅管理") { host.perform(.manageSubscriptions) }
                }
                Spacer()
                AppearanceButtons(selection: $appearance).fixedSize()
            }
            .disabled(busy)
            if busy { ProgressView("正在处理配置…").controlSize(.small) }
            if let message {
                Label(message, systemImage: failed ? "exclamationmark.circle" : "checkmark.circle")
                    .foregroundStyle(failed ? Color.orange : Color.primary)
            }
            HStack(spacing: 14) {
                List(selection: $selected) {
                    ForEach(files) { file in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(file.title).font(.headline).lineLimit(1)
                            Text(file.isManaged ? (store.source(for: file) == nil ? "本地导入" : "HTTPS 订阅") : configurationOwner)
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 5)
                        .tag(file.id)
                    }
                }
                .listStyle(.sidebar)
                .scrollContentBackground(.hidden)
                .background(surface, in: RoundedRectangle(cornerRadius: 14))
                .frame(width: 220)
                VStack(alignment: .leading, spacing: 14) {
                    if let file = current {
                        profileHeader(file)
                        if reading {
                            ProgressView("读取配置…").frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else if let summary {
                            detail(summary)
                        } else {
                            Text("此文件暂无可显示的配置预览")
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    } else {
                        Text("导入或选择一份配置").frame(maxWidth: .infinity, maxHeight: .infinity)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(surface, in: RoundedRectangle(cornerRadius: 14))
            }
            Text(host == nil
                 ? "在 Workbench 的「配置」菜单选择要启用的文件。Workbench 自带订阅的刷新和删除在「远程配置管理」中操作。"
                 : "选中本地配置后可直接启用，订阅的更新和删除可在「订阅管理」中操作。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear { reload() }
        .task(id: selected) {
            summary = nil
            guard let file = current else { return }
            await preview(file)
        }
        .sheet(isPresented: $importingSubscription) {
            VStack(alignment: .leading, spacing: 14) {
                Text("导入 HTTPS 订阅").font(.title2.bold())
                TextField("配置名称", text: $subscriptionName)
                SecureField("订阅地址", text: $subscriptionURL)
                HStack {
                    Spacer()
                    Button("取消") { clearSubscription() }.keyboardShortcut(.cancelAction)
                    Button("导入") {
                        let raw = subscriptionURL.trimmingCharacters(in: .whitespacesAndNewlines)
                        let title = subscriptionName
                        clearSubscription()
                        operation {
                            guard let url = URL(string: raw) else { throw ProfileError.insecureURL }
                            return try await store.importSubscription(url, title: title)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(subscriptionName.trimmingCharacters(in: .whitespaces).isEmpty || subscriptionURL.isEmpty)
                }
            }.padding(24).frame(width: 420)
        }
        .alert("移到废纸篓？", isPresented: $confirmingTrash, presenting: current) { file in
            Button("取消", role: .cancel) {}
            Button("移到废纸篓", role: .destructive) {
                do {
                    guard host?.status().configuration != file.name else {
                        setMessage("请先切换到其他配置，再删除当前配置。")
                        failed = true
                        return
                    }
                    try store.trash(file)
                    reload()
                    setMessage("已将配置移到废纸篓。")
                } catch { setError(error) }
            }
        } message: { file in
            Text("将移除「\(file.title)」及面板保存的订阅关联。如果 Workbench 当前使用它，请先在 Workbench 中切换到其他配置。")
        }
    }

    private func profileHeader(_ file: ProfileFile) -> some View {
        HStack {
            Text(file.title).font(.title3.bold()).lineLimit(1).help(file.title)
            Spacer()
            if let host {
                Button("启用配置") {
                    busy = true
                    Task { @MainActor in
                        defer { busy = false }
                        if await host.activateProfile(file.name) {
                            setMessage("已启用「" + file.title + "」。")
                        } else {
                            setMessage("配置未启用。请检查当前配置来源或 Workbench 状态。")
                            failed = true
                        }
                    }
                }.disabled(host.status().configuration == file.name)
                Button("编辑当前") { host.perform(.editConfiguration) }
            }
            if file.isManaged {
                if let source = store.source(for: file) {
                    Button("更新订阅") {
                        operation { try await store.importSubscription(source, title: file.title, replacing: file) }
                    }
                } else {
                    Button("替换 YAML") { chooseLocal(replacing: file) }
                }
                Button(role: .destructive) { confirmingTrash = true } label: {
                    Image(systemName: "trash")
                }.help("删除配置").accessibilityLabel("删除配置")
            } else if host == nil {
                Button("在 Workbench 管理") {
                    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "io.github.raspberrysun.clashworkbench") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
        }.disabled(busy)
    }

    private func detail(_ summary: ProfileSummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 15) {
                Label(summary.mode.isEmpty ? "默认模式" : summary.mode, systemImage: "point.3.connected.trianglepath.dotted")
                Label("DNS: " + summary.dns, systemImage: "network")
                Label(summary.tunnel ? "配置启用 TUN" : "配置未启用 TUN", systemImage: "switch.2")
            }.font(.caption).foregroundStyle(.secondary)
            Picker("配置内容", selection: $tab) {
                Text("代理组 \(summary.groups.count)").tag(0)
                Text("节点 \(summary.proxies.count)").tag(1)
                Text("规则 \(summary.rules.count)").tag(2)
            }.pickerStyle(.segmented)
            TextField("搜索当前分类", text: $query).textFieldStyle(.roundedBorder)
            List {
                if tab == 2 {
                    ForEach(summary.rules.enumerated().filter { matches($0.element) }, id: \.offset) { _, rule in
                        Text(rule).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                    }
                } else {
                    let items = tab == 0 ? summary.groups : summary.proxies
                    ForEach(items.enumerated().filter { matches($0.element.name + " " + $0.element.type + " " + $0.element.members.joined(separator: " ")) }, id: \.offset) { _, item in
                        VStack(alignment: .leading, spacing: 4) {
                            LabeledContent(item.name, value: item.type).font(.callout)
                            if !item.members.isEmpty {
                                Text(item.members.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                            }
                        }.padding(.vertical, 4)
                    }
                }
            }.listStyle(.plain).scrollContentBackground(.hidden)
        }
    }

    private func matches(_ text: String) -> Bool {
        query.isEmpty || text.localizedCaseInsensitiveContains(query)
    }

    private func reload(prefer url: URL? = nil) {
        files = store.files()
        let previous = url ?? selected
        selected = files.first { $0.id == previous }?.id ?? files.first?.id
    }

    private func preview(_ file: ProfileFile) async {
        reading = true
        let source = store
        let result = await Task.detached { Result { try source.inspect(file) } }.value
        guard !Task.isCancelled, selected == file.id else { return }
        reading = false
        switch result {
        case .success(let value): summary = value
        case .failure(let error): setError(error)
        }
    }

    private func chooseLocal(replacing file: ProfileFile? = nil) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [UTType(filenameExtension: "yaml"), UTType(filenameExtension: "yml")].compactMap { $0 }
        panel.begin { result in
            guard result == .OK, let url = panel.url else { return }
            let source = store
            operation { try await Task.detached { try source.importLocal(url, replacing: file) }.value }
        }
    }

    private func operation(_ work: @escaping () async throws -> ProfileFile) {
        guard !busy else { return }
        busy = true
        message = nil
        Task { @MainActor in
            defer { busy = false }
            do {
                let result = try await work()
                let sameSelection = selected == result.id
                reload(prefer: result.id)
                if sameSelection { await preview(result) }
                setMessage("已保存「\(result.title)」。")
            } catch { setError(error) }
        }
    }

    private func clearSubscription() {
        importingSubscription = false
        subscriptionURL = ""
        subscriptionName = ""
    }

    private func setMessage(_ text: String) {
        message = text
        failed = false
    }

    private func setError(_ error: Error) {
        message = (error as? ProfileError)?.errorDescription ?? "配置操作失败。请检查文件权限或订阅连通性。"
        failed = true
    }
}
