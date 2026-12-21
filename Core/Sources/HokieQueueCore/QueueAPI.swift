import Foundation

public struct SupabaseConfig: Sendable {
    public var url: URL
    public var anonKey: String
    public init(url: URL, anonKey: String) { self.url = url; self.anonKey = anonKey }
}

public enum QueueAPIError: Error, Equatable {
    case http(status: Int, path: String)
    case badResponse
}

public final class QueueAPI: Sendable {
    private let config: SupabaseConfig
    private let session: URLSession
    static let pageSize = 1000

    /// Default session: requests give up after 15 s so a dead network falls back to the cache quickly.
    public static let defaultSession: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 15
        return URLSession(configuration: cfg)
    }()

    public init(config: SupabaseConfig, session: URLSession = QueueAPI.defaultSession) {
        self.config = config
        self.session = session
    }

    public func fetchSnapshot(now: Date = .now) async throws -> Snapshot {
        async let spots: [Spot] = fetchAll("spots", query: "select=*&active=eq.true", order: "id")
        async let periods: [OpenPeriod] = fetchAll("open_periods", query: "select=*", order: "spot_id,weekday,opens_min")
        async let estimates: [Estimate] = fetchAll("estimates", query: "select=*", order: "spot_id,weekday,slot_start,day_type")
        async let days: [GameDayRow] = fetchAll("game_days", query: "select=date", order: "date")
        async let gym: [GymReading] = fetchAll("gym_latest", query: "select=spot_id,percent,fetched_at", order: "spot_id")
        async let live = try? fetchRecentTimings()   // optional: never fails the snapshot
        let liveRows = await live ?? []
        return try await Snapshot(spots: spots, periods: periods, estimates: estimates,
                                  gameDays: Set(days.map(\.date)), gym: gym, fetchedAt: now,
                                  liveTimings: Dictionary(liveRows.map { ($0.spotId, $0) }, uniquingKeysWith: { a, _ in a }))
    }

    /// Recent student timings per spot (`POST /rest/v1/rpc/recent_timings`, aggregated server-side).
    public func fetchRecentTimings() async throws -> [LiveTiming] {
        var req = URLRequest(url: config.url.appendingPathComponent("rest/v1/rpc/recent_timings"))
        req.httpMethod = "POST"
        applyAuth(&req)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.httpBody = Data("{}".utf8)
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw QueueAPIError.badResponse }
        guard http.statusCode == 200 else { throw QueueAPIError.http(status: http.statusCode, path: req.url?.path ?? "") }
        return try Self.makeDecoder().decode([LiveTiming].self, from: data)
    }

    /// 409 (already answered today) counts as success.
    public func submit(_ f: FeedbackSubmission) async throws {
        try await insert(f, into: "feedback", okStatuses: [201, 409])
    }

    /// One timed wait. Only 201 is success.
    public func submit(_ t: TimingSubmission) async throws {
        try await insert(t, into: "timings", okStatuses: [201])
    }

    // MARK: - Internals

    private struct GameDayRow: Decodable { var date: String }

    private func insert<T: Encodable>(_ row: T, into table: String, okStatuses: Set<Int>) async throws {
        var req = URLRequest(url: config.url.appendingPathComponent("rest/v1/\(table)"))
        req.httpMethod = "POST"
        applyAuth(&req)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        req.httpBody = try JSONEncoder().encode(row)
        let (_, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw QueueAPIError.badResponse }
        guard okStatuses.contains(http.statusCode) else {
            throw QueueAPIError.http(status: http.statusCode, path: req.url?.path ?? "")
        }
    }

    private func applyAuth(_ req: inout URLRequest) {
        req.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(config.anonKey)", forHTTPHeaderField: "Authorization")
    }

    private func fetchAll<T: Decodable>(_ table: String, query: String, order: String) async throws -> [T] {
        var all: [T] = []
        var offset = 0
        while true {
            let page: [T] = try await fetchPage(table, query: "\(query)&order=\(order)&limit=\(Self.pageSize)&offset=\(offset)")
            all += page
            if page.count < Self.pageSize { return all }
            offset += Self.pageSize
        }
    }

    private func fetchPage<T: Decodable>(_ table: String, query: String) async throws -> [T] {
        let base = config.url.appendingPathComponent("rest/v1/\(table)")
        guard var comps = URLComponents(url: base, resolvingAgainstBaseURL: false) else { throw QueueAPIError.badResponse }
        comps.percentEncodedQuery = query
        guard let url = comps.url else { throw QueueAPIError.badResponse }
        var req = URLRequest(url: url)
        applyAuth(&req)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw QueueAPIError.badResponse }
        guard http.statusCode == 200 else { throw QueueAPIError.http(status: http.statusCode, path: url.path) }
        return try Self.makeDecoder().decode([T].self, from: data)
    }

    static func makeDecoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        d.dateDecodingStrategy = .custom { decoder in
            let s = try decoder.singleValueContainer().decode(String.self)
            if let date = parseTimestamp(s) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                    debugDescription: "Unparseable timestamp: \(s)"))
        }
        return d
    }

    /// Handles `2027-01-20T17:10:00+00:00` and `2027-01-20T17:10:00.123456+00:00`.
    static func parseTimestamp(_ s: String) -> Date? {
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let d = plain.date(from: s) { return d }
        // Split off the fraction manually; formatter fractional support is unreliable past 3 digits.
        guard let dot = s.firstIndex(of: "."),
              let tz = s[dot...].firstIndex(where: { $0 == "+" || $0 == "-" || $0 == "Z" }) else { return nil }
        let digits = s[s.index(after: dot)..<tz]
        guard !digits.isEmpty, digits.allSatisfy(\.isNumber), let frac = Double("0." + digits),
              let base = plain.date(from: String(s[..<dot]) + String(s[tz...])) else { return nil }
        return base.addingTimeInterval(frac)
    }
}
