import SwiftUI
import Charts
import AppKit

struct Speed: Decodable, Sendable {
    let up: Int64
    let down: Int64
    static let zero = Speed(up: 0, down: 0)
}

struct TrafficApp: Hashable, Identifiable {
    let id: String
    let name: String
    let bundlePath: String?
    static let unknown = TrafficApp(id: "unknown", name: "未识别应用", bundlePath: nil)

    init(id: String, name: String, bundlePath: String?) {
        self.id = id
        self.name = name
        self.bundlePath = bundlePath
    }

    init(process: String?, path: String?) {
        if let path, let end = path.range(of: ".app/", options: .caseInsensitive)?.upperBound {
            let bundle = String(path[..<path.index(before: end)])
            let name = URL(fileURLWithPath: bundle).deletingPathExtension().lastPathComponent
            self.init(id: "bundle:" + bundle, name: name, bundlePath: bundle)
        } else if let raw = [process, path].compactMap({ $0 }).first(where: { !$0.isEmpty }) {
            let name = URL(fileURLWithPath: raw).lastPathComponent
            let key = path.flatMap { $0.isEmpty ? nil : $0 } ?? name
            self.init(id: "process:" + key, name: name, bundlePath: nil)
        } else {
            self = .unknown
        }
    }
}

struct AppTrafficSample {
    let date: Date
    let rates: [TrafficApp: Speed]
    let counts: [TrafficApp: Int]
}

struct AppTrafficSampler {
    private var previous: [String: Speed] = [:]
    private var lastDate: Date?

    mutating func record(_ connections: [Connection], at date: Date) -> AppTrafficSample {
        let elapsed = lastDate.map { date.timeIntervalSince($0) } ?? 0
        var totals: [TrafficApp: Speed] = [:]
        var counts: [TrafficApp: Int] = [:]
        var current: [String: Speed] = [:]
        for connection in connections {
            let app = connection.application
            counts[app, default: 0] += 1
            guard let downloaded = connection.download, let uploaded = connection.upload else { continue }
            let value = Speed(up: max(0, uploaded), down: max(0, downloaded))
            current[connection.id] = value
            guard elapsed > 0 else { continue }
            let old = previous[connection.id] ?? .zero
            let total = totals[app] ?? .zero
            totals[app] = Speed(
                up: total.up + max(0, value.up - old.up),
                down: total.down + max(0, value.down - old.down)
            )
        }
        previous = current
        lastDate = date
        let rates = totals.mapValues {
            Speed(up: Int64(Double($0.up) / elapsed), down: Int64(Double($0.down) / elapsed))
        }
        return AppTrafficSample(date: date, rates: rates, counts: counts)
    }
}
struct Connection: Decodable, Identifiable {
    struct Metadata: Decodable {
        let host: String?
        let destinationIP: String?
        let process: String?
        let processPath: String?
    }
    let id: String
    let metadata: Metadata
    let chains: [String]?
    let rule: String?
    let rulePayload: String?
    let upload: Int64?
    let download: Int64?
    var application: TrafficApp { TrafficApp(process: metadata.process, path: metadata.processPath) }
    var target: String {
        if let host = metadata.host, !host.isEmpty { return host }
        return metadata.destinationIP ?? "未知目标"
    }
}
struct Snapshot: Decodable {
    let downloadTotal: Int64
    let uploadTotal: Int64
    let connections: [Connection]?
}
struct ProxyCatalog: Decodable {
    struct Proxy: Decodable, Equatable {
        let type: String
        let now: String?
        let all: [String]?
        var isSelectable: Bool { type.caseInsensitiveCompare("Selector") == .orderedSame }
    }
    let proxies: [String: Proxy]
}
struct ProbeTarget: Hashable, Identifiable, Sendable {
    let host: String
    var id: String { host }
    var url: String { "https://" + host + "/" }

    init?(_ rawHost: String) {
        let host = rawHost.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard host.utf8.count <= 253, labels.count > 1,
              let tld = labels.last, tld.count >= 2, tld.utf8.contains(where: { (97...122).contains($0) }),
              labels.allSatisfy({ label in
                  (1...63).contains(label.utf8.count) && label.first != "-" && label.last != "-" &&
                  label.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
              }),
              !Self.internalSuffixes.contains(where: { host == $0 || host.hasSuffix("." + $0) }) else { return nil }
        self.host = host
    }

    private static let internalSuffixes = ["cmcc", "cmss.com", "cmss.chinamobile.com", "local", "localhost", "internal", "lan", "test", "invalid", "example", "home.arpa"]

