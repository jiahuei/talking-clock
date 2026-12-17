import AVFoundation
import ActivityKit
import AlarmCore
import Combine
import Foundation

@MainActor final class SystemClockPlayback: ClockPlayback {
    private let audio: AlarmAudio
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var subscriptions = Set<AnyCancellable>()
    private var origin: Date?
    private var activity: Activity<AnnouncementActivity>?
    private var activityMonitor: Task<Void, Never>?

    init(audio: AlarmAudio) {
        self.audio = audio
        // An app relaunch never resumes a speaking session from a previous process.
        for previous in Activity<AnnouncementActivity>.activities {
            Task { await previous.end(nil, dismissalPolicy: .immediate) }
        }
    }

    func observeSession(_ clock: ClockAnnouncements) {
        let center = NotificationCenter.default
        center.publisher(for: AnnouncementActivity.stop)
            .sink { [weak clock] _ in clock?.select(0) }
            .store(in: &subscriptions)
        center.publisher(for: AVAudioSession.interruptionNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak clock] notification in
                if let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                    type == AVAudioSession.InterruptionType.began.rawValue
                {
                    clock?.interrupted()
                }
            }.store(in: &subscriptions)
        // A hardware format change can stop the engine and discard its scheduled audio.
        center.publisher(for: .AVAudioEngineConfigurationChange, object: engine)
            .receive(on: DispatchQueue.main)
            .sink { [weak clock, weak self] _ in
                if self?.engine.isRunning == false { clock?.interrupted() }
            }.store(in: &subscriptions)
    }

    func startActivity(next: Date) -> Bool {
        guard ActivityAuthorizationInfo().areActivitiesEnabled,
            let activity = try? Activity.request(
                attributes: AnnouncementActivity(title: "Talking Clock"),
                content: content(next: next), pushType: nil)
        else { return false }
        self.activity = activity
        activityMonitor = Task {
            for await state in activity.activityStateUpdates {
                guard !Task.isCancelled else { return }
                if state == .dismissed || state == .ended {
                    NotificationCenter.default.post(name: AnnouncementActivity.stop, object: nil)
                    return
                }
            }
        }
        return true
    }

    func updateActivity(next: Date) async {
        await activity?.update(content(next: next))
    }

    private func content(next: Date) -> ActivityContent<AnnouncementActivity.ContentState> {
        ActivityContent(state: .init(nextAnnouncement: next), staleDate: next.addingTimeInterval(30))
    }

    func endActivity() {
        activityMonitor?.cancel()
        activityMonitor = nil
        if let activity {
            self.activity = nil
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }

    func schedule(at date: Date) async throws -> TimeInterval? {
        let calendar = Calendar.current
        let phrase = SpokenTime.clock(
            hour: calendar.component(.hour, from: date), minute: calendar.component(.minute, from: date))
        let name = try await audio.sound(text: phrase)
        try Task.checkCancellation()
        let library = try FileManager.default.url(
            for: .libraryDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
        let file = try AVAudioFile(forReading: library.appendingPathComponent("Sounds").appendingPathComponent(name))
        return try enqueue(file, at: date)
    }

    // The async scheduleFile overload waits for completion. Enqueue synchronously
    // so the player can start and accept more clips before the first one finishes.
    private func enqueue(_ file: AVAudioFile, at date: Date) throws -> TimeInterval? {
        let format = file.processingFormat
        if origin == nil {
            try audio.startClock()
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            try engine.start()
        }
        guard date > Date() else {
            if origin == nil { stopAudio() }
            return nil
        }

        // Only spoken clips are queued. Their sample offsets share one wall-clock
        // origin so rendering time and delayed callbacks don't accumulate drift.
        if let origin {
            guard player.outputFormat(forBus: 0) == format else { throw CocoaError(.fileReadCorruptFile) }
            let frame = AVAudioFramePosition(date.timeIntervalSince(origin) * format.sampleRate)
            player.scheduleFile(
                file, at: AVAudioTime(sampleTime: frame, atRate: format.sampleRate), completionHandler: nil)
        } else {
            origin = date
            player.scheduleFile(file, at: nil, completionHandler: nil)
            let delay = max(0, date.timeIntervalSinceNow)
            player.play(at: AVAudioTime(hostTime: mach_absolute_time() + AVAudioTime.hostTime(forSeconds: delay)))
        }
        return Double(file.length) / format.sampleRate
    }

    func setDucking(_ enabled: Bool) throws {
        try audio.setClockDucking(enabled)
    }

    func stopAudio() {
        if engine.attachedNodes.contains(player) {
            player.stop()
            engine.stop()
            engine.detach(player)
        }
        origin = nil
        audio.stopClock()
    }
}
