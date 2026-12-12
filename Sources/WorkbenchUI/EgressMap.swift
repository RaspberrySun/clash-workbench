import AppKit
import Network
import SwiftUI

struct PublicEgress: Decodable {
    struct Provider: Decodable { let isp: String? }
    let success: Bool
    let ip: String?
    let country: String?
    let countryCode: String?
    let region: String?
    let city: String?
    let latitude: Double?
    let longitude: Double?
    let connection: Provider?

    enum CodingKeys: String, CodingKey {
        case success, ip, country, region, city, latitude, longitude, connection
        case countryCode = "country_code"
    }

    var validIP: String? {
        guard let ip, IPv4Address(ip) != nil || IPv6Address(ip) != nil else { return nil }
        return ip
    }

    var regionName: String {
        if let countryCode, let localized = Locale(identifier: "zh-Hans").localizedString(forRegionCode: countryCode) {
            return localized
        }
        return country ?? "未知归属地"
    }

    var locality: String? {
        var seen = Set<String>()
        let names = [region, city].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter {
            !$0.isEmpty && $0 != country && $0 != regionName && seen.insert($0.lowercased()).inserted
        }
        return names.isEmpty ? nil : names.joined(separator: " · ")
    }

    var coordinate: (longitude: Double, latitude: Double)? {
        guard let longitude, let latitude,
              (-180...180).contains(longitude), (-90...90).contains(latitude) else { return nil }
        return (longitude, latitude)
    }
}

@MainActor final class EgressLookup: ObservableObject {
    enum State: Equatable { case idle, loading, ready, failed }

    @Published private(set) var state = State.idle
    @Published private(set) var egress: PublicEgress?
    @Published private(set) var checkedAt: Date?

    private static let endpoint = URL(string: "https://ipwho.is/?fields=success,ip,country,country_code,region,city,latitude,longitude,connection.isp")!

    func refresh() async {
        guard state != .loading else { return }
        state = .loading
        do {
            let result = try await Self.query()
            checkedAt = Date()
            egress = result
            state = .ready
        } catch {
            if Task.isCancelled {
                state = egress == nil ? .idle : .ready
            } else {
                state = .failed
            }
        }
    }

    static func query() async throws -> PublicEgress {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 7
        config.timeoutIntervalForResource = 9
        config.urlCache = nil
        config.httpCookieStorage = nil
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(from: endpoint)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.scheme == "https", http.url?.host == endpoint.host else {
            throw URLError(.badServerResponse)
        }
        let result = try JSONDecoder().decode(PublicEgress.self, from: data)
        guard result.success, result.validIP != nil else { throw URLError(.cannotParseResponse) }
        return result
    }
}

struct EgressCard: View {
    @ObservedObject var lookup: EgressLookup
    let surface: Color
    let accent: Color

    var body: some View {
        HStack(spacing: 20) {
            details.frame(width: 205, alignment: .leading)
            WorldMap(location: lookup.egress, accent: accent)
                .frame(maxWidth: .infinity)
        }
        .frame(height: 172)
        .padding(14)
        .background(surface, in: RoundedRectangle(cornerRadius: 16))
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("公网出口", systemImage: "globe").font(.headline)
                Spacer()
                Button {
                    Task { await lookup.refresh() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .disabled(lookup.state == .loading)
                .help("刷新公网 IP")
                .accessibilityLabel("刷新公网 IP")
            }
            if let info = lookup.egress, let ip = info.validIP {
                Text(info.regionName).font(.system(size: 24, weight: .semibold)).lineLimit(1)
                if let locality = info.locality {
                    Text(locality).font(.caption).foregroundStyle(.secondary).lineLimit(1).help(locality)
                }
                Text(ip).font(.system(.callout, design: .monospaced).weight(.medium))
                    .foregroundStyle(accent).lineLimit(1).minimumScaleFactor(0.72).textSelection(.enabled)
                if let isp = info.connection?.isp, !isp.isEmpty {
                    Text(isp).font(.caption).foregroundStyle(.secondary).lineLimit(1).help(isp)
                }
                if lookup.state == .loading {
                    Text("正在刷新…").font(.caption).foregroundStyle(.secondary)
                } else if lookup.state == .failed {
                    Text("刷新失败，显示上次结果").font(.caption).foregroundStyle(.orange)
                } else if let date = lookup.checkedAt {
                    Text("查询于 " + date.formatted(date: .omitted, time: .shortened))
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else if lookup.state == .failed {
                Text("暂时无法查询归属地").font(.callout).foregroundStyle(.secondary)
                Text("点刷新重新查询公网出口。").font(.caption).foregroundStyle(.secondary)
            } else {
                ProgressView("正在查询公网 IP…").controlSize(.small)
            }
        }.padding(.leading, 4)
        .help("显示 ipwho.is 本次请求看到的公网 IP。不同应用或站点可能走不同的路由，归属地为估算。")
    }
}

private struct WorldMap: View {
    // Land outlines from Natural Earth 1:110m v5.1.2 (public domain).
    private static let land: [[[[Double]]]] = {
        guard let url = WorkbenchResources.bundle.url(forResource: "WorldLand", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([[[[Double]]]].self, from: data)) ?? []
    }()

    let location: PublicEgress?
    let accent: Color
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { context, size in
            let span: CGFloat = 146
            let scale: CGFloat = min((size.width - 10) / 360, (size.height - 12) / span)
            guard scale > 0 else { return }
            let left = (size.width - 360 * scale) / 2
            let top = (size.height - span * scale) / 2

            func point(_ x: Double, _ y: Double) -> CGPoint {
                CGPoint(x: left + CGFloat(x + 180) * scale, y: top + CGFloat(84 - y) * scale)
            }

            var grid = Path()
            for x in stride(from: -150.0, through: 150.0, by: 30) {
                grid.move(to: point(x, 84))
                grid.addLine(to: point(x, -62))
            }
            for y in stride(from: -60.0, through: 60.0, by: 30) {
                grid.move(to: point(-180, y))
                grid.addLine(to: point(180, y))
            }
            context.stroke(grid, with: .color(.secondary.opacity(0.18)), style: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))

            let fill = scheme == .dark ? Color(red: 0.18, green: 0.27, blue: 0.36) : Color(red: 0.76, green: 0.84, blue: 0.90)
            for polygon in Self.land {
                var shape = Path()
                for ring in polygon {
                    guard let first = ring.first, first.count == 2 else { continue }
                    shape.move(to: point(first[0], first[1]))
                    for vertex in ring.dropFirst() where vertex.count == 2 {
                        shape.addLine(to: point(vertex[0], vertex[1]))
                    }
                    shape.closeSubpath()
                }
                context.fill(shape, with: .color(fill), style: FillStyle(eoFill: true))
            }

            if let coordinate = location?.coordinate {
                let pin = point(coordinate.longitude, min(84, max(-62, coordinate.latitude)))
                func circle(_ radius: CGFloat) -> Path {
                    Path(ellipseIn: CGRect(x: pin.x - radius, y: pin.y - radius, width: radius * 2, height: radius * 2))
                }
                context.fill(circle(13), with: .color(accent.opacity(0.20)))
                context.stroke(circle(9), with: .color(accent.opacity(0.55)), lineWidth: 1)
                context.fill(circle(4.5), with: .color(accent))
                context.stroke(circle(4.5), with: .color(.white.opacity(0.85)), lineWidth: 1)
            }
        }
        .background(accent.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityLabel("公网出口世界地图")
        .accessibilityValue(location?.regionName ?? "未知")
    }
}
