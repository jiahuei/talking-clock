import Foundation
import XCTest

@testable import AlarmCore

@MainActor private final class FakeClockPlayback: ClockPlayback {
    var activitiesEnabled = true
    var starts = 0
    var ends = 0
    var displayed: [Date] = []
    var scheduled: [Date] = []
    var ducking: [Bool] = []
    var prepare: (Date) throws -> TimeInterval? = { _ in 4 }

    func startActivity(next: Date) -> Bool {
        starts += 1
        return activitiesEnabled
    }

    func updateActivity(next: Date) async { displayed.append(next) }
    func endActivity() { ends += 1 }
    func schedule(at date: Date) async throws -> TimeInterval? {
        let duration = try prepare(date)
        if duration != nil { scheduled.append(date) }
        return duration
    }
    func setDucking(_ enabled: Bool) throws { ducking.append(enabled) }
    func stopAudio() { scheduled.removeAll() }
}

@MainActor final class ClockAnnouncementsTests: XCTestCase {
    private let playback = FakeClockPlayback()
    private let start = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_900_000_000))

    /// Ensures the activity and queue continue beyond three prompts during lock and foreground transitions.
    func testRollingPlayback() async {
        let ready = expectation(description: "Fifth boundary queued")
        var now = start
        let clock = ClockAnnouncements(
            playback: playback, now: { now },
            waitUntil: { date in
                if date >= self.start.addingTimeInterval(300) {
                    ready.fulfill()
                    try await Task.sleep(for: .seconds(10))
                }
                now = date
            })
        XCTAssertEqual(clock.minutes, 0)
        clock.select(1)
        clock.setForeground(false)
        await fulfillment(of: [ready], timeout: 2)
        clock.setForeground(true)
        XCTAssertEqual(playback.starts, 1)
        XCTAssertEqual(playback.scheduled, (1...7).map { start.addingTimeInterval(Double($0 * 60)) })
        XCTAssertEqual(playback.displayed, Array(playback.scheduled.prefix(5)))
        XCTAssertEqual(clock.next, start.addingTimeInterval(300))
        XCTAssertEqual(playback.ducking, Array(repeating: [true, false], count: 4).flatMap { $0 })
        clock.select(0)
        clock.setForeground(true)
        XCTAssertTrue(playback.scheduled.isEmpty)
        XCTAssertNil(clock.next)
        XCTAssertFalse(clock.hasActivity)
        XCTAssertEqual(playback.ends, 1)
        XCTAssertEqual(playback.starts, 1)
    }

    /// Ensures the app and Live Activity show the next minute while the current clip plays.
    func testNextTimeDuringSpeech() async {
        let speaking = expectation(description: "First clip playing")
        var now = start
        let clock = ClockAnnouncements(
            playback: playback, now: { now },
            waitUntil: { date in
                if date > self.start.addingTimeInterval(60) {
                    speaking.fulfill()
                    try await Task.sleep(for: .seconds(10))
                }
                now = date
            })
        clock.select(1)
        await fulfillment(of: [speaking], timeout: 2)
        XCTAssertEqual(playback.ducking, [true])
        XCTAssertEqual(clock.next, start.addingTimeInterval(120))
        XCTAssertEqual(playback.displayed.last, clock.next)
        clock.select(0)
    }

    /// Ensures an interval change clears old clips and reuses the existing Live Activity.
    func testReplaceIntervalAndInterrupt() async {
        var ready = expectation(description: "Initial queue")
        let clock = ClockAnnouncements(
            playback: playback, now: { self.start },
            waitUntil: { _ in
                ready.fulfill()
                try await Task.sleep(for: .seconds(10))
            })
        clock.select(1)
        await fulfillment(of: [ready], timeout: 2)
        ready = expectation(description: "Replacement queue")
        clock.select(15)
        await fulfillment(of: [ready], timeout: 2)
        XCTAssertEqual(playback.scheduled, [900, 1800, 2700].map { start.addingTimeInterval($0) })
        XCTAssertEqual(clock.next, playback.scheduled.first)
        XCTAssertEqual(playback.starts, 1)
        clock.interrupted()
        XCTAssertEqual(clock.minutes, 0)
        XCTAssertTrue(playback.scheduled.isEmpty)
        XCTAssertNotNil(clock.errorMessage)
        XCTAssertEqual(playback.ends, 1)
    }

    /// Ensures missing Live Activities limit playback to the foreground and missed minutes are never replayed.
    func testForegroundOnly() async {
        playback.activitiesEnabled = false
        var now = start
        var ready = expectation(description: "Foreground queue")
        let clock = ClockAnnouncements(
            playback: playback, now: { now },
            waitUntil: { _ in
                ready.fulfill()
                try await Task.sleep(for: .seconds(10))
            })
        clock.select(1)
        await fulfillment(of: [ready], timeout: 2)
        XCTAssertFalse(clock.hasActivity)
        clock.setForeground(false)
        XCTAssertTrue(playback.scheduled.isEmpty)
        XCTAssertNil(clock.next)
        ready = expectation(description: "Resumed queue")
        now = start.addingTimeInterval(420)
        clock.setForeground(true)
        await fulfillment(of: [ready], timeout: 2)
        XCTAssertEqual(clock.next, start.addingTimeInterval(480))
        XCTAssertTrue(playback.displayed.isEmpty)
        clock.select(0)
    }

    /// Ensures a render failure arriving after Stop cannot re-enable speech or show a stale error.
    func testStopDuringPreparation() async {
        let stopped = expectation(description: "Stop during preparation")
        let clock = ClockAnnouncements(playback: playback, now: { self.start })
        playback.prepare = { _ in
            clock.select(0)
            stopped.fulfill()
            throw CocoaError(.fileReadCorruptFile)
        }
        clock.select(5)
        await fulfillment(of: [stopped], timeout: 2)
        playback.prepare = { _ in 4 }
        XCTAssertNil(clock.errorMessage)
        XCTAssertNil(clock.next)
        XCTAssertEqual(clock.minutes, 0)
        XCTAssertEqual(playback.ends, 1)
        XCTAssertTrue(playback.displayed.isEmpty)
    }

    /// Ensures a late render skips its boundary and a subsequent audio failure leaves no active session.
    func testLatePreparationAndFailure() async {
        var now = start
        let failed = expectation(description: "Audio failed")
        playback.prepare = { date in
            if date == self.start.addingTimeInterval(60) {
                now = date.addingTimeInterval(1)
                return nil
            }
            if date == self.start.addingTimeInterval(180) {
                failed.fulfill()
                throw CocoaError(.fileReadCorruptFile)
            }
            return 4
        }
        let clock = ClockAnnouncements(playback: playback, now: { now })
        clock.select(1)
        await fulfillment(of: [failed], timeout: 2)
        XCTAssertEqual(playback.displayed, [start.addingTimeInterval(120)])
        XCTAssertTrue(playback.scheduled.isEmpty)
        XCTAssertNil(clock.next)
        XCTAssertEqual(clock.minutes, 0)
        XCTAssertNotNil(clock.errorMessage)
        XCTAssertEqual(playback.ends, 1)
    }
}
