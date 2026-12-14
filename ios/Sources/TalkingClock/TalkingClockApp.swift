import AlarmCore
import AlarmKit
import Combine
import SwiftUI

@main
struct TalkingClockApp: App {
    @State private var store: AlarmStore
    private let audio: AlarmAudio
    @State private var session: AnnouncementSession
    @State private var timer: TimerStore
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let audio = AlarmAudio()
        self.audio = audio
        #if DEBUG && targetEnvironment(simulator)
            if let scenario = ProcessInfo.processInfo.environment["SCREENSHOT_SCENARIO"] {
                let fixtures = ScreenshotFixtures(scenario: scenario)
                _session = State(initialValue: AnnouncementSession(audio: audio, playback: fixtures))
                _store = State(initialValue: AlarmStore(scheduler: fixtures, repository: fixtures))
                _timer = State(initialValue: TimerStore(scheduler: fixtures, defaults: fixtures.defaults))
                return
            }
        #endif
        let playback = SystemClockPlayback(audio: audio)
        let session = AnnouncementSession(audio: audio, playback: playback)
        playback.observeSession(session.clock)
        _session = State(initialValue: session)
        _timer = State(initialValue: TimerStore(scheduler: SystemTimerScheduler(audio: audio)))
        let directory = URL.applicationSupportDirectory.appendingPathComponent("TalkingClock", isDirectory: true)
        _store = State(
            initialValue: AlarmStore(
                scheduler: SystemAlarmScheduler(audio: audio),
                repository: FileAlarmRepository(url: directory.appendingPathComponent("alarms.json"))))
    }

    var body: some Scene {
        WindowGroup { productionView }
    }

    private var productionView: some View {
        MainView(store: store, audio: audio, session: session, timer: timer)
            .tint(.orange)
            .task {
                store.refresh()
                timer.refresh()
                for await _ in AlarmManager.shared.alarmUpdates {
                    store.refresh()
                    timer.refresh()
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    store.refresh()
                    timer.refresh()
                } else if audio.isSpeaking {
                    audio.stop()
                }
                session.clock.setForeground(phase == .active)
                session.updateTimer(deadline: timer.countdown.deadline, active: phase == .active)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) {
                _ in
                // Re-render queued local times after a clock or time zone change.
                if session.clock.minutes > 0 && (scenePhase == .active || session.clock.hasActivity) {
                    session.clock.select(session.clock.minutes)
                }
            }
    }
}
