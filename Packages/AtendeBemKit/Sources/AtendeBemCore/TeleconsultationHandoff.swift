import Foundation

/// The current video handoff requires the production web application.
/// A test appointment must never be sent to that application.
public enum TeleconsultationHandoff {
    public static func isAvailable(in environment: RuntimeEnvironment) -> Bool {
        environment == .production
    }

    public static func url(
        for room: TelemedicineRoom, appointmentID: String, environment: RuntimeEnvironment,
        preparedContextID: UUID?, currentContextID: UUID, now: Date = Date()
    ) -> URL? {
        guard isAvailable(in: environment), preparedContextID == currentContextID,
              !room.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !appointmentID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              appointmentID.rangeOfCharacter(from: .controlCharacters) == nil,
              room.agendamentoId == appointmentID,
              room.status == "aguardando" || room.status == "em_andamento",
              let expiration = expirationDate(room.expiraEm), expiration > now else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "app.atendebem.io"
        components.path = "/teleconsulta"
        components.queryItems = [URLQueryItem(name: "agendamentoId", value: appointmentID)]
        // URLSearchParams on the web interprets a literal plus as a space.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }

    private static func expirationDate(_ value: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: value) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value)
    }
}
