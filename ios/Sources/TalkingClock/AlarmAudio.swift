import AVFoundation
import AlarmCore
import CryptoKit
import Foundation
import Observation

private enum AudioFailure: LocalizedError {
    case unavailable, tooLong, timedOut
    var errorDescription: String? {
        switch self {
        case .unavailable: return "The speech sound could not be created. Try again with an installed English voice."
        case .tooLong: return "The spoken sound exceeded the alarm sound duration limit."
        case .timedOut: return "Creating the voice sound timed out. Please try again."
        }
    }
}

/// AVSpeechSynthesizer delivers buffers on its own queue. Serialize file access and completion.
private final class SpeechFileWriter: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private let url: URL
    private var file: AVAudioFile?
    private var duration: Double = 0
    private var finished = false
    private let completion: (Result<URL, Error>) -> Void

    init(url: URL, completion: @escaping (Result<URL, Error>) -> Void) {
        self.url = url
        self.completion = completion
    }

    func consume(_ buffer: AVAudioBuffer) {
        lock.lock()
        guard !finished else {
            lock.unlock()
            return
        }
        do {
            guard let pcm = buffer as? AVAudioPCMBuffer else { throw AudioFailure.unavailable }
            if pcm.frameLength == 0 {
                guard file != nil else { throw AudioFailure.unavailable }
                finishLocked(.success(url))
                return
            }
            if file == nil {
                var settings = pcm.format.settings
                settings[AVFormatIDKey] = kAudioFormatLinearPCM
                settings[AVLinearPCMBitDepthKey] = 16
                settings[AVLinearPCMIsFloatKey] = false
                settings[AVLinearPCMIsBigEndianKey] = false
                settings[AVLinearPCMIsNonInterleaved] = false
                file = try AVAudioFile(
                    forWriting: url, settings: settings,
                    commonFormat: pcm.format.commonFormat, interleaved: pcm.format.isInterleaved)
                try writeChime(format: pcm.format)
            }
            duration += Double(pcm.frameLength) / pcm.format.sampleRate
            guard duration < 28 else { throw AudioFailure.tooLong }
            try file?.write(from: pcm)
            lock.unlock()
        } catch { finishLocked(.failure(error)) }
    }

    // Some voices end with a one-frame buffer. Keep that sample and use the completion callback
    // instead of treating every short buffer as the end of the recording.
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        lock.lock()
        finishLocked(file == nil ? .failure(AudioFailure.unavailable) : .success(url))
    }

    func timeout() {
        lock.lock()
        finishLocked(.failure(AudioFailure.timedOut))
    }

    private func finishLocked(_ result: Result<URL, Error>) {
        // A terminal buffer, the delegate and the timeout can all try to resume the same continuation.
        guard !finished else {
            lock.unlock()
            return
        }
        finished = true
        file = nil  // Close the CAF before AlarmKit receives its filename.
        if case .failure = result { try? FileManager.default.removeItem(at: url) }
        lock.unlock()
        completion(result)
    }

    private func writeChime(format: AVAudioFormat) throws {
        guard format.commonFormat == .pcmFormatFloat32, !format.isInterleaved,
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(format.sampleRate))
        else {
            throw AudioFailure.unavailable
        }
        buffer.frameLength = buffer.frameCapacity
        guard let channels = buffer.floatChannelData else { throw AudioFailure.unavailable }
        for frame in 0..<Int(buffer.frameLength) {
            let t = Double(frame) / format.sampleRate
            let local = t.truncatingRemainder(dividingBy: 0.4)
            let envelope = local < 0.24 && t < 0.8 ? sin(.pi * local / 0.24) : 0
            let value = Float(0.24 * envelope * sin(2 * .pi * (t < 0.4 ? 880 : 660) * t))
            for channel in 0..<Int(format.channelCount) { channels[channel][frame] = value }
        }
        try file?.write(from: buffer)
        duration += 1
    }
}

@MainActor @Observable final class AlarmAudio: NSObject, AVAudioPlayerDelegate {
    private var renderer: AVSpeechSynthesizer?
    private var player: AVAudioPlayer?
    private var rendering: Task<String, Error>?
    // The clock and one-shot previews share the process-wide audio session.
    // nil means no clock, false mixes between prompts, and true ducks during speech.
    private var clockDucking: Bool?
    private(set) var isSpeaking = false
    private var playbackRequest = UUID()