    static func choices(for group: String, connections: [Connection]) -> [Self] {
        let knownHosts = [
            "chatgpt": "chatgpt.com", "copilot": "copilot.microsoft.com",
            "netflix": "www.netflix.com", "steam": "store.steampowered.com",
            "telegram": "telegram.org", "tiktok": "www.tiktok.com", "抖音": "www.douyin.com",
            "twitter": "x.com", "x": "x.com", "whatsapp": "www.whatsapp.com",
            "哔哩哔哩": "www.bilibili.com", "bilibili": "www.bilibili.com",
            "苹果服务": "www.apple.com", "谷歌服务": "www.google.com", "微软服务": "www.microsoft.com"
        ]
        let preferred = knownHosts[group.lowercased()].flatMap(Self.init)
        let counts = Dictionary(grouping: connections.compactMap { $0.metadata.host.flatMap(Self.init) }, by: { $0 })
        let observed = counts.keys.sorted {
            let left = counts[$0]?.count ?? 0
            let right = counts[$1]?.count ?? 0
            return left == right ? $0.host < $1.host : left > right
        }
        return [preferred].compactMap { $0 } + Array(observed.filter { $0 != preferred }.prefix(20))
    }
}

enum ProbeResult: Sendable {
    case measuring, delay(Int), timeout, unavailable

    var label: String {
        switch self {
        case .measuring: "测速中…"
        case .delay(let ms): "\(ms) ms"
        case .timeout: "超时"
        case .unavailable: "不可用"
        }
    }

    var rank: Int {
        switch self {
        case .delay(let ms): ms
        case .measuring: .max - 2
        case .timeout: .max - 1
        case .unavailable: .max
        }
    }

    var color: Color {
        switch self {
        case .delay(..<150): .teal
        case .delay: .orange
        case .timeout, .unavailable: .secondary
        case .measuring: .blue
        }
    }
}

struct Controller: Sendable {
    let base: URL
    private let secret: String
    private final class LocalOnly: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    private static let session = makeSession(resourceTimeout: 5)
    private static let trafficSession = makeSession(resourceTimeout: 3600)
    private static let delaySession = makeSession(resourceTimeout: 8, requestTimeout: 7)

    private static func makeSession(resourceTimeout: TimeInterval, requestTimeout: TimeInterval = 3) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:]
        config.timeoutIntervalForRequest = requestTimeout
        config.timeoutIntervalForResource = resourceTimeout
        return URLSession(configuration: config, delegate: LocalOnly(), delegateQueue: nil)
    }

    private func request(_ path: String) -> URLRequest {
        var request = URLRequest(url: base.appendingPathComponent(path))
        if !secret.isEmpty { request.setValue("Bearer " + secret, forHTTPHeaderField: "Authorization") }
        return request
    }

    func get<T: Decodable>(_ path: String) async throws -> T {
        let (data, response) = try await Self.session.data(for: request(path))
        try validate(response)
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func proxyRequest(_ name: String, suffix: String = "", query: [URLQueryItem] = []) throws -> URLRequest {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        guard let component = name.addingPercentEncoding(withAllowedCharacters: allowed),
              var parts = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
            throw URLError(.badURL)
        }
        parts.percentEncodedPath = "/proxies/" + component + suffix
        if !query.isEmpty { parts.queryItems = query }
        guard let url = parts.url else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        if !secret.isEmpty { request.setValue("Bearer " + secret, forHTTPHeaderField: "Authorization") }
        return request
    }

    func delay(node: String, target: ProbeTarget) async -> ProbeResult {
        struct Delay: Decodable { let delay: Int }
        do {
            let request = try proxyRequest(node, suffix: "/delay", query: [
                URLQueryItem(name: "timeout", value: "4000"),
                URLQueryItem(name: "url", value: target.url)
            ])
            let (data, response) = try await Self.delaySession.data(for: request)
            if (response as? HTTPURLResponse)?.statusCode == 504 { return .timeout }
            try validate(response)
            let millis = try JSONDecoder().decode(Delay.self, from: data).delay
            return millis > 0 ? .delay(millis) : .unavailable
        } catch let error as URLError where error.code == .timedOut {
            return .timeout
        } catch {
            return .unavailable
        }
    }

    func select(group: String, node: String) async throws {
        var request = try proxyRequest(group)
        request.httpMethod = "PUT"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["name": node])
        let (_, response) = try await Self.session.data(for: request)
        try validate(response)
    }

    // The network stream runs off the main actor. Publishing here without an
    // actor hop can deadlock SwiftUI against the concurrent snapshot update.
    func stream(_ onSpeed: @MainActor @Sendable (Speed) -> Void) async throws {
        let (bytes, response) = try await Self.trafficSession.bytes(for: request("traffic"))
        defer { bytes.task.cancel() }
        try validate(response)
        try await withTaskCancellationHandler {
            try await Self.consumeTraffic(bytes.lines, onSpeed: onSpeed)
        } onCancel: {
            bytes.task.cancel()
        }
    }

    static func consumeTraffic<Lines: AsyncSequence>(
        _ lines: Lines, onSpeed: @MainActor @Sendable (Speed) -> Void
    ) async throws where Lines.Element == String {
        for try await line in lines {
            try Task.checkCancellation()
            if let speed = try? JSONDecoder().decode(Speed.self, from: Data(line.utf8)) {
                await onSpeed(speed)
            }
        }
    }

    private func validate(_ response: URLResponse) throws {
        guard let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status) else {
            throw URLError(.badServerResponse)
        }
    }

    static func direct(address: URL, secret: String) -> Controller? {
        guard ["http", "https"].contains(address.scheme),
              let host = address.host, ["127.0.0.1", "::1", "[::1]", "localhost"].contains(host),
              address.port != nil, address.user == nil, address.password == nil,
              address.path.isEmpty || address.path == "/", address.query == nil, address.fragment == nil else { return nil }
        return Controller(base: address, secret: secret)
    }

}

