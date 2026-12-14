#if DEBUG && targetEnvironment(simulator)
    import AlarmCore
    import Foundation

    /// UI tests exercise the real stores without reading saved alarms or registering anything with AlarmKit.
    @MainActor final class ScreenshotFixtures: AlarmPersistence, AlarmScheduling, TimerScheduling, ClockPlayback {
        private var document = AlarmDocument()
        private var registrations: [SystemAlarm] = []
        private var timers: [UUID: TimerRegistration] = [:]
        let defaults = UserDefaults(suiteName: "TalkingClockScreenshots")!

        private let liveActivitiesEnabled: Bool

        init(scenario: String) {
            liveActivitiesEnabled = scenario != "foreground"
            defaults.removePersistentDomain(forName: "TalkingClockScreenshots")
            if scenario == "ringing" {
                let alarm = AlarmRecord(label: "Morning walk", hour: 7, minute: 15, weekdays: Set(2...6))
                document.records = [alarm]
                registrations = [SystemAlarm(id: alarm.systemID, isAlerting: true)]
            }
        }

        func startActivity(next: Date) -> Bool { liveActivitiesEnabled }
        func updateActivity(next: Date) async {}
        func endActivity() {}
        func schedule(at date: Date) async throws -> TimeInterval? { 3 }
        func setDucking(_ enabled: Bool) throws {}
        func stopAudio() {}

        func load() -> AlarmDocument { document }
        func save(_ document: AlarmDocument) { self.document = document }
        func authorize() async {}
        func alarms() -> [SystemAlarm] { registrations }
        func schedule(_ alarm: AlarmRecord) async { registrations.append(SystemAlarm(id: alarm.systemID)) }
        func stop(id: UUID) {
            if let index = registrations.firstIndex(where: { $0.id == id }) {
                registrations[index].isAlerting = false
            }
        }

        func prepare() async {}
        func schedule(id: UUID, duration: Int) async { timers[id] = .countdown(deadline: nil) }
        func state(id: UUID) -> TimerRegistration? { timers[id] }
        func pause(id: UUID) { timers[id] = .paused(remaining: nil) }
        func resume(id: UUID) { timers[id] = .countdown(deadline: nil) }
        func cancel(id: UUID) {
            registrations.removeAll { $0.id == id }
            timers[id] = nil
        }
    }
#endif
