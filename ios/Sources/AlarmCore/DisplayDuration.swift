import Foundation

/// On-screen duration labels from the Halo Ramp reference.
/// Labels use digits so they stay short, while speech keeps `SpokenTime`'s spelled-out words.
public enum DisplayDuration {
    /// Formats the wait before a pending time, such as "in 9 min" or "in 11 h 40 min".
    /// It rounds up, so a time that is seconds away never reads as "in 0 min".
    public static func until(_ interval: TimeInterval) -> String {
        let minutes = max(1, Int(ceil(interval / 60)))
        guard minutes >= 60 else { return "in \(minutes) min" }
        return "in \(minutes / 60) h" + (minutes % 60 == 0 ? "" : " \(minutes % 60) min")
    }

    /// Formats a timer length in full units, such as "1 hour 30 minutes 5 seconds", omitting zero parts.
    public static func long(_ seconds: Int) -> String {
        parts(seconds).map { count, unit in "\(count) \(unit)\(count == 1 ? "" : "s")" }.joined(separator: " ")
    }

    /// Formats a timer length in short units, such as "1 h 30 min 5 s", for when the long form does not fit.
    public static func short(_ seconds: Int) -> String {
        let units = ["hour": "h", "minute": "min", "second": "s"]
        return parts(seconds).map { count, unit in "\(count) \(units[unit]!)" }.joined(separator: " ")
    }

    private static func parts(_ seconds: Int) -> [(Int, String)] {
        [(seconds / 3600, "hour"), (seconds % 3600 / 60, "minute"), (seconds % 60, "second")].filter { $0.0 > 0 }
    }
}
