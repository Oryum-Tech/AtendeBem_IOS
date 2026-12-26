import Foundation

public enum AgendaWeekday: Int, Sendable, CaseIterable, Identifiable {
    case sunday = 0, monday, tuesday, wednesday, thursday, friday, saturday
    public var id: Int { rawValue }
    public var title: String {
        switch self {
        case .sunday: "Domingo"
        case .monday: "Segunda-feira"
        case .tuesday: "Terça-feira"
        case .wednesday: "Quarta-feira"
        case .thursday: "Quinta-feira"
        case .friday: "Sexta-feira"
        case .saturday: "Sábado"
        }
    }
}

public enum AgendaScheduleStatus: Sendable {
    case configured, configurationUnconfirmed, unknown
}

/// Read-only projection. Calendar feed credentials and unrelated preferences are not retained.
public struct AgendaSchedulePreferences: Decodable, Sendable {
    public let workingDays: [AgendaWeekday]
    public let defaultDurationMinutes: Int
    public let configurationStatus: AgendaScheduleStatus

    private enum CodingKeys: String, CodingKey {
        case diasAtendimento, duracaoPadraoMin, gradeConfigurada
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let days = try values.decode([Int].self, forKey: .diasAtendimento)
        guard !days.isEmpty, Set(days).count == days.count,
              days.allSatisfy({ AgendaWeekday(rawValue: $0) != nil }) else {
            throw DecodingError.dataCorruptedError(forKey: .diasAtendimento, in: values,
                                                   debugDescription: "Invalid working days")
        }
        let duration = try values.decode(Int.self, forKey: .duracaoPadraoMin)
        guard (5...240).contains(duration), duration.isMultiple(of: 5) else {
            throw DecodingError.dataCorruptedError(forKey: .duracaoPadraoMin, in: values,
                                                   debugDescription: "Invalid appointment duration")
        }
        // Monday first in the presentation; the service uses Sunday = 0.
        workingDays = days.compactMap(AgendaWeekday.init(rawValue:)).sorted {
            ($0.rawValue + 6) % 7 < ($1.rawValue + 6) % 7
        }
        defaultDurationMinutes = duration
        switch try values.decodeIfPresent(Bool.self, forKey: .gradeConfigurada) {
        case true: configurationStatus = .configured
        case false: configurationStatus = .configurationUnconfirmed
        case nil: configurationStatus = .unknown
        }
    }
}
