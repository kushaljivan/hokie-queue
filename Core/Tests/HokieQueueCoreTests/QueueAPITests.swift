import Testing
import Foundation
@testable import HokieQueueCore

final class Stub: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) -> (Int, Data)
    private static let lock = NSLock()
    nonisolated(unsafe) private static var _handler: Handler?
    nonisolated(unsafe) private static var _requests: [URLRequest] = []

    static func set(_ h: @escaping Handler) { lock.lock(); _handler = h; _requests = []; lock.unlock() }
    static var requests: [URLRequest] { lock.lock(); defer { lock.unlock() }; return _requests }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Stub.lock.lock()
        Stub._requests.append(request)
        let h = Stub._handler
        Stub.lock.unlock()
        let (status, data) = h?(request) ?? (500, Data())
        let resp = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

private func makeAPI() -> QueueAPI {
    let cfg = URLSessionConfiguration.ephemeral
    cfg.protocolClasses = [Stub.self]
    return QueueAPI(config: SupabaseConfig(url: URL(string: "https://x.supabase.co")!, anonKey: "KEY"),
                    session: URLSession(configuration: cfg))
}

private func json(_ s: String) -> Data { Data(s.utf8) }

private let smallHandler: @Sendable (URLRequest) -> (Int, Data) = { req in
    switch req.url!.path {
    case "/rest/v1/spots":
        return (200, json(#"[{"id":"d2","name":"D2","category":"dining","display":"minutes","parent_id":"hall","is_hall":false,"subtitle":null,"latitude":37.2,"longitude":-80.4,"sort_order":1,"active":true},{"id":"hall","name":"Hall","category":"dining","display":"minutes","parent_id":null,"is_hall":true,"sort_order":0,"active":true}]"#))
    case "/rest/v1/open_periods":
        return (200, json(#"[{"spot_id":"d2","weekday":6,"opens_min":600,"closes_min":1500}]"#))
    case "/rest/v1/estimates":
        return (200, json(#"[{"spot_id":"d2","weekday":6,"slot_start":660,"value":7,"day_type":"game_day"}]"#))
    case "/rest/v1/game_days":
        return (200, json(#"[{"date":"2027-09-04"}]"#))
    case "/rest/v1/gym_latest":
        return (200, json(#"[{"spot_id":"gym","percent":42,"fetched_at":"2027-01-20T17:10:00.123456+00:00"}]"#))
    default: return (404, Data())
    }
}

@Suite(.serialized) struct QueueAPITests {
    @Test func test_default_session_times_out_after_15s() {
        #expect(QueueAPI.defaultSession.configuration.timeoutIntervalForRequest == 15)
    }

    @Test func test_fetch_builds_snapshot_from_five_tables() async throws {
        Stub.set(smallHandler)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let s = try await makeAPI().fetchSnapshot(now: now)
        #expect(s.spots.count == 2)
        #expect(s.spots.first { $0.id == "d2" }?.parentId == "hall")
        #expect(s.periods.count == 1)
        #expect(s.periods[0].closesMin == 1500)
        #expect(s.estimates.count == 1)
        #expect(s.estimates[0].dayType == .gameDay)
        #expect(s.gameDays.contains("2027-09-04"))
        #expect(s.gym.count == 1 && s.gym[0].percent == 42)
        #expect(s.fetchedAt == now)
        let queries = Stub.requests.compactMap { $0.url?.query }
        #expect(queries.contains { $0.contains("active=eq.true") })
        #expect(Stub.requests.count == 6)
        #expect(s.liveTimings.isEmpty)   // rpc 404s in this handler: no live timings, snapshot still loads
    }

    @Test func test_fetch_recent_timings_posts_rpc_and_decodes() async throws {
        Stub.set { req in
            guard req.url!.path == "/rest/v1/rpc/recent_timings" else { return (404, Data()) }
            return (200, json(#"[{"spot_id":"burger-37","wait_minutes":8,"sample_count":3,"last_at":"2027-01-20T17:10:00.123456+00:00"}]"#))
        }
        let rows = try await makeAPI().fetchRecentTimings()
        #expect(rows == [LiveTiming(spotId: "burger-37", waitMinutes: 8, sampleCount: 3,
                                    lastAt: QueueAPI.parseTimestamp("2027-01-20T17:10:00.123456+00:00")!)])
        let r = Stub.requests[0]
        #expect(r.httpMethod == "POST")
        #expect(r.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(r.value(forHTTPHeaderField: "apikey") == "KEY")
        #expect(r.value(forHTTPHeaderField: "Authorization") == "Bearer KEY")
        #expect(body(r) == Data("{}".utf8))
    }

    @Test func test_snapshot_includes_live_timings_by_spot() async throws {
        Stub.set { req in
            if req.url!.path == "/rest/v1/rpc/recent_timings" {
                return (200, json(#"[{"spot_id":"d2","wait_minutes":5,"sample_count":1,"last_at":"2027-01-20T17:10:00+00:00"}]"#))
            }
            return smallHandler(req)
        }
        let s = try await makeAPI().fetchSnapshot()
        #expect(s.liveTimings["d2"]?.waitMinutes == 5)
    }

    @Test func test_live_timings_failure_does_not_fail_snapshot() async throws {
        Stub.set { req in
            req.url!.path == "/rest/v1/rpc/recent_timings" ? (500, Data()) : smallHandler(req)
        }
        let s = try await makeAPI().fetchSnapshot()
        #expect(s.spots.count == 2)
        #expect(s.liveTimings.isEmpty)
    }

    @Test func test_sends_apikey_and_bearer_headers() async throws {
        Stub.set(smallHandler)
        _ = try await makeAPI().fetchSnapshot()
        #expect(!Stub.requests.isEmpty)
        for r in Stub.requests {
            #expect(r.value(forHTTPHeaderField: "apikey") == "KEY")
            #expect(r.value(forHTTPHeaderField: "Authorization") == "Bearer KEY")
        }
    }

    @Test func test_paginates_estimates() async throws {
        let row = #"{"spot_id":"d2","weekday":6,"slot_start":660,"value":7,"day_type":"regular"}"#
        let page1 = json("[" + Array(repeating: row, count: 1000).joined(separator: ",") + "]")
        let page2 = json("[" + Array(repeating: row, count: 3).joined(separator: ",") + "]")
        Stub.set { req in
            guard req.url!.path == "/rest/v1/estimates" else { return smallHandler(req) }
            let q = req.url!.query ?? ""
            return q.contains("offset=1000") ? (200, page2) : (200, page1)
        }
        let s = try await makeAPI().fetchSnapshot()
        #expect(s.estimates.count == 1003)
        let est = Stub.requests.filter { $0.url!.path == "/rest/v1/estimates" }.compactMap { $0.url?.query }
        #expect(est.count == 2)
        #expect(est.contains { $0.contains("offset=0") && $0.contains("limit=1000") })
        #expect(est.contains { $0.contains("offset=1000") })
        #expect(est.allSatisfy { $0.contains("order=spot_id,weekday,slot_start,day_type") })
    }

    @Test func test_decodes_microsecond_and_plain_timestamps() async throws {
        Stub.set { req in
            if req.url!.path == "/rest/v1/gym_latest" {
                return (200, json(#"[{"spot_id":"a","percent":1,"fetched_at":"2027-01-20T17:10:00.123456+00:00"},{"spot_id":"b","percent":2,"fetched_at":"2027-01-20T17:10:00+00:00"}]"#))
            }
            return smallHandler(req)
        }
        let s = try await makeAPI().fetchSnapshot()
        let base = ISO8601DateFormatter().date(from: "2027-01-20T17:10:00Z")!
        #expect(abs(s.gym[0].fetchedAt.timeIntervalSince(base) - 0.123456) < 0.001)
        #expect(s.gym[1].fetchedAt == base)
    }

    @Test func test_bad_timestamp_throws() async {
        Stub.set { req in
            if req.url!.path == "/rest/v1/gym_latest" {
                return (200, json(#"[{"spot_id":"a","percent":1,"fetched_at":"yesterday"}]"#))
            }
            return smallHandler(req)
        }
        await #expect(throws: (any Error).self) { _ = try await makeAPI().fetchSnapshot() }
    }

    @Test func test_fetch_non_200_throws() async {
        Stub.set { req in
            req.url!.path == "/rest/v1/estimates" ? (503, Data()) : smallHandler(req)
        }
        await #expect(throws: QueueAPIError.http(status: 503, path: "/rest/v1/estimates")) {
            _ = try await makeAPI().fetchSnapshot()
        }
    }

    private func fb() -> FeedbackSubmission {
        FeedbackSubmission(spotId: "d2", installId: UUID(), shownValue: 5, weekday: 6, slotStart: 660, answer: .right)
    }

    @Test func test_submit_201_and_headers() async throws {
        Stub.set { _ in (201, Data()) }
        try await makeAPI().submit(fb())
        let r = Stub.requests[0]
        #expect(r.httpMethod == "POST")
        #expect(r.url!.path == "/rest/v1/feedback")
        #expect(r.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(r.value(forHTTPHeaderField: "Prefer") == "return=minimal")
        #expect(r.value(forHTTPHeaderField: "apikey") == "KEY")
    }

    @Test func test_submit_409_is_success() async throws {
        Stub.set { _ in (409, Data()) }
        try await makeAPI().submit(fb())
    }

    @Test func test_submit_500_throws() async {
        Stub.set { _ in (500, Data()) }
        await #expect(throws: QueueAPIError.http(status: 500, path: "/rest/v1/feedback")) {
            try await makeAPI().submit(fb())
        }
    }

    private func timing() -> TimingSubmission {
        TimingSubmission(spotId: "burger-37", installId: UUID(), startedAt: Date(timeIntervalSince1970: 1_800_000_000),
                         waitSeconds: 372, shownValue: 9, weekday: 3, slotStart: 720)
    }

    /// URLProtocol sees the body as a stream, not `httpBody`.
    private func body(_ r: URLRequest) -> Data {
        if let d = r.httpBody { return d }
        guard let s = r.httpBodyStream else { return Data() }
        s.open(); defer { s.close() }
        var out = Data()
        var buf = [UInt8](repeating: 0, count: 4096)
        while s.hasBytesAvailable {
            let n = s.read(&buf, maxLength: buf.count)
            if n <= 0 { break }
            out.append(buf, count: n)
        }
        return out
    }

    @Test func test_submit_timing_201_headers_and_body() async throws {
        Stub.set { _ in (201, Data()) }
        try await makeAPI().submit(timing())
        let r = Stub.requests[0]
        #expect(r.httpMethod == "POST")
        #expect(r.url!.path == "/rest/v1/timings")
        #expect(r.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(r.value(forHTTPHeaderField: "Prefer") == "return=minimal")
        #expect(r.value(forHTTPHeaderField: "apikey") == "KEY")
        #expect(r.value(forHTTPHeaderField: "Authorization") == "Bearer KEY")
        let json = try JSONSerialization.jsonObject(with: body(r)) as! [String: Any]
        #expect(Set(json.keys) == ["spot_id", "install_id", "started_at", "wait_seconds", "shown_value", "weekday", "slot_start"])
        #expect(json["started_at"] as? String == "2027-01-15T08:00:00.000Z")
        #expect(json["wait_seconds"] as? Int == 372)
    }

    @Test func test_submit_timing_non_201_throws() async {
        Stub.set { _ in (400, Data()) }
        await #expect(throws: QueueAPIError.http(status: 400, path: "/rest/v1/timings")) {
            try await makeAPI().submit(timing())
        }
    }
}
