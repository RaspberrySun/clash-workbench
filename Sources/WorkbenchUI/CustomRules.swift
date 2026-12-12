import AppKit
import SwiftUI

struct RuntimeRuleSnapshot {
    struct Rule: Decodable {
        struct Details: Decodable {
            let disabled: Bool?
            let hitCount: Int?
        }
        let index: Int?
        let type: String
        let payload: String
        let proxy: String
        let extra: Details?
        var key: RuleKey { RuleKey(kind: type, condition: payload, action: proxy) }
    }
    struct Catalog: Decodable { let rules: [Rule] }
    struct Config: Decodable { let mode: String? }
    let rules: [Rule]
    let mode: String?

    var modeLabel: String {
        switch mode?.lowercased() {
        case "rule": "规则模式"
        case "global": "全局模式"
        case "direct": "直连模式"
        default: "模式未知"
        }
    }
}

struct RuleKey: Hashable {
    let kind: String
    let condition: String
    let action: String

    init(kind: String, condition: String, action: String) {
        self.kind = kind.uppercased().filter { $0.isLetter || $0.isNumber }
        if ["DOMAIN", "DOMAINSUFFIX", "DOMAINKEYWORD", "GEOSITE", "GEOIP"].contains(self.kind) {
            self.condition = condition.lowercased()
        } else {
            self.condition = condition
        }
        self.action = action
    }
}

struct CustomRule: Identifiable {
    enum Placement: String {
        case prepend = "前置"
        case append = "后置"
    }
    let id: Int
    let original: String
    let placement: Placement
    let kind: String
    let condition: String
    let action: String
    let arguments: [String]

    init(id: Int, line: String, placement: Placement) {
        self.id = id
        self.original = line
        self.placement = placement
        let fields = Self.split(line)
        let type = fields.first ?? ""
        kind = type
        let terminal = type.uppercased() == "MATCH"
        let actionIndex = terminal ? 1 : 2
        condition = terminal ? "" : (fields.count > 1 ? fields[1] : "")
        action = fields.count > actionIndex ? fields[actionIndex] : ""
        arguments = fields.count > actionIndex + 1 ? Array(fields.dropFirst(actionIndex + 1)) : []
    }

    var key: RuleKey? { action.isEmpty ? nil : RuleKey(kind: kind, condition: condition, action: action) }
    var conditionLabel: String { condition.isEmpty ? (kind == "MATCH" ? "所有未匹配流量" : original) : condition }
    var actionLabel: String {
        switch action {
        case "DIRECT": "直连"
        case "REJECT", "REJECT-DROP": "拦截"
        case "": "未知"
        default: action
        }
    }

    private static func split(_ line: String) -> [String] {
        var start = line.startIndex
        var stack: [Character] = []
        var quote: Character?
        var escaped = false
        var result: [String] = []
        for index in line.indices {
            let character = line[index]
            if escaped { escaped = false; continue }
            if character == "\\" { escaped = true; continue }
            if let current = quote {
                if character == current { quote = nil }
                continue
            }
            if character == "\"" || character == "'" {
                quote = character
            } else if character == "(" || character == "[" || character == "{" {
                stack.append(character)
            } else if character == ")" || character == "]" || character == "}" {
                if !stack.isEmpty { stack.removeLast() }
            } else if character == "," && stack.isEmpty {
                result.append(line[start..<index].trimmingCharacters(in: .whitespaces))
                start = line.index(after: index)
            }
        }
        result.append(line[start...].trimmingCharacters(in: .whitespaces))
        return result
    }
}

struct CustomRuleFile: Decodable, Sendable {
    let prepend: [String]
    let append: [String]