enum DashboardActivity: Equatable {
    case paused, overview, applications, connections, configuration

    init(visible: Bool, page: Int) {
        guard visible else { self = .paused; return }
        switch page {
        case 0: self = .overview
        case 1: self = .applications
        case 2: self = .connections
        default: self = .configuration
        }
    }

    var needsTraffic: Bool { self == .overview }
    var needsConnections: Bool { self == .overview || self == .applications || self == .connections }
    var needsGroups: Bool { self == .overview || self == .applications }
}

@MainActor final class Monitor: ObservableObject {
    @Published var connected = false
    @Published var snapshot: Snapshot?
    @Published var groups: [String: ProxyCatalog.Proxy] = [:]
    @Published var history: [Sample] = []
    @Published private(set) var appHistory: [AppTrafficSample] = []
    private var appSampler = AppTrafficSampler()

    private(set) var applications: [TrafficApp] = []
    private var controller: Controller?
    private var currentEndpoint: WorkbenchHost.Endpoint?
    private let host: WorkbenchHost?

    init(host: WorkbenchHost? = nil) { self.host = host }

    private(set) var changingSelection = false

    func customRuleSnapshot() async -> RuntimeRuleSnapshot? {
        guard let controller else { return nil }
        do {
            async let rules: RuntimeRuleSnapshot.Catalog = controller.get("rules")
            async let config: RuntimeRuleSnapshot.Config = controller.get("configs")
            return try await RuntimeRuleSnapshot(rules: rules.rules, mode: config.mode)
        } catch {
            return nil
        }
    }

    func connections(for group: String) -> [Connection] {
        (snapshot?.connections ?? []).filter { $0.chains?.contains(group) == true }
    }

    func route(for group: String) -> [String] {
        var current = group
        var visited = Set([group])
        var route: [String] = []
        while let next = groups[current]?.now, !next.isEmpty, visited.insert(next).inserted {
            route.append(next)
            current = next
        }
        return route
    }

    func probe(_ nodes: [String], in group: String, target: ProbeTarget,
               onResult: @MainActor (String, ProbeResult) -> Void) async {
        guard let controller, let options = groups[group]?.all else { return }
        var seen = Set<String>()
        var queue = nodes.filter { options.contains($0) && seen.insert($0).inserted }.makeIterator()
        await withTaskGroup(of: (String, ProbeResult).self) { tasks in
            for _ in 0..<4 {
                guard let node = queue.next() else { break }
                tasks.addTask { (node, await controller.delay(node: node, target: target)) }
            }
            while let (node, result) = await tasks.next(), !Task.isCancelled {
                onResult(node, result)
                if let next = queue.next() {
                    tasks.addTask { (next, await controller.delay(node: next, target: target)) }
                }
            }
        }
    }

    func select(group: String, node: String) async throws {
        guard let controller, !changingSelection,
              let proxy = groups[group], proxy.isSelectable, proxy.all?.contains(node) == true else {
            throw URLError(.resourceUnavailable)
        }
        changingSelection = true
        defer { changingSelection = false }
        if let host {
            guard host.selectNode(group, node) else { throw URLError(.resourceUnavailable) }
            for _ in 0..<20 {
                try await Task.sleep(for: .milliseconds(500))
                let updated: ProxyCatalog = try await controller.get("proxies")
                if updated.proxies[group]?.now == node {
                    groups = updated.proxies.filter { $0.value.now?.isEmpty == false }
                    return
                }
            }
        } else {
            try await controller.select(group: group, node: node)
            let updated: ProxyCatalog = try await controller.get("proxies")
            groups = updated.proxies.filter { $0.value.now?.isEmpty == false }
            if groups[group]?.now == node { return }
        }
        throw URLError(.resourceUnavailable)
    }
    struct Sample: Identifiable {
        let date: Date
        let speed: Speed
        var id: Date { date }

        init(date: Date = Date(), speed: Speed) {
            self.date = date
            self.speed = speed
        }
    }

    private func resetConnection() {
        guard currentEndpoint != nil else { return }
        currentEndpoint = nil
        controller = nil
        connected = false
        snapshot = nil
        groups = [:]
        history = []
        applications = []
        appHistory = []
        appSampler = AppTrafficSampler()
    }

