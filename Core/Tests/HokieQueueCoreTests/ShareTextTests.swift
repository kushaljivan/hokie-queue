import Testing
import Foundation
@testable import HokieQueueCore

private let link = URL(string: "https://apps.apple.com/app/hokie-queue")!

@Test func test_share_minutes_estimate() {
    #expect(ShareText.message(spotName: "Burger '37", reading: .minutes(8), source: .estimate, link: link)
            == "Burger '37 is ~8 min right now — Hokie Queue https://apps.apple.com/app/hokie-queue")
}

@Test func test_share_minutes_live() {
    #expect(ShareText.message(spotName: "Burger '37", reading: .minutes(8), source: .live(minutesAgo: 6), link: link)
            == "Burger '37 is ~8 min right now, timed by students 6 min ago — Hokie Queue https://apps.apple.com/app/hokie-queue")
    #expect(ShareText.message(spotName: "A", reading: .minutes(8), source: .live(minutesAgo: 0), link: link)
            .contains("timed by students just now"))
}

@Test func test_share_other_readings() {
    #expect(ShareText.message(spotName: "A", reading: .minutes(0), source: .estimate, link: link).hasPrefix("A has no line right now — "))
    #expect(ShareText.message(spotName: "D2", reading: .busyness(.notBusy), source: .estimate, link: link).hasPrefix("D2 is not busy right now — "))
    #expect(ShareText.message(spotName: "D2", reading: .busyness(.moderate), source: .estimate, link: link).hasPrefix("D2 is moderately busy right now — "))
    #expect(ShareText.message(spotName: "D2", reading: .busyness(.busy), source: .estimate, link: link).hasPrefix("D2 is busy right now — "))
    let now = Date()
    #expect(ShareText.message(spotName: "McComas", reading: .occupancy(percent: 22, updatedAt: now, isStale: false), source: .estimate, link: link)
            .hasPrefix("McComas is 22% full right now — "))
    #expect(ShareText.message(spotName: "A", reading: .closed, source: .estimate, link: link).hasPrefix("A is closed right now — "))
    #expect(ShareText.message(spotName: "A", reading: .noEstimate, source: .estimate, link: link)
            == "Check the wait at A on Hokie Queue https://apps.apple.com/app/hokie-queue")
}
