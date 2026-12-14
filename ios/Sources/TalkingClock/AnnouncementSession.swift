import AlarmCore
import Foundation
import Observation

@MainActor @Observable final class AnnouncementSession {
    let clock: ClockAnnouncements
    var timerInterval = 60
    var errorMessage: String?
    private let audio: AlarmAudio
    private var timerTask: Task<Void, Never>?

    init(audio: AlarmAudio, playback: any ClockPlayback) {
        self.audio = audio
        clock = ClockAnnouncements(playback: playback)
    }

    func updateTimer(deadline: Date?, active: Bool) {
        timerTask?.cancel()
        guard active, let deadline else { return }
        timerTask = Task {
            while !Task.isCancelled {
                guard let next = IntervalScheduler.nextTimer(after: Date(), deadline: deadline, interval: timerInterval)
                else { return }
                do {
                    try await Task.sleep(for: .seconds(max(0, next.timeIntervalSinceNow)))
                    try Task.checkCancellation()
                    if Date().timeIntervalSince(next) < 2 {
                        try await audio.speak(SpokenTime.remaining(Int(deadline.timeIntervalSince(next).rounded())))
                    }
                } catch is CancellationError { return } catch {
                    errorMessage = error.localizedDescription
                    return
                }
            }
        }
    }
}