    static func read(_ url: URL) throws -> Self {
        guard FileManager.default.fileExists(atPath: url.path) else { return Self(prepend: [], append: []) }
        let info = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard info.isRegularFile == true, let fileSize = info.fileSize, fileSize <= 8 * 1024 * 1024 else {
            throw ProfileError.invalid
        }
        let script = #"""
        require 'yaml'
        require 'json'
        body = YAML.safe_load(STDIN.read, aliases: false) || {}
        abort unless body.is_a?(Hash)
        profile = body['profile'] || {}
        abort unless profile.is_a?(Hash)
        arrays = %w[prepend-rules append-rules].map { |key|
          value = profile[key] || []
          abort unless value.is_a?(Array) && value.all? { |item| item.is_a?(String) }
          value
        }
        puts JSON.generate({prepend: arrays[0], append: arrays[1]})
        """#
        return try ProfileStore.decodeYAML(Data(contentsOf: url), script: script, as: Self.self)
    }

    var entries: [CustomRule] {
        (prepend.map { ($0, CustomRule.Placement.prepend) } + append.map { ($0, .append) })
            .enumerated().map { CustomRule(id: $0.offset, line: $0.element.0, placement: $0.element.1) }
    }
}

struct CustomRulesPage: View {
    @ObservedObject var monitor: Monitor
    let surface: Color
    let accent: Color
    let host: WorkbenchHost?
    private var ruleFileURL: URL {
        let directory = host?.configurationDirectory ?? ProfileStore.standalone.root
        return directory.appendingPathComponent(".profile_mixin.yaml")
    }
    @State private var rules: [CustomRule] = []
    @State private var runtime: RuntimeRuleSnapshot?
    @State private var matches: [RuleKey: RuntimeRuleSnapshot.Rule] = [:]
    @State private var query = ""
    @State private var loading = false
    @State private var invalidSource = false

    var body: some View {
        let visible = rules.filter { query.isEmpty || $0.original.localizedCaseInsensitiveContains(query) }
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("ClashFX 自定义分流").font(.title2.bold())
                    Text(runtime.map { "当前运行 · " + $0.modeLabel } ?? "暂时无法核对运行中的规则")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    Task { await refresh() }
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }.disabled(loading)
                if let host {
                    Button("编辑自定义规则") { host.perform(.editCustomRules) }
                }
                Button("在 Finder 中显示") {
                    NSWorkspace.shared.activateFileViewerSelecting([ruleFileURL])
                }.disabled(!FileManager.default.fileExists(atPath: ruleFileURL.path))
            }
            HStack(spacing: 12) {
                summary("自定义规则", value: String(rules.count), icon: "list.bullet")
                summary("运行中匹配", value: runtime == nil ? "—" : String(rules.filter {
                    match(for: $0).map { $0.extra?.disabled != true } == true
                }.count), icon: "checkmark.circle")
                summary("直连规则", value: String(rules.filter { $0.action == "DIRECT" }.count), icon: "arrow.turn.up.right")
            }
            TextField("搜索域名、规则或策略", text: $query).textFieldStyle(.roundedBorder)
            if loading && rules.isEmpty {
                ProgressView("读取自定义规则…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if visible.isEmpty {
                Text(invalidSource ? "无法读取自定义规则文件" : (query.isEmpty ? "暂无自定义规则" : "没有匹配的规则"))
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Table(visible) {
                    TableColumn("匹配目标") { rule in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(rule.conditionLabel).lineLimit(1).textSelection(.enabled)
                            Text(([rule.placement.rawValue, rule.kind] + rule.arguments).joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }.padding(.vertical, 4).help(rule.original)
                    }
                    TableColumn("策略") { rule in
                        Label(rule.actionLabel, systemImage: rule.action == "DIRECT" ? "arrow.turn.up.right" : "point.3.connected.trianglepath.dotted")
                            .foregroundStyle(rule.action == "DIRECT" ? accent : Color.primary)
                    }.width(min: 90, ideal: 115)
                    TableColumn("运行状态") { rule in
                        status(rule)
                    }.width(min: 125, ideal: 150)
                }.background(surface, in: RoundedRectangle(cornerRadius: 10))
            }
            Text("来源 .profile_mixin.yaml · 运行中匹配按类型、目标和策略核对。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .task(id: monitor.connected) { await refresh() }
    }

    private func match(for rule: CustomRule) -> RuntimeRuleSnapshot.Rule? {
        rule.key.flatMap { matches[$0] }
    }

    private func status(_ rule: CustomRule) -> some View {
        let live = match(for: rule)
        return VStack(alignment: .leading, spacing: 3) {
            if let live {
                let disabled = live.extra?.disabled == true
                Label(disabled ? "已禁用" : "已加载", systemImage: disabled ? "pause.circle" : "checkmark.circle")
                    .foregroundStyle(disabled ? Color.secondary : accent)
                let parts = [live.index.map { "第 \($0 + 1) 条" }, live.extra?.hitCount.map { "命中 \($0)" }].compactMap { $0 }
                if !parts.isEmpty {
                    Text(parts.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text(runtime == nil ? "待核对" : "未匹配").foregroundStyle(.secondary)
            }
        }.padding(.vertical, 4)
    }

    private func summary(_ title: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title2.monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12).background(surface, in: RoundedRectangle(cornerRadius: 11))
    }

    private func refresh() async {
        loading = true
        defer { if !Task.isCancelled { loading = false } }
        let file = ruleFileURL
        async let disk = Task.detached { Result { try CustomRuleFile.read(file) } }.value
        async let current = monitor.customRuleSnapshot()
        let (saved, live) = await (disk, current)
        guard !Task.isCancelled else { return }
        switch saved {
        case .success(let document):
            rules = document.entries
            invalidSource = false
        case .failure:
            rules = []
            invalidSource = true
        }
        runtime = live
        matches = [:]
        for rule in live?.rules ?? [] {
            if let previous = matches[rule.key], previous.extra?.disabled != true { continue }
            matches[rule.key] = rule
        }
    }
}