    private func recordApps(_ current: Snapshot, at date: Date) {
        var recent = appHistory.filter { date.timeIntervalSince($0.date) <= 60 }
        recent.append(appSampler.record(current.connections ?? [], at: date))
        let apps = Set(recent.flatMap { $0.counts.keys })
        if apps != Set(applications) {
            applications = apps.sorted {
                if $0 == .unknown { return false }
                if $1 == .unknown { return true }
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
        }
        appHistory = recent
    }

    private func streamTraffic(_ source: Controller) async {
        while !Task.isCancelled {
            do {
                try await source.stream { [weak self] speed in
                    guard let self, !Task.isCancelled else { return }
                    let sample = Sample(speed: speed)
                    var recent = self.history.filter { sample.date.timeIntervalSince($0.date) <= 60 }
                    recent.append(sample)
                    self.history = Array(recent.suffix(60))
                }
            } catch {}
            if !Task.isCancelled { try? await Task.sleep(for: .seconds(1)) }
        }
    }

    // SwiftUI cancels this task on page and window visibility changes. Only real
    // disconnects clear the UI. A cancelled request must not reset a newer session.
    func run(_ activity: DashboardActivity) async {
        guard activity != .paused, !Task.isCancelled else { return }
        appSampler = AppTrafficSampler()
        while !Task.isCancelled {
            guard let endpoint = host?.endpoint(),
                  let source = Controller.direct(address: endpoint.address, secret: endpoint.secret) else {
                resetConnection()
                try? await Task.sleep(for: .seconds(3))
                continue
            }
            if currentEndpoint != endpoint { resetConnection() }
            do {
                try await poll(source, endpoint: endpoint, activity: activity)
            } catch {
                guard !Task.isCancelled else { return }
                resetConnection()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private func poll(_ source: Controller, endpoint: WorkbenchHost.Endpoint,
                      activity: DashboardActivity) async throws {
        var traffic: Task<Void, Never>?
        defer { traffic?.cancel() }
        var nextGroups = ContinuousClock.now
        while !Task.isCancelled, host?.endpoint() == endpoint {
            let current: Snapshot?
            if activity.needsConnections {
                current = try await source.get("connections")
            } else {
                // A small authenticated health check keeps the header accurate
                // without decoding every open connection on the configuration page.
                struct Version: Decodable { let version: String }
                let _: Version = try await source.get("version")
                current = nil
            }
            try Task.checkCancellation()
            guard host?.endpoint() == endpoint else { return }
            if currentEndpoint != endpoint {
                currentEndpoint = endpoint
                controller = source
                connected = true
            }
            if let current {
                snapshot = current
                if activity.needsTraffic {
                    recordApps(current, at: Date())
                    if traffic == nil {
                        traffic = Task { await self.streamTraffic(source) }
                    }
                }
            }
            if activity.needsGroups, ContinuousClock.now >= nextGroups {
                let catalog: ProxyCatalog = try await source.get("proxies")
                try Task.checkCancellation()
                guard host?.endpoint() == endpoint else { return }
                let updated = catalog.proxies.filter { $0.value.now?.isEmpty == false }
                if !changingSelection, updated != groups { groups = updated }
                nextGroups = .now + .seconds(5)
            }
            try await Task.sleep(for: activity.needsConnections ? .seconds(2) : .seconds(5),
                                 tolerance: .milliseconds(200))
        }
    }
}

struct Dashboard: View {
    @StateObject private var monitor: Monitor
    let host: WorkbenchHost?

    init(appearance: Binding<Appearance>, host: WorkbenchHost?) {
        _appearance = appearance
        self.host = host
        _monitor = StateObject(wrappedValue: Monitor(host: host))
    }
    @StateObject private var egress = EgressLookup()
    @State private var filter = ""
    @State private var page = 0
    @State private var windowVisible = false
    private var activity: DashboardActivity { DashboardActivity(visible: windowVisible, page: page) }
    @State private var configSection = 0
    @State private var groupFilter = ""
    @State private var selectedTrafficApp: String?
    private var trafficApp: TrafficApp? { monitor.applications.first { $0.id == selectedTrafficApp } }

    private var chartSamples: [Monitor.Sample] {
        guard let app = trafficApp else { return monitor.history }
        return monitor.appHistory.map { Monitor.Sample(date: $0.date, speed: $0.rates[app] ?? .zero) }
    }
    @State private var selectedGroup: GroupSelection?
    struct GroupSelection: Identifiable {
        let id: String
    }
    @Binding var appearance: Appearance
    @Environment(\.colorScheme) private var scheme
    private var dark: Bool { scheme == .dark }
    private var downloadColor: Color { dark ? Color(red: 0.30, green: 0.91, blue: 0.76) : Color(red: 0.00, green: 0.43, blue: 0.35) }
    private var uploadColor: Color { dark ? Color(red: 0.58, green: 0.64, blue: 1) : Color(red: 0.31, green: 0.28, blue: 0.72) }
    private var surface: Color { dark ? Color(red: 0.09, green: 0.13, blue: 0.19) : .white }
    private var canvas: Color { dark ? Color(red: 0.045, green: 0.072, blue: 0.115) : Color(red: 0.94, green: 0.96, blue: 0.98) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(["网络概览", "应用代理", "活跃连接", "配置"][page]).font(.system(size: 32, weight: .bold))
                    Label(monitor.connected ? "代理引擎已连接" : "代理引擎未连接",
                          systemImage: monitor.connected ? "circle.fill" : "circle.dashed")
                        .font(.subheadline)
                        .foregroundStyle(monitor.connected ? Color.green : Color.secondary)
                }
                Spacer()
                DashboardSegments(title: "页面", labels: ["概览", "应用代理", "连接", "配置"], selection: $page)
                    .frame(width: 290)
                AppearanceButtons(selection: $appearance).fixedSize()
            }
            if page == 0 {
                overview
            } else if page == 3 {
                VStack(alignment: .leading, spacing: 14) {
                    DashboardSegments(title: "配置内容", labels: ["配置文件", "自定义规则"], selection: $configSection)
                        .frame(width: 240)
                    if configSection == 1 {
                        CustomRulesPage(monitor: monitor, surface: surface, accent: downloadColor, host: host)
                    } else {
                        ProfilesPage(appearance: $appearance, surface: surface, host: host)
                    }
                }
            } else if monitor.connected {
                if page == 1 { appProxies } else { connections }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("暂无运行数据").font(.title2)
                    Text("正在尝试连接本机控制器，请检查代理引擎状态。").foregroundStyle(.secondary)
                }.frame(maxHeight: .infinity, alignment: .center)
            }
        }
        .padding(26)
        .frame(minWidth: 730, minHeight: 640)
        .background(canvas)
        .background(DashboardVisibility(visible: $windowVisible))
        .task(id: activity) { [activity] in await monitor.run(activity) }
        .task(id: activity.needsTraffic) {
            guard activity.needsTraffic else { return }
            if egress.state == .idle || (egress.checkedAt.map { Date().timeIntervalSince($0) > 90 } ?? false) {
                await egress.refresh()
            }
        }
        .sheet(item: $selectedGroup) { selection in
            GroupEditor(group: selection.id, monitor: monitor, surface: surface)
        }
    }