    func sound(for alarm: AlarmRecord) async throws -> String {
        try await sound(text: SpokenTime.alarm(alarm))
    }

    func sound(text: String) async throws -> String {
        // A clock refill can overlap a preview or an alarm save. Serialize synthesis
        // so neither caller replaces the other's synthesizer or partially written file.
        while let rendering {
            _ = await rendering.result
            try Task.checkCancellation()
        }
        let task = Task {
            defer { rendering = nil }
            return try await render(text: text)
        }
        rendering = task
        return try await task.value
    }

    private func render(text: String) async throws -> String {
        let digest = SHA256.hash(data: Data("v2-en-US-\(text)".utf8)).map { String(format: "%02x", $0) }.joined()
        let name = "talking-clock-\(digest).caf"
        let directory = try FileManager.default.url(
            for: .libraryDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true
        ).appendingPathComponent("Sounds")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let output = directory.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: output.path),
            let file = try? AVAudioFile(forReading: output), file.length > 0
        {
            return name
        }
        defer { renderer = nil }
        let temporary = directory.appendingPathComponent("\(UUID().uuidString).caf")
        let synthesizer = AVSpeechSynthesizer()
        renderer = synthesizer
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = 0.44
        utterance.postUtteranceDelay = 0.3
        do {
            _ = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
                let writer = SpeechFileWriter(url: temporary) { continuation.resume(with: $0) }
                synthesizer.delegate = writer
                synthesizer.write(utterance) { writer.consume($0) }
                DispatchQueue.global().asyncAfter(deadline: .now() + 20) { writer.timeout() }
            }
            // A crash during synthesis leaves only an unreferenced temporary file.
            if FileManager.default.fileExists(atPath: output.path) { try FileManager.default.removeItem(at: output) }
            try FileManager.default.moveItem(at: temporary, to: output)
            try FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                ofItemAtPath: output.path)
            return name
        } catch {
            synthesizer.stopSpeaking(at: .immediate)
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
    }

    func preview(_ alarm: AlarmRecord) async throws {
        guard alarm.announcesTime else { return }
        try await speak(SpokenTime.alarm(alarm))
    }

    func speak(_ text: String) async throws {
        stop()
        let request = playbackRequest
        isSpeaking = true
        do {
            let name = try await sound(text: text)
            guard request == playbackRequest else { return }
            let library = try FileManager.default.url(
                for: .libraryDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
            player = try AVAudioPlayer(
                contentsOf: library.appendingPathComponent("Sounds").appendingPathComponent(name))
            try updateSession()
            player?.delegate = self
            guard player?.play() == true else { throw AudioFailure.unavailable }
        } catch {
            if request == playbackRequest { stop() }
            throw error
        }
    }

    func speakNow() async throws {
        let now = Date()
        try await speak(
            SpokenTime.clock(
                hour: Calendar.current.component(.hour, from: now),
                minute: Calendar.current.component(.minute, from: now)))
    }

    func stop() {
        playbackRequest = UUID()
        isSpeaking = false
        guard player != nil else { return }
        player?.stop()
        player = nil
        try? updateSession()
    }

    func startClock() throws {
        clockDucking = false
        try updateSession()
    }

    func setClockDucking(_ enabled: Bool) throws {
        clockDucking = enabled
        try updateSession()
    }

    func stopClock() {
        guard clockDucking != nil else { return }
        clockDucking = nil
        try? updateSession()
    }

    private func updateSession() throws {
        let session = AVAudioSession.sharedInstance()
        guard player != nil || clockDucking != nil else {
            try session.setActive(false, options: .notifyOthersOnDeactivation)
            return
        }
        let duck = player != nil || clockDucking == true
        try session.setCategory(
            .playback, mode: .voicePrompt,
            options: duck ? [.duckOthers, .interruptSpokenAudioAndMixWithOthers] : [.mixWithOthers])
        try session.setActive(true)
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            guard self.player === player else { return }
            self.player = nil
            self.isSpeaking = false
            try? self.updateSession()
        }
    }
}
