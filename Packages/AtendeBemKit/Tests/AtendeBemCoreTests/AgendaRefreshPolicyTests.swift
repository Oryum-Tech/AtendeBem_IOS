import Foundation
import Testing
@testable import AtendeBemCore

@Suite struct AgendaRefreshPolicyTests {
    @Test func clinicMidnightChangesWhichSelectedDayCanPoll() throws {
        let before = try #require(ClinicClock.parseInstant("2026-10-08T02:59:59Z"))
        let midnight = try #require(ClinicClock.parseInstant("2026-10-08T03:00:00Z"))
        #expect(AgendaRefreshPolicy.pollingInterval(day: "2026-10-07", now: before, isVisible: true, isActive: true) != nil)
        #expect(AgendaRefreshPolicy.pollingInterval(day: "2026-10-08", now: before, isVisible: true, isActive: true) == nil)
        #expect(AgendaRefreshPolicy.pollingInterval(day: "2026-10-07", now: midnight, isVisible: true, isActive: true) == nil)
        #expect(AgendaRefreshPolicy.pollingInterval(day: "2026-10-08", now: midnight, isVisible: true, isActive: true) != nil)
    }

    @Test(arguments: ["2026-10-06", "2026-10-08", "", "2026-10-07T00:00:00Z"])
    func historicalFutureOrInvalidSelectedDayDoesNotPoll(_ day: String) throws {
        let now = try #require(ClinicClock.parseInstant("2026-10-07T15:00:00Z"))
        #expect(AgendaRefreshPolicy.pollingInterval(day: day, now: now, isVisible: true, isActive: true) == nil)
    }

    @Test(arguments: [(false, true), (true, false), (false, false)])
    func backgroundOrCoveredScreenStopsNetworkAndClock(_ visibility: (Bool, Bool)) throws {
        let now = try #require(ClinicClock.parseInstant("2026-10-07T15:00:00Z"))
        let (visible, active) = visibility
        #expect(AgendaRefreshPolicy.pollingInterval(day: "2026-10-07", now: now, isVisible: visible, isActive: active) == nil)
        #expect(AgendaRefreshPolicy.secondsUntilNextClinicDay(now: now, isVisible: visible, isActive: active) == nil)
    }

    @Test func returningToVisibleForegroundEnablesCurrentDayRevalidation() throws {
        let now = try #require(ClinicClock.parseInstant("2026-10-07T15:00:00Z"))
        #expect(AgendaRefreshPolicy.pollingInterval(day: "2026-10-07", now: now, isVisible: false, isActive: true) == nil)
        #expect(AgendaRefreshPolicy.pollingInterval(day: "2026-10-07", now: now, isVisible: true, isActive: true) == 15)
    }

    @Test func clinicClockWakesAtMidnightInsteadOfUTCDayBoundary() throws {
        let utcMidnight = try #require(ClinicClock.parseInstant("2027-01-01T00:00:00Z"))
        let before = try #require(ClinicClock.parseInstant("2027-01-01T02:59:59.750Z"))
        let midnight = try #require(ClinicClock.parseInstant("2027-01-01T03:00:00Z"))
        #expect(AgendaRefreshPolicy.secondsUntilNextClinicDay(now: utcMidnight, isVisible: true, isActive: true) == 10_800)
        #expect(AgendaRefreshPolicy.secondsUntilNextClinicDay(now: before, isVisible: true, isActive: true) == 0.25)
        #expect(AgendaRefreshPolicy.secondsUntilNextClinicDay(now: midnight, isVisible: true, isActive: true) == 86_400)
    }
}
