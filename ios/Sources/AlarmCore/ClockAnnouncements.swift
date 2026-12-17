import Foundation
import Observation

@MainActor public protocol ClockPlayback {
    func startActivity(next: Date) -> Bool
    func updateActivity(next: Date) async
    func endActivity()
    /// Returns the clip duration, or nil if the boundary passed while preparing it.
    func schedule(at date: Date) async throws -> TimeInterval?
    func setDucking(_ enabled: Bool) throws
    func stopAudio()
}

@MainActor @Observable public final class ClockAnnouncements {
    public private(set) var minutes = 0
    public private(set) var next: Date?
    public private(set) var hasActivity = false
    public var errorMessage: String?

    private let playback: any ClockPlayback
    private let now: () -> Date
    private let waitUntil: @MainActor (Date) async throws -> Void
    private var worker: Task<Void, Never>?

    public init(
        playback: any ClockPlayback, now: @escaping () -> Date = Date.init,
        waitUntil: @escaping @MainActor (Date) async throws -> Void = { date in
            try await Task.sleep(for: .seconds(max(0, date.timeIntervalSinceNow)))
        }
    ) {
        self.playback = playback
        self.now = now
        self.waitUntil = waitUntil
    }

    public func select(_ interval: Int) {
        cancelQueue()
        guard let first = IntervalScheduler.nextClock(after: now(), minutes: interval) else {
            minutes = 0
            if hasActivity { playback.endActivity() }
            hasActivity = false
            return
        }
        minutes = interval
        errorMessage = nil
        // Request the activity synchronously, while the user is still in the app.
        if !hasActivity { hasActivity = playback.startActivity(next: first) }
        worker = Task {
            do {
                try await run()
            } catch {
                // A cancelled renderer can finish after Off or a new interval selection.
                guard !Task.isCancelled else { return }
                select(0)
                errorMessage = error.localizedDescription
            }
        }
    }

    public func setForeground(_ active: Bool) {
        guard minutes > 0, !hasActivity else { return }
        if active {
            if worker == nil { select(minutes) }
        } else {
            cancelQueue()
        }
    }

    public func interrupted() {
        guard minutes > 0 else { return }
        select(0)
        errorMessage = "Clock audio was interrupted. Choose an interval to start announcements again."
    }

    private func cancelQueue() {
        worker?.cancel()
        worker = nil
        next = nil
        playback.stopAudio()
    }

    private func run() async throws {
        var queue: [(date: Date, duration: TimeInterval)] = []
        while !Task.isCancelled {
            // The audio engine owns playback timing. Keep future speech queued across gaps
            // even if the app can't run Swift code at the next boundary.
            while queue.count < 3 {
                try Task.checkCancellation()
                let after = max(queue.last?.date ?? .distantPast, now())
                guard let boundary = IntervalScheduler.nextClock(after: after, minutes: minutes) else { return }
                if let duration = try await playback.schedule(at: boundary) {
                    try Task.checkCancellation()
                    queue.append((boundary, duration))
                    if next == nil { await showNext(boundary) }
                }
            }
            let clip = queue.removeFirst()
            try await waitUntil(clip.date)
            try Task.checkCancellation()
            let end = clip.date.addingTimeInterval(clip.duration)
            let playing = now() < end
            if playing { try playback.setDucking(true) }
            queue.removeAll { $0.date <= now() }
            await showNext(queue.first?.date)
            if playing {
                try Task.checkCancellation()
                try await waitUntil(end)
                try Task.checkCancellation()
                try playback.setDucking(false)
            }
        }
    }

    private func showNext(_ date: Date?) async {
        next = date
        if hasActivity, let date { await playback.updateActivity(next: date) }
    }
}
