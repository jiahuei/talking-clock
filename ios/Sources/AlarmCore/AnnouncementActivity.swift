#if canImport(ActivityKit) && os(iOS)
    import ActivityKit
    import AppIntents
    import Foundation

    public struct AnnouncementActivity: ActivityAttributes {
        public static let stop = Notification.Name("StopClockAnnouncements")
        public struct ContentState: Codable, Hashable {
            public var nextAnnouncement: Date
            public init(nextAnnouncement: Date) { self.nextAnnouncement = nextAnnouncement }
        }
        public var title: String
        public init(title: String) { self.title = title }
    }

    public struct StopAnnouncementsIntent: LiveActivityIntent {
        public static var title: LocalizedStringResource = "Stop announcements"
        public init() {}
        public func perform() async throws -> some IntentResult {
            await MainActor.run {
                NotificationCenter.default.post(name: AnnouncementActivity.stop, object: nil)
            }
            return .result()
        }
    }
#endif
