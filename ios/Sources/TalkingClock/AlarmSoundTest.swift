#if DEBUG
    import AVFoundation
    import ActivityKit
    import AlarmCore
    import AlarmKit
    import AppIntents
    import SwiftUI

    /// A device test of how AlarmKit plays a long custom sound, which Apple does not document.
    /// Each clip says how far into it the listener is, so a missed end or a restart is audible.
    struct AlarmSoundProbe: Identifiable {
        struct Mark {
            let seconds: Double
            let text: String
        }

        let id: UUID
        let title: String
        let detail: String
        /// nil plays the system alarm sound as a control.
        let length: Double?
        let marks: [Mark]

        static let all = [
            AlarmSoundProbe(
                id: UUID(uuidString: "5E57A1A0-0000-4000-8000-00000000000A")!, title: "Test A: 25-second clip",
                detail: "Marks at 0 and 20 s. Does a clip under 30 s repeat?", length: 25,
                marks: [
                    .init(seconds: 0, text: "Test A. Start."), .init(seconds: 20, text: "Test A. Twenty seconds. End."),
                ]
            ),
            AlarmSoundProbe(
                id: UUID(uuidString: "5E57A1A0-0000-4000-8000-00000000000B")!, title: "Test B: 65-second clip",
                detail: "Marks every 30 s. Does a clip over 30 s play to the end?", length: 65,
                marks: [
                    .init(seconds: 0, text: "Test B. Start."), .init(seconds: 30, text: "Test B. Thirty seconds."),
                    .init(seconds: 60, text: "Test B. One minute. End."),
                ]),
            AlarmSoundProbe(
                id: UUID(uuidString: "5E57A1A0-0000-4000-8000-00000000000C")!, title: "Test C: 125-second clip",
                detail: "Marks every minute. Covers the 1 and 2-minute intervals.", length: 125,
                marks: [
                    .init(seconds: 0, text: "Test C. Start."), .init(seconds: 60, text: "Test C. One minute."),
                    .init(seconds: 120, text: "Test C. Two minutes. End."),
                ]),
            AlarmSoundProbe(
                id: UUID(uuidString: "5E57A1A0-0000-4000-8000-00000000000D")!, title: "Test D: system sound",
                detail: "The default alarm sound, for comparison.", length: nil, marks: []),
        ]
    }

    private enum ProbeFailure: LocalizedError {
        case audio
        var errorDescription: String? { "The test clip could not be assembled." }
    }

    /// Test E: one alarm built from three system alarms a minute apart. Stop on any link should end them all.
    enum AlarmChainProbe {
        struct Link {
            let id: UUID
            let text: String
        }

        static let links = [
            Link(id: UUID(uuidString: "5E57A1A0-0000-4000-8000-0000000000E1")!, text: "Test E. Link one of three."),
            Link(id: UUID(uuidString: "5E57A1A0-0000-4000-8000-0000000000E2")!, text: "Test E. Link two of three."),
            Link(id: UUID(uuidString: "5E57A1A0-0000-4000-8000-0000000000E3")!, text: "Test E. Link three of three."),
        ]
        /// When the Stop intent last ran, so the tester can see whether app code ran at all.
        static let stopRanKey = "AlarmChainProbe.stopRan"
    }

    /// Runs in the app's process when Stop is tapped on any chain link.
    struct StopAlarmChainIntent: LiveActivityIntent {
        static var title: LocalizedStringResource = "Stop alarm chain test"
        func perform() async throws -> some IntentResult {
            for link in AlarmChainProbe.links {
                // cancel(id:) is reported not to silence an alerting alarm, so stop it too.
                try? AlarmManager.shared.stop(id: link.id)
                try? AlarmManager.shared.cancel(id: link.id)
            }
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: AlarmChainProbe.stopRanKey)
            return .result()
        }
    }

    struct AlarmSoundTestView: View {
        let audio: AlarmAudio
        @State private var status: String?
        @State private var busy = false
        @AppStorage(AlarmChainProbe.stopRanKey) private var stopRan: Double = 0

        var body: some View {
            Form {
                Section {
                    Text(
                        "Each test schedules a real alarm one minute ahead. Set the alarm volume, lock the iPhone and start a stopwatch when it rings. Don't press Stop until the sound ends or 5 minutes pass."
                    )
                    Text(
                        "Each clip plays the chime, then says how far into the clip it is. Hearing \"Start\" again means the clip repeated."
                    )
                }
                Section("Ring in one minute") {
                    ForEach(AlarmSoundProbe.all) { probe in
                        Button {
                            Task { await schedule(probe) }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(probe.title)
                                Text(probe.detail).font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                }.disabled(busy)
                Section {
                    Button {
                        Task { await scheduleChain() }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Test E: three alarms a minute apart")
                            Text("Stop on any link should silence the rest.").font(.footnote).foregroundStyle(
                                .secondary)
                        }
                    }.disabled(busy)
                    Text(
                        stopRan > 0
                            ? "Stop code last ran at \(Date(timeIntervalSince1970: stopRan).formatted(date: .omitted, time: .standard))."
                            : "Stop code hasn't run yet."
                    )
                } header: {
                    Text("Chain test")
                } footer: {
                    Text(
                        "Run it twice. First, leave link one on screen until link two rings, then tap Stop once. Second, force-quit Talking Clock after scheduling, then tap Stop on link one. Each time, wait for link three."
                    )
                }
                Section {
                    if busy { ProgressView("Preparing the clip…") }
                    if let status { Text(status) }
                    Button("Cancel test alarms", role: .destructive) { cancelAll() }
                }
                Section("Record in the PR") {
                    Text("iPhone model, iOS version and build")
                    Text("The last mark heard, and whether \"Start\" played again")
                    Text("How long the sound lasted, and whether the alarm stayed on screen after it stopped")
                    Text("Whether you heard the spoken clip or the default sound")
                    Text(
                        "Test E: what happened when link two rang over link one, whether one Stop silenced the later links, and the time Stop code last ran"
                    )
                }
            }.navigationTitle("Alarm sound test")
        }

        private func schedule(_ probe: AlarmSoundProbe) async {
            busy = true
            defer { busy = false }
            do {
                try await authorize()
                let sound: AlertConfiguration.AlertSound
                if probe.length == nil { sound = .default } else { sound = .named(try await clip(for: probe)) }
                let date = Date().addingTimeInterval(60)
                try await scheduleAlarm(id: probe.id, title: probe.title, at: date, sound: sound, stopIntent: nil)
                status =
                    "\(probe.title) rings at \(date.formatted(date: .omitted, time: .standard)). Lock your iPhone now."
            } catch {
                status = error.localizedDescription
            }
        }

        private func scheduleChain() async {
            busy = true
            defer { busy = false }
            do {
                try await authorize()
                let start = Date().addingTimeInterval(60)
                for (index, link) in AlarmChainProbe.links.enumerated() {
                    let sound = AlertConfiguration.AlertSound.named(try await audio.sound(text: link.text))
                    try await scheduleAlarm(
                        id: link.id, title: "Test E: link \(index + 1) of 3",
                        at: start.addingTimeInterval(Double(index) * 60), sound: sound,
                        stopIntent: StopAlarmChainIntent())
                }
                status =
                    "Test E rings at \(start.formatted(date: .omitted, time: .standard)), then twice more a minute apart. Lock your iPhone now."
            } catch {
                for link in AlarmChainProbe.links { try? AlarmManager.shared.cancel(id: link.id) }
                status = error.localizedDescription
            }
        }

        private func authorize() async throws {
            let state = try await AlarmManager.shared.requestAuthorization()
            guard state == .authorized else { throw AlarmFailure.permissionDenied }
        }

        private func scheduleAlarm(
            id: UUID, title: String, at date: Date, sound: AlertConfiguration.AlertSound,
            stopIntent: (any LiveActivityIntent)?
        ) async throws {
            let alert = AlarmPresentation.Alert(
                title: LocalizedStringResource(stringLiteral: title),
                stopButton: AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.fill"),
                secondaryButton: AlarmButton(text: "Open", textColor: .white, systemImageName: "arrow.up.right"),
                secondaryButtonBehavior: .custom
            )
            let attributes = AlarmAttributes(
                presentation: AlarmPresentation(alert: alert), metadata: ClockAlarmMetadata(), tintColor: Color.orange)
            let configuration = AlarmManager.AlarmConfiguration<ClockAlarmMetadata>.alarm(
                schedule: .fixed(date), attributes: attributes, stopIntent: stopIntent,
                secondaryIntent: OpenClockIntent(), sound: sound)
            try? AlarmManager.shared.cancel(id: id)
            _ = try await AlarmManager.shared.schedule(id: id, configuration: configuration)
        }

        private func cancelAll() {
            let ids = AlarmSoundProbe.all.map(\.id) + AlarmChainProbe.links.map(\.id)
            for id in ids { try? AlarmManager.shared.cancel(id: id) }
            status = "Test alarms cancelled."
        }

        /// Places each mark's chime-and-speech recording at its offset, with silence between, in Library/Sounds.
        private func clip(for probe: AlarmSoundProbe) async throws -> String {
            guard let length = probe.length else { throw ProbeFailure.audio }
            let sounds = try FileManager.default.url(
                for: .libraryDirectory, in: .userDomainMask, appropriateFor: nil, create: true
            ).appendingPathComponent("Sounds")
            let name = "talking-clock-test-\(probe.id.uuidString).caf"
            let output = sounds.appendingPathComponent(name)
            try? FileManager.default.removeItem(at: output)
            var file: AVAudioFile?
            var written: AVAudioFramePosition = 0
            do {
                for mark in probe.marks {
                    let recording = try await audio.sound(text: mark.text)
                    let source = try AVAudioFile(forReading: sounds.appendingPathComponent(recording))
                    let format = source.processingFormat
                    if file == nil {
                        file = try AVAudioFile(
                            forWriting: output, settings: source.fileFormat.settings,
                            commonFormat: format.commonFormat, interleaved: format.isInterleaved)
                    }
                    guard let file, file.processingFormat == format,
                        let buffer = AVAudioPCMBuffer(
                            pcmFormat: format, frameCapacity: AVAudioFrameCount(source.length))
                    else { throw ProbeFailure.audio }
                    try pad(file, to: AVAudioFramePosition(mark.seconds * format.sampleRate), written: &written)
                    try source.read(into: buffer)
                    try file.write(from: buffer)
                    written += AVAudioFramePosition(buffer.frameLength)
                }
                guard let file else { throw ProbeFailure.audio }
                try pad(file, to: AVAudioFramePosition(length * file.processingFormat.sampleRate), written: &written)
            } catch {
                file = nil
                try? FileManager.default.removeItem(at: output)
                throw error
            }
            file = nil  // Close the CAF before AlarmKit receives its filename.
            try FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: output.path)
            return name
        }

        private func pad(_ file: AVAudioFile, to frame: AVAudioFramePosition, written: inout AVAudioFramePosition)
            throws
        {
            let format = file.processingFormat
            while written < frame {
                let count = AVAudioFrameCount(min(frame - written, AVAudioFramePosition(format.sampleRate)))
                guard let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count) else {
                    throw ProbeFailure.audio
                }
                silence.frameLength = count
                for channel in UnsafeMutableAudioBufferListPointer(silence.mutableAudioBufferList) {
                    if let data = channel.mData { memset(data, 0, Int(channel.mDataByteSize)) }
                }
                try file.write(from: silence)
                written += AVAudioFramePosition(count)
            }
        }
    }
#endif