    private var overview: some View {
        let app = trafficApp
        let samples = chartSamples
        let count = app.map { monitor.appHistory.last?.counts[$0] ?? 0 } ?? (monitor.snapshot?.connections?.count ?? 0)
        return ScrollView {
        VStack(alignment: .leading, spacing: 16) {
            if let host { NativeControls(host: host, surface: surface, visible: windowVisible, connections: monitor.snapshot?.connections) }
            EgressCard(lookup: egress, surface: surface, accent: downloadColor)
            if monitor.connected {
            HStack(spacing: 12) {
                metric("下载", speed(samples.last?.speed.down), "arrow.down.left", downloadColor)
                metric("上传", speed(samples.last?.speed.up), "arrow.up.right", uploadColor)
                metric("活跃连接", String(count), "point.3.connected.trianglepath.dotted", .indigo)
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("实时流量").font(.title3.bold())
                        Text("最近 60 秒").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("流量范围", selection: Binding(get: { app?.id }, set: { selectedTrafficApp = $0 })) {
                        Text("全部流量").tag(nil as String?)
                        ForEach(monitor.applications) { app in
                            Text(app.name).tag(Optional(app.id))
                        }
                    }
                    .fixedSize()
                }
                trafficChart(samples)
                HStack {
                    if app != nil {
                        Text("按活跃连接采样，可能漏计极短连接").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    legend("下载", downloadColor)
                    legend("上传", uploadColor)
                }
            }
            .padding(18)
            .background(surface, in: RoundedRectangle(cornerRadius: 16))
            appTrafficList
            HStack {
                Text("应用代理").font(.headline)
                Spacer()
                Button("查看全部") { page = 1 }.buttonStyle(.link)
            }
            cardGrid(Array(sortedGroups.prefix(6)))
            } else {
                Text("代理引擎连接后可查看流量和代理组。").foregroundStyle(.secondary)
            }
        }.padding(.bottom, 4)
        }
    }

    private var sortedGroups: [String] {
        monitor.groups.keys.sorted { left, right in
            let leftApp = AppBadge.style(for: left) != nil
            let rightApp = AppBadge.style(for: right) != nil
            if leftApp != rightApp { return leftApp }
            return left.localizedStandardCompare(right) == .orderedAscending
        }
    }

