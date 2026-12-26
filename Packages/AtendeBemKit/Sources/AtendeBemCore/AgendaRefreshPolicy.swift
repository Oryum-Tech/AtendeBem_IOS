import Foundation

/// Follows the agenda service's UTC−03:00 day, independently of the device time zone.
public enum AgendaRefreshPolicy {
    public static func pollingInterval(day: String, now: Date, isVisible: Bool, isActive: Bool) -> TimeInterval? {
        guard isVisible, isActive, day == ClinicClock.day(now) else { return nil }
        return 15
    }

    /// A clock wake changes today's eligibility without polling a historical or future day.
    public static func secondsUntilNextClinicDay(now: Date, isVisible: Bool, isActive: Bool) -> TimeInterval? {
        guard isVisible, isActive else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = ClinicClock.timeZone
        guard let midnight = calendar.dateInterval(of: .day, for: now)?.end else { return nil }
        return max(0.1, midnight.timeIntervalSince(now))
    }
}
