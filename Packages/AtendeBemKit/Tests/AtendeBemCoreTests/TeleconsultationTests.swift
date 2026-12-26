import Foundation
import Testing
@testable import AtendeBemCore

private let teleconsultationNow = Date(timeIntervalSince1970: 2_000_000_000)

private func teleconsultationRoom(
    appointmentID: String = "fixture", status: String = "aguardando", expiration: String? = nil
) -> TelemedicineRoom {
    TelemedicineRoom(id: "room-fixture", agendamentoId: appointmentID, status: status,
        criptografia: "srtp", expiraEm: expiration ?? ISO8601DateFormatter().string(from: teleconsultationNow.addingTimeInterval(600)))
}

@Test func sandboxTeleconsultationRoutesRejectBeforeNetwork() async throws {
    let tokens = TokenPair(accessToken: "fixture-access", refreshToken: "fixture-refresh", expiraEm: 900)
    let storage = MemoryStorage(StoredSession(tokens: tokens, environment: .sandbox))
    let transport = StubTransport { _ in ("{}", 200) }
    let api = APIClient(storage: storage, transport: transport, environment: .sandbox)
    _ = try await api.restoreSession()
    await #expect(throws: APIError.featureUnavailable) {
        let _: EmptyResponse = try await api.post(["salas"], body: ["agendamentoId": "fixture"])
    }
    await #expect(throws: APIError.featureUnavailable) {
        let _: EmptyResponse = try await api.get(["salas", "fixture", "fila"])
    }
    await #expect(throws: APIError.featureUnavailable) {
        let _: EmptyResponse = try await api.post(["salas", "fixture", "token"], body: ["participante": "medico"])
    }
    #expect(await transport.all().isEmpty)
    #expect(try storage.load()?.tokens.refreshToken == "fixture-refresh")
}

@Test func productionTeleconsultationPreparationStillUsesItsAuthorizedAPI() async throws {
    let tokens = TokenPair(accessToken: "fixture-access", refreshToken: "fixture-refresh", expiraEm: 900)
    let transport = StubTransport { request in
        #expect(request.url?.absoluteString == "https://api.atendebem.io/v1/salas")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture-access")
        return (#"{"id":"room-fixture","agendamentoId":"fixture","status":"aguardando","criptografia":"srtp","expiraEm":"2033-05-18T04:00:00Z"}"#, 200)
    }
    let api = APIClient(storage: MemoryStorage(StoredSession(tokens: tokens)), transport: transport)
    _ = try await api.restoreSession()
    let room: TelemedicineRoom = try await api.post(["salas"], body: ["agendamentoId": "fixture"])
    #expect(room.agendamentoId == "fixture")
    #expect(await transport.all().count == 1)
}

@Test func sandboxTeleconsultationNeverReturnsAnExternalHandoff() {
    let context = UUID()
    #expect(!TeleconsultationHandoff.isAvailable(in: .sandbox))
    #expect(TeleconsultationHandoff.url(for: teleconsultationRoom(), appointmentID: "fixture",
        environment: .sandbox, preparedContextID: context, currentContextID: context, now: teleconsultationNow) == nil)
}

@Test func teleconsultationHandoffUsesOneEncodedIdentifierWithoutCredentials() throws {
    let id = "fixture+with&reserved=?#á"
    let context = UUID()
    let url = try #require(TeleconsultationHandoff.url(for: teleconsultationRoom(appointmentID: id),
        appointmentID: id, environment: .production, preparedContextID: context,
        currentContextID: context, now: teleconsultationNow))
    let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
    #expect(components.scheme == "https")
    #expect(components.host == "app.atendebem.io")
    #expect(components.path == "/teleconsulta")
    #expect(components.queryItems == [URLQueryItem(name: "agendamentoId", value: id)])
    #expect(components.user == nil && components.password == nil && components.fragment == nil)
    #expect(components.percentEncodedQuery?.contains("%2B") == true)
}

@Test func teleconsultationHandoffRejectsStaleContextWrongRoomAndExpiredOrUnknownState() {
    let context = UUID()
    func handoff(_ room: TelemedicineRoom, prepared: UUID? = context, current: UUID? = nil) -> URL? {
        TeleconsultationHandoff.url(for: room, appointmentID: "fixture", environment: .production,
            preparedContextID: prepared, currentContextID: current ?? context, now: teleconsultationNow)
    }
    #expect(handoff(teleconsultationRoom(), prepared: nil) == nil)
    #expect(handoff(teleconsultationRoom(), current: UUID()) == nil)
    #expect(handoff(teleconsultationRoom(appointmentID: "another-appointment")) == nil)
    for status in ["encerrada", "expired", "unknown", ""] {
        #expect(handoff(teleconsultationRoom(status: status)) == nil)
    }
    for expiration in ["not-a-date", "2030-01-01T00:00:00Z", ISO8601DateFormatter().string(from: teleconsultationNow)] {
        #expect(handoff(teleconsultationRoom(expiration: expiration)) == nil)
    }
    #expect(handoff(teleconsultationRoom()) != nil)
    #expect(handoff(teleconsultationRoom(status: "em_andamento")) != nil)
    #expect(handoff(teleconsultationRoom(expiration: "2033-05-18T04:00:00.123Z")) != nil)
}