    private var appProxies: some View {
        let groups = sortedGroups.filter {
            groupFilter.isEmpty || $0.localizedCaseInsensitiveContains(groupFilter) ||
            monitor.route(for: $0).contains { $0.localizedCaseInsensitiveContains(groupFilter) }
        }
        return VStack(alignment: .leading, spacing: 14) {
            if let host { ProxyLaunchPanel(host: host, surface: surface) }
            HStack {
                TextField("搜索应用、代理组或节点", text: $groupFilter)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 300)
                Spacer()
                Text("\(groups.count) 个代理组").foregroundStyle(.secondary)
            }
            if groups.isEmpty {
                Text(groupFilter.isEmpty ? "当前配置没有代理组" : "没有匹配的代理组")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView { cardGrid(groups).padding(2) }
            }
        }
    }

    private func cardGrid(_ names: [String]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 205), spacing: 12)], spacing: 12) {
            ForEach(names, id: \.self) { name in
                let route = monitor.route(for: name)
                let count = monitor.connections(for: name).count
                Button { selectedGroup = GroupSelection(id: name) } label: {
                    HStack(spacing: 11) {
                        AppBadge(name: name)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(name).font(.headline).lineLimit(1)
                            Text(route.last.map { $0 == "DIRECT" ? "直连" : $0 } ?? "暂无节点")
                                .font(.subheadline).foregroundStyle(downloadColor).lineLimit(1)
                            Label("\(count) 条活跃连接", systemImage: "circle.fill")
                                .font(.caption2)
                                .foregroundStyle(count > 0 ? (dark ? Color.green : Color(red: 0.0, green: 0.44, blue: 0.24)) : Color.secondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: monitor.groups[name]?.isSelectable == true ? "slider.horizontal.3" : "chevron.right")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(surface, in: RoundedRectangle(cornerRadius: 14))
                    .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder((dark ? Color.white : Color.black).opacity(0.09)) }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("打开代理路由和配置")
            }
        }
    }

    private var appTrafficList: some View {
        let latest = monitor.appHistory.last
        let active = (latest?.counts.keys.map { $0 } ?? []).sorted {
            let lhs = latest?.rates[$0] ?? .zero
            let rhs = latest?.rates[$1] ?? .zero
            let first = lhs.up + lhs.down
            let second = rhs.up + rhs.down
            return first == second ? $0.name.localizedStandardCompare($1.name) == .orderedAscending : first > second
        }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("应用流量").font(.headline)
                Spacer()
                if trafficApp != nil {
                    Button("查看全部流量") { selectedTrafficApp = nil }.buttonStyle(.link)
                }
            }
            if active.isEmpty {
                Text("暂无活跃应用连接").font(.callout).foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 10)], spacing: 10) {
                    ForEach(Array(active.prefix(6))) { app in
                        let rate = latest?.rates[app] ?? .zero
                        Button { selectedTrafficApp = app.id } label: {
                            HStack(spacing: 9) {
                                if let path = app.bundlePath {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                                        .resizable().scaledToFit().frame(width: 25, height: 25)
                                } else {
                                    Image(systemName: "app").frame(width: 25, height: 25)
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(app.name).font(.callout.bold()).lineLimit(1)
                                    HStack(spacing: 6) {
                                        Label(speed(rate.down), systemImage: "arrow.down")
                                            .foregroundStyle(downloadColor)
                                        Label(speed(rate.up), systemImage: "arrow.up")
                                            .foregroundStyle(uploadColor)
                                    }.font(.caption2.monospacedDigit()).lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                            .background(surface, in: RoundedRectangle(cornerRadius: 10))
                            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(
                                selectedTrafficApp == app.id ? downloadColor.opacity(0.8) : .clear
                            ) }
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        .help("查看 \(app.name) 的流量")
                    }
                }
            }
        }
    }

    private func trafficChart(_ samples: [Monitor.Sample]) -> some View {
        let last = samples.last?.date ?? Date()
        let highest = samples.map { max($0.speed.up, $0.speed.down) }.max() ?? 0
        return Chart {
            ForEach(samples) { sample in
                AreaMark(
                    x: .value("时间", sample.date.timeIntervalSince(last)),
                    y: .value("下载", sample.speed.down)
                )
                .foregroundStyle(.linearGradient(colors: [downloadColor.opacity(0.35), downloadColor.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                LineMark(
                    x: .value("时间", sample.date.timeIntervalSince(last)),
                    y: .value("速度", sample.speed.down),
                    series: .value("方向", "下载")
                )
                .foregroundStyle(downloadColor)
                .lineStyle(StrokeStyle(lineWidth: 2))
                LineMark(
                    x: .value("时间", sample.date.timeIntervalSince(last)),
                    y: .value("速度", sample.speed.up),
                    series: .value("方向", "上传")
                )
                .foregroundStyle(uploadColor)
                .lineStyle(StrokeStyle(lineWidth: 2))
            }
        }
        .chartXScale(domain: -60.0...0.0)
        .chartYScale(domain: 0...max(1024, highest))
        .chartXAxis {
            AxisMarks(values: [-60.0, -45.0, -30.0, -15.0, 0.0]) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let seconds = value.as(Double.self) {
                        Text(seconds == 0 ? "现在" : "\(abs(Int(seconds))) 秒前")
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine()
                AxisValueLabel {
                    if let number = value.as(Int64.self) { Text(speed(number)).font(.caption2) }
                }
            }
        }
        .frame(height: 215)
        .overlay {
            if samples.count < 2 {
                Text("正在采集流量…").foregroundStyle(.secondary)
            }
        }
        .accessibilityLabel("最近 60 秒实时上传和下载图")
        .accessibilityValue("\(samples.count) 个流量采样点")
    }

    private func legend(_ label: String, _ color: Color) -> some View {
        Label(label, systemImage: "circle.fill")
            .font(.caption)
            .foregroundStyle(color)
    }

    private var connections: some View {
        let all = monitor.snapshot?.connections ?? []
        let filtered = filter.isEmpty ? all : all.filter {
            $0.target.localizedCaseInsensitiveContains(filter) ||
            $0.application.name.localizedCaseInsensitiveContains(filter) ||
            ($0.chains ?? []).contains { $0.localizedCaseInsensitiveContains(filter) }
        }
        return VStack(alignment: .leading) {
            TextField("搜索应用、域名、IP 或代理", text: $filter).textFieldStyle(.roundedBorder)
            Text("\(filtered.count) 条连接").foregroundStyle(.secondary)
            Table(filtered) {
                TableColumn("应用") { connection in Text(connection.application.name) }
                TableColumn("目标") { connection in Text(connection.target) }
                TableColumn("代理链") { connection in Text(connection.chains?.joined(separator: " → ") ?? "—") }
            }
        }
    }

    private func metric(_ label: String, _ value: String, _ icon: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(label, systemImage: icon).foregroundStyle(color)
            Text(value).font(.title2.monospacedDigit())
        }.frame(maxWidth: .infinity, alignment: .leading).padding(14)
            .background(surface, in: RoundedRectangle(cornerRadius: 12))
    }

    private func speed(_ value: Int64?) -> String {
        guard let value else { return "—" }
        if value == 0 { return "0 B/s" }
        return ByteCountFormatter.string(fromByteCount: value, countStyle: .file) + "/s"
    }
}

private struct AppBadge: View {
    struct Style {
        let symbol: String
        let color: Color
        let brand: String?
    }

    static func style(for name: String) -> Style? {
        switch name.lowercased() {
        case "chatgpt": Style(symbol: "sparkles", color: .mint, brand: "chatgpt")
        case "copilot": Style(symbol: "sparkles.rectangle.stack", color: .purple, brand: "copilot")
        case "netflix": Style(symbol: "play.rectangle.fill", color: .red, brand: "netflix")
        case "steam": Style(symbol: "gamecontroller.fill", color: .blue, brand: "steam")
        case "telegram": Style(symbol: "paperplane.fill", color: .cyan, brand: "telegram")
        case "tiktok": Style(symbol: "music.note", color: .pink, brand: "tiktok")
        case "抖音": Style(symbol: "music.note", color: .pink, brand: "douyin")
        case "twitter", "x": Style(symbol: "at", color: .gray, brand: "x")
        case "whatsapp": Style(symbol: "phone.bubble.fill", color: .green, brand: "whatsapp")
        case "哔哩哔哩", "bilibili": Style(symbol: "tv", color: .pink, brand: "bilibili")
        case "苹果服务": Style(symbol: "apple.logo", color: .gray, brand: "apple")
        case "谷歌服务": Style(symbol: "magnifyingglass", color: .blue, brand: "google")
        case "微软服务": Style(symbol: "square.grid.2x2.fill", color: .indigo, brand: "microsoft")
        default: nil
        }
    }

    let name: String
    var body: some View {
        let badge = Self.style(for: name) ?? Style(symbol: "point.3.connected.trianglepath.dotted", color: .indigo, brand: nil)
        Group {
            if let brand = badge.brand,
               let url = WorkbenchResources.bundle.url(forResource: brand, withExtension: "png", subdirectory: "BrandIcons"),
               let icon = NSImage(contentsOf: url) {
                Image(nsImage: icon).resizable().scaledToFit().padding(6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.white, in: RoundedRectangle(cornerRadius: 11))
            } else {
                Image(systemName: badge.symbol)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(badge.color)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(badge.color.opacity(0.17), in: RoundedRectangle(cornerRadius: 11))
            }
        }
        .frame(width: 38, height: 38)
        .accessibilityHidden(true)
    }
}

private struct GroupEditor: View {
    let group: String
    @ObservedObject var monitor: Monitor
    let surface: Color
    @Environment(\.dismiss) private var dismiss
    @State private var proposed = ""
    @State private var status = ""
    @State private var saving = false
    @State private var didFail = false
    @State private var selectedDestination: ProbeTarget?
    @State private var measuredTarget: ProbeTarget?
    @State private var results: [String: ProbeResult] = [:]
    @State private var probeTask: Task<Void, Never>?
    @State private var showResults = false

    var body: some View {
        let proxy = monitor.groups[group]
        let route = monitor.route(for: group)
        let active = monitor.connections(for: group)
        let targets = ProbeTarget.choices(for: group, connections: active)
        let target = selectedDestination.flatMap { targets.contains($0) ? $0 : nil } ?? targets.first
        let currentResults = measuredTarget == target ? results : [:]
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                AppBadge(name: group)
                VStack(alignment: .leading) {
                    Text(group).font(.title2.bold())
                    Text("代理配置").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("当前路由").font(.headline)
                Text(([group] + route.map { $0 == "DIRECT" ? "直连" : $0 }).joined(separator: " → "))
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14).background(surface, in: RoundedRectangle(cornerRadius: 12))
            if let proxy, proxy.isSelectable, let options = proxy.all, !options.isEmpty {
                HStack {
                    Picker("节点", selection: $proposed) {
                        if !options.contains(proposed) { Text("选择节点").tag(proposed) }
                        ForEach(options, id: \.self) { Text(pickerLabel($0, results: currentResults)).tag($0) }
                    }
                    Button("应用") {
                        let node = proposed
                        saving = true
                        status = ""
                        Task { @MainActor in
                            defer { saving = false }
                            do {
                                try await monitor.select(group: group, node: node)
                                didFail = false
                                status = "已切换到 " + (node == "DIRECT" ? "直连" : node)
                            } catch {
                                didFail = true
                                status = "未能确认切换结果，请查看当前路由后重试。"
                            }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(saving || !options.contains(proposed) || proposed == proxy.now)
                }
                .disabled(saving)
            } else {
                Text(proxy == nil ? "当前配置未提供该代理组。" : "此代理组会自动选择节点。")
                    .foregroundStyle(.secondary)
            }
            if let options = proxy?.all, !options.isEmpty {
                if let target {
                    probeControls(options: options, selectable: proxy?.isSelectable == true,
                                  targets: targets, target: target, results: currentResults)
                } else {
                    Text("暂无可测速的应用域名。先打开该应用产生连接，再回来测速。")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            if saving { ProgressView("正在切换…").controlSize(.small) }
            if !status.isEmpty { Text(status).font(.callout).foregroundStyle(didFail ? Color.orange : Color.green) }
            Text("活跃连接 · \(active.count)").font(.headline)
            if active.isEmpty {
                Text("当前没有经过此代理组的连接").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Table(active) {
                    TableColumn("目标") { Text($0.target) }
                    TableColumn("命中规则") { connection in
                        Text([connection.rule, connection.rulePayload].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    }
                }
            }
        }
        .padding(24)
        .frame(width: 680, height: 505)
        .onAppear { proposed = monitor.groups[group]?.now ?? "" }
        .onDisappear { probeTask?.cancel() }
    }

    private func nodeLabel(_ node: String) -> String { node == "DIRECT" ? "直连" : node }

    private func pickerLabel(_ node: String, results: [String: ProbeResult]) -> String {
        guard let result = results[node] else { return nodeLabel(node) }
        return nodeLabel(node) + " · " + result.label
    }

    private func probeControls(options: [String], selectable: Bool,
                               targets: [ProbeTarget], target: ProbeTarget,
                               results: [String: ProbeResult]) -> some View {
        let sorted = options.filter { results[$0] != nil }.sorted {
            let first = results[$0]?.rank ?? .max
            let second = results[$1]?.rank ?? .max
            return first == second ? $0.localizedStandardCompare($1) == .orderedAscending : first < second
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                if targets.count > 1 {
                    Picker("测速域名", selection: Binding(get: { target }, set: { selectedDestination = $0 })) {
                        ForEach(targets) { Text($0.host).tag($0) }
                    }
                    .frame(maxWidth: 320)
                    .disabled(probeTask != nil)
                } else {
                    LabeledContent("测速域名", value: target.host).fixedSize()
                }
                Spacer()
                if selectable {
                    Button("测所选") { measure([proposed], target: target) }
                        .disabled(probeTask != nil || !options.contains(proposed))
                }
                Button("全部测速") {
                    measure(options, target: target)
                    showResults = true
                }.disabled(probeTask != nil)
                Button("查看结果") { showResults.toggle() }.disabled(sorted.isEmpty)
                    .popover(isPresented: $showResults, arrowEdge: .bottom) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("节点延迟 · " + target.host).font(.headline)
                            ScrollView {
                                LazyVStack(spacing: 0) {
                                    ForEach(sorted, id: \.self) { node in
                                        if let result = results[node] {
                                            HStack {
                                                Text(nodeLabel(node)).lineLimit(1)
                                                Spacer()
                                                Text(result.label).monospacedDigit().foregroundStyle(result.color)
                                                if selectable {
                                                    Button("选中") { proposed = node; showResults = false }
                                                        .buttonStyle(.borderless)
                                                        .disabled(saving)
                                                }
                                            }.padding(.vertical, 6)
                                            Divider()
                                        }
                                    }
                                }
                            }.frame(maxHeight: 300)
                        }.padding(16).frame(width: 360)
                    }
            }
            if let result = results[proposed] {
                Label(nodeLabel(proposed) + " · " + result.label, systemImage: "speedometer")
                    .font(.callout).foregroundStyle(result.color)
            }
        }
    }

    private func measure(_ nodes: [String], target: ProbeTarget) {
        guard probeTask == nil, !nodes.isEmpty else { return }
        if measuredTarget != target { results = [:] }
        measuredTarget = target
        for node in nodes { results[node] = .measuring }
        probeTask = Task { @MainActor in
            await monitor.probe(nodes, in: group, target: target) { node, result in
                results[node] = result
            }
            if !Task.isCancelled {
                for node in nodes {
                    if case .measuring? = results[node] { results[node] = .unavailable }
                }
            }
            probeTask = nil
        }
    }
}
