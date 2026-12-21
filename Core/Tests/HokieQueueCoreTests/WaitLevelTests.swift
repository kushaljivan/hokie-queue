import Testing
import Foundation
@testable import HokieQueueCore

@Test func test_dining_thresholds() {
    #expect(WaitLevel.of(.minutes(7), category: .dining) == .short)
    #expect(WaitLevel.of(.minutes(8), category: .dining) == .medium)
    #expect(WaitLevel.of(.minutes(14), category: .dining) == .medium)
    #expect(WaitLevel.of(.minutes(15), category: .dining) == .long)
}

@Test func test_nightlife_thresholds() {
    #expect(WaitLevel.of(.minutes(5), category: .nightlife) == .short)
    #expect(WaitLevel.of(.minutes(6), category: .nightlife) == .medium)
    #expect(WaitLevel.of(.minutes(19), category: .nightlife) == .medium)
    #expect(WaitLevel.of(.minutes(20), category: .nightlife) == .long)
}

@Test func test_gym_thresholds() {
    let d = Date()
    #expect(WaitLevel.of(.occupancy(percent: 39, updatedAt: d, isStale: false), category: .gym) == .short)
    #expect(WaitLevel.of(.occupancy(percent: 40, updatedAt: d, isStale: true), category: .gym) == .medium)
    #expect(WaitLevel.of(.occupancy(percent: 75, updatedAt: d, isStale: false), category: .gym) == .long)
}

@Test func test_busyness_and_nil_levels() {
    #expect(WaitLevel.of(.busyness(.notBusy), category: .dining) == .short)
    #expect(WaitLevel.of(.busyness(.moderate), category: .dining) == .medium)
    #expect(WaitLevel.of(.busyness(.busy), category: .dining) == .long)
    #expect(WaitLevel.of(.closed, category: .dining) == nil)
    #expect(WaitLevel.of(.noEstimate, category: .dining) == nil)
    #expect(WaitLevel.of(.liveUnavailable, category: .gym) == nil)
}

@Test func test_text() {
    #expect(WaitReading.minutes(0).primaryText == "No line")
    #expect(WaitReading.minutes(0).unitText == nil)
    #expect(WaitReading.minutes(14).primaryText == "~14")
    #expect(WaitReading.minutes(14).unitText == "min")
    #expect(WaitReading.busyness(.busy).primaryText == "Busy")
    #expect(WaitReading.busyness(.notBusy).primaryText == "Not busy")
    #expect(WaitReading.busyness(.moderate).unitText == nil)
    let o = WaitReading.occupancy(percent: 72, updatedAt: Date(), isStale: true)
    #expect(o.primaryText == "72"); #expect(o.unitText == "%")
    #expect(WaitReading.closed.primaryText == "Closed")
    #expect(WaitReading.noEstimate.primaryText == "No estimate yet")
    #expect(WaitReading.liveUnavailable.primaryText == "Live data unavailable")
}
