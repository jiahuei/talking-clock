#if DEBUG
    import AVFoundation
    import ActivityKit
    import AlarmCore
    import AlarmKit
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

    struct AlarmSoundTestView: View {
        let audio: AlarmAudio
        @State private var status: String?
        @State private var busy = false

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
                    if busy { ProgressView("Preparing the clip…") }
                    if let status { Text(status) }
                    Button("Cancel test alarms", role: .destructive) { cancelAll() }
                }
                Section("Record in the PR") {
                    Text("iPhone model, iOS version and build")
                    Text("The last mark heard, and whether \"Start\" played again")
                    Text("How long the sound lasted, and whether the alarm stayed on screen after it stopped")
                    Text("Whether you heard the spoken clip or the default sound")
                }
            }.navigationTitle("Alarm sound test")
        }

        private func schedule(_ probe: AlarmSoundProbe) async {
            busy = true
            defer { busy = false }
            do {
                let state = try await AlarmManager.shared.requestAuthorization()
                guard state == .authorized else { throw AlarmFailure.permissionDenied }
                let sound: AlertConfiguration.AlertSound
                if probe.length == nil { sound = .default } else { sound = .named(try await clip(for: probe)) }
                let date = Date().addingTimeInterval(60)
                let alert = AlarmPresentation.Alert(
                    title: LocalizedStringResource(stringLiteral: probe.title),
                    stopButton: AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.fill"),
                    secondaryButton: AlarmButton(text: "Open", textColor: .white, systemImageName: "arrow.up.right"),
                    secondaryButtonBehavior: .custom
                )
                let attributes = AlarmAttributes(
                    presentation: AlarmPresentation(alert: alert), metadata: ClockAlarmMetadata(),
                    tintColor: Color.orange)
                let configuration = AlarmManager.AlarmConfiguration<ClockAlarmMetadata>.alarm(
                    schedule: .fixed(date), attributes: attributes, secondaryIntent: OpenClockIntent(), sound: sound)
                try? AlarmManager.shared.cancel(id: probe.id)
                _ = try await AlarmManager.shared.schedule(id: probe.id, configuration: configuration)
                status =
                    "\(probe.title) rings at \(date.formatted(date: .omitted, time: .standard)). Lock your iPhone now."
            } catch {
                status = error.localizedDescription
            }
        }

        private func cancelAll() {
            for probe in AlarmSoundProbe.all { try? AlarmManager.shared.cancel(id: probe.id) }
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
