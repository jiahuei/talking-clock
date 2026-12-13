#if DEBUG && targetEnvironment(simulator)
    import AlarmCore
    import Foundation

    /// UI tests exercise the real stores without reading saved alarms or registering anything with AlarmKit.
    @MainActor final class ScreenshotFixtures: AlarmPersistence, AlarmScheduling, TimerScheduling {
        private var document = AlarmDocument()
        private var registrations: [SystemAlarm] = []
        private var timers: [UUID: TimerRegistration] = [:]
        let defaults = UserDefaults(suiteName: "TalkingClockScreenshots")!

        init(ringing: Bool) {
            defaults.removePersistentDomain(forName: "TalkingClockScreenshots")
            if ringing {
                let alarm = AlarmRecord(label: "Morning walk", hour: 7, minute: 15, weekdays: Set(2...6))
                document.records = [alarm]
                registrations = [SystemAlarm(id: alarm.systemID, isAlerting: true)]
            }
        }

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
