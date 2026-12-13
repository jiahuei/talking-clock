#if DEBUG
    import AVFoundation
    import ActivityKit
    import AlarmCore
    import Observation
    import SwiftUI

    /// Deliberately isolated from production sessions: the issue requires hardware evidence before adoption.
    @MainActor @Observable final class BackgroundSpeechSpike {
        static let shared = BackgroundSpeechSpike()
        private(set) var nextAnnouncement: Date?
        private(set) var message: String?
        var active: Bool { worker != nil }
        private let engine = AVAudioEngine()
        private let speech = AVAudioPlayerNode()
        private var activity: Activity<AnnouncementActivity>?
        private var worker: Task<Void, Never>?
        private var stopObserver: NSObjectProtocol?

        private init() {
            stopObserver = NotificationCenter.default.addObserver(
                forName: Notification.Name("StopAnnouncementSpike"), object: nil, queue: .main
            ) { _ in Task { @MainActor in BackgroundSpeechSpike.shared.stop() } }
        }

        func start(audio: AlarmAudio, minutes: Int, count: Int) {
            guard !active else { return }
            message = "Preparing announcements…"
            worker = Task {
                defer { finish() }
                do {
                    let library = try FileManager.default.url(
                        for: .libraryDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                    var events: [(Date, AVAudioFile)] = []
                    var previous = Date()
                    for _ in 0..<count {
                        try Task.checkCancellation()
                        guard let boundary = IntervalScheduler.nextClock(after: previous, minutes: minutes) else {
                            message = "Select a Clock interval before starting the test."
                            return
                        }
                        let phrase = SpokenTime.clock(
                            hour: Calendar.current.component(.hour, from: boundary),
                            minute: Calendar.current.component(.minute, from: boundary))
                        let name = try await audio.sound(text: phrase)
                        let file = try AVAudioFile(
                            forReading: library.appendingPathComponent("Sounds").appendingPathComponent(name))
                        events.append((boundary, file))
                        previous = boundary
                    }
                    try Task.checkCancellation()
                    events.removeAll { $0.0 <= Date().addingTimeInterval(2) }
                    guard let first = events.first else {
                        message = "The test times passed during preparation. Start the test again."
                        return
                    }
                    let format = first.1.processingFormat
                    engine.attach(speech)
                    engine.connect(speech, to: engine.mainMixerNode, format: format)
                    let session = AVAudioSession.sharedInstance()
                    try session.setCategory(.playback, mode: .voicePrompt, options: [.mixWithOthers])
                    try session.setActive(true)
                    // Queue only the spoken clips. The device test measures whether iOS honors
                    // the scheduled gaps after the app leaves the foreground.
                    for (date, file) in events {
                        guard file.processingFormat == format else { throw CocoaError(.fileReadCorruptFile) }
                        let offset = AVAudioFramePosition(date.timeIntervalSince(first.0) * format.sampleRate)
                        speech.scheduleFile(
                            file, at: AVAudioTime(sampleTime: offset, atRate: format.sampleRate), completionHandler: nil
                        )
                    }
                    activity = try Activity.request(
                        attributes: AnnouncementActivity(title: "Clock speech test"),
                        content: ActivityContent(
                            state: AnnouncementActivity.ContentState(nextAnnouncement: first.0), staleDate: nil),
                        pushType: nil)
                    try engine.start()
                    let delay = first.0.timeIntervalSinceNow
                    guard delay > 0 else {
                        message = "The first announcement time passed. Start the test again."
                        return
                    }
                    let hostStart = mach_absolute_time() + AVAudioTime.hostTime(forSeconds: delay)
                    speech.play(at: AVAudioTime(hostTime: hostStart))
                    nextAnnouncement = first.0
                    message = "Ready. Lock the iPhone and listen for the spoken times."
                    for (index, event) in events.enumerated() {
                        try await Task.sleep(for: .seconds(max(0, event.0.timeIntervalSinceNow)))
                        try Task.checkCancellation()
                        try session.setCategory(
                            .playback, mode: .voicePrompt,
                            options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
                        try await Task.sleep(
                            for: .seconds(Double(event.1.length) / event.1.processingFormat.sampleRate))
                        try session.setCategory(.playback, mode: .voicePrompt, options: [.mixWithOthers])
                        if index + 1 < events.count {
                            nextAnnouncement = events[index + 1].0
                            await activity?.update(
                                ActivityContent(
                                    state: AnnouncementActivity.ContentState(nextAnnouncement: events[index + 1].0),
                                    staleDate: nil))
                        }
                    }
                    message = "Test ended. Check the times you heard against the scheduled times."
                } catch is CancellationError {
                    message = "Test stopped."
                } catch {
                    message = error.localizedDescription
                }
            }
        }

        func stop() {
            worker?.cancel()
        }

        private func finish() {
            worker = nil
            nextAnnouncement = nil
            if engine.attachedNodes.contains(speech) {
                speech.stop()
                engine.stop()
                engine.detach(speech)
            }
            if let activity {
                self.activity = nil
                Task { await activity.end(nil, dismissalPolicy: .immediate) }
            }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    struct BackgroundSpeechSpikeView: View {
        let session: AnnouncementSession
        // Starting the test switches the foreground picker to Off. Retain the selected interval for retries.
        @State var minutes: Int
        let count: Int
        @State private var spike = BackgroundSpeechSpike.shared
        @Environment(\.dismiss) private var dismiss
        @Environment(\.isPresented) private var isPresented

        var body: some View {
            NavigationStack {
                Form {
                    Section("Debug only") {
                        LabeledContent("Interval", value: "\(minutes) min")
                        LabeledContent("Announcements", value: "Up to \(count)")
                        Text("Start the test with Live Activities enabled. The regular Clock will switch to Off.")
                        Text("You can stop at any time here or from the Live Activity.")
                    }
                    Section {
                        if let message = spike.message { Text(message) }
                        if let next = spike.nextAnnouncement {
                            LabeledContent("Next at", value: next.formatted(date: .omitted, time: .shortened))
                        }
                        if spike.active {
                            Button("Stop test", role: .destructive) { spike.stop() }
                        } else {
                            Button("Start test") { session.startBackgroundTest(minutes: minutes, count: count) }
                        }
                    }
                }
                .navigationTitle("Background speech").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if isPresented {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { dismiss() }.disabled(spike.active)
                        }
                    }
                }
            }.interactiveDismissDisabled(spike.active)
        }
    }
#endif
