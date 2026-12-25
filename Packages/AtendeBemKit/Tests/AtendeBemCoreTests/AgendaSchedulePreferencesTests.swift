import Foundation
import Testing
@testable import AtendeBemCore

private func schedule(_ extra: String = "", days: String = "[1,2,3,4,5]", duration: Int = 30) throws -> AgendaSchedulePreferences {
    try JSONDecoder().decode(AgendaSchedulePreferences.self,
        from: Data("{\"diasAtendimento\":\(days),\"duracaoPadraoMin\":\(duration)\(extra)}".utf8))
}

@Test func scheduleDoesNotInferConfigurationFromDefaultDaysOrTimestamp() throws {
    #expect(try schedule().configurationStatus == .unknown)
    #expect(try schedule(",\"gradeConfiguradaEm\":\"2026-10-14T12:00:00Z\"").configurationStatus == .unknown)
    #expect(try schedule(",\"gradeConfigurada\":null").configurationStatus == .unknown)
    #expect(try schedule(",\"gradeConfigurada\":false").configurationStatus == .configurationUnconfirmed)
    #expect(try schedule(",\"gradeConfigurada\":true").configurationStatus == .configured)
}

@Test func scheduleWithoutNewConfirmationCanStillHaveCustomWorkingDays() throws {
    let value = try schedule(",\"gradeConfigurada\":false", days: "[2,4]")
    #expect(value.configurationStatus == .configurationUnconfirmed)
    #expect(value.workingDays == [.tuesday, .thursday])
}

@Test func schedulePreservesWeekendAndOrdersMondayFirst() throws {
    let value = try schedule(days: "[0,6,1]")
    #expect(value.workingDays == [.monday, .saturday, .sunday])
    #expect(value.defaultDurationMinutes == 30)
}

@Test func scheduleRejectsMalformedValuesInsteadOfInventingWorkingDays() {
    for days in ["[]", "[1,1]", "[-1,2]", "[7]", "[1.5]", "null"] {
        #expect(throws: (any Error).self) { try schedule(days: days) }
    }
    for duration in [0, -5, 7, 245] {
        #expect(throws: (any Error).self) { try schedule(duration: duration) }
    }
}
