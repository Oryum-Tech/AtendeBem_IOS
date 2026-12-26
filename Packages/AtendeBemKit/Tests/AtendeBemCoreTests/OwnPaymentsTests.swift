import Foundation
import Testing
@testable import AtendeBemCore

private func paymentsPeriod() throws -> ReportingPeriod {
    .preset(.month, relativeTo: try #require(ClinicClock.parseInstant("2026-10-15T12:00:00Z")))
}
private func paymentsUser(_ roles: [String]) throws -> User {
    try JSONDecoder().decode(User.self, from: JSONSerialization.data(withJSONObject:
        ["id": "synthetic-professional", "nome": "Conta fictícia", "email": "fixture@example.invalid", "papeis": roles]))
}
private func paymentsPayload(since: String? = "2026-10-14") -> [String: Any] {
    ["periodo": ["de": "2026-10-01", "ate": "2026-10-31"], "medidoDesde": since.map { $0 as Any } ?? NSNull(),
     "repasses": ["pago": NSDecimalNumber(string: "100.30"), "pendente": NSDecimalNumber(string: "10.20"), "itens": [
        ["id": "transfer-fixture-paid", "data": "2026-10-15", "valor": NSDecimalNumber(string: "100.30"), "status": "pago", "descricao": NSNull(), "liquidadoEm": "2026-10-20"],
        ["id": "transfer-fixture-pending", "data": "2026-10-21", "valor": NSDecimalNumber(string: "10.20"), "status": "pendente", "descricao": "Repasse fictício", "liquidadoEm": NSNull()]
     ]], "renovacoes": ["quantidade": 2, "valor": NSDecimalNumber(string: "50.20")]]
}
private func decodePayments(_ payload: [String: Any]) throws -> OwnPaymentsSnapshot {
    try JSONDecoder().decode(OwnPaymentsSnapshot.self, from: JSONSerialization.data(withJSONObject: payload))
}
private func paymentsAPI(_ transport: any HTTPTransport) async throws -> APIClient {
    let pair = try JSONDecoder().decode(TokenPair.self, from: Data(#"{"accessToken":"synthetic-access","refreshToken":"synthetic-refresh","expiraEm":900}"#.utf8))
    let api = APIClient(storage: MemoryStorage(StoredSession(tokens: pair)), transport: transport)
    _ = try await api.restoreSession(); return api
}

@Test func ownPaymentsAccessMatchesPositiveServerRolesWithoutGrantingClinicFinance() throws {
    for role in ["medico", "dentista", "fisioterapeuta", "psicologo", "fonoaudiologo", "nutricionista", "gestor", "admin"] {
        #expect(try paymentsUser([role]).canReadOwnPayments)
    }
    for roles in [[], ["enfermeiro"], ["recepcao"], ["contabilista"], ["residente"], ["preceptor"], ["unknown"]] {
        #expect(try !paymentsUser(roles).canReadOwnPayments)
    }
    #expect(try !paymentsUser(["medico"]).canReadFinancialReports)
}

@Test func ownPaymentsDoesNotRepresentUnmeasuredHistoryAsZero() throws {
    let period = try paymentsPeriod()
    let unmeasured = try decodePayments(paymentsPayload(since: nil))
    try unmeasured.validate(period: period)
    #expect(unmeasured.coverage == .notMeasured)
    let historical = try decodePayments(paymentsPayload(since: "2026-11-01"))
    #expect(historical.coverage == .predatesTracking)
    #expect(try decodePayments(paymentsPayload()).coverage == .partial)
    #expect(try decodePayments(paymentsPayload(since: "2026-10-01")).coverage == .recorded)
    var missing = paymentsPayload(); missing.removeValue(forKey: "medidoDesde")
    #expect(throws: (any Error).self) { try decodePayments(missing) }
}

@Test func ownPaymentsKeepsDecimalTransfersAndDirectRenewalsSeparate() throws {
    let value = try decodePayments(paymentsPayload())
    try value.validate(period: paymentsPeriod())
    #expect(value.repasses.pago == Decimal(string: "100.30"))
    #expect(value.repasses.pendente == Decimal(string: "10.20"))
    #expect(value.renovacoes.valor == Decimal(string: "50.20"))
    #expect(value.renovacoes.quantidade == 2)
    #expect(value.repasses.itens[0].statusTitle == "Pago")
    #expect(value.repasses.itens[1].statusTitle == "Pendente")
}

@Test func ownPaymentsRejectsWrongPeriodInvalidDatesAndDuplicateRecords() throws {
    let period = try paymentsPeriod()
    var wrongPeriod = paymentsPayload(); wrongPeriod["periodo"] = ["de": "2026-09-01", "ate": "2026-09-30"]
    #expect(throws: APIError.invalidResponse) { try decodePayments(wrongPeriod).validate(period: period) }
    #expect(throws: APIError.invalidResponse) { try decodePayments(paymentsPayload(since: "2026-02-30")).validate(period: period) }
    var duplicated = paymentsPayload()
    var transfers = try #require(duplicated["repasses"] as? [String: Any])
    let items = try #require(transfers["itens"] as? [[String: Any]])
    transfers["itens"] = [items[0], items[0]]; duplicated["repasses"] = transfers
    #expect(throws: APIError.invalidResponse) { try decodePayments(duplicated).validate(period: period) }
    var outside = paymentsPayload(); var item = items[0]; item["data"] = "2026-11-01"
    transfers["itens"] = [item]; outside["repasses"] = transfers
    #expect(throws: APIError.invalidResponse) { try decodePayments(outside).validate(period: period) }
}

@Test func ownPaymentsUsesOnlyPersonalReadEndpointAndExplicitPeriod() async throws {
    let period = try paymentsPeriod()
    let data = try JSONSerialization.data(withJSONObject: paymentsPayload())
    let payload = try #require(String(data: data, encoding: .utf8))
    let transport = StubTransport { request in
        #expect(request.httpMethod == "GET")
        #expect(request.url?.path == "/v1/financeiro/repasses/meus")
        #expect(URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems == period.queryItems)
        return (payload, 200)
    }
    let service = OwnPaymentsService(api: try await paymentsAPI(transport))
    let result = try await service.read(period: period, user: paymentsUser(["psicologo"]))
    #expect(result.coverage == .partial)
    #expect(await transport.count("/v1/financeiro/repasses/meus") == 1)
}

@Test func ownPaymentsDeniedRoleDoesNotSendARequest() async throws {
    let transport = StubTransport { _ in Issue.record("Denied role must not request payments"); return ("{}", 200) }
    let service = OwnPaymentsService(api: try await paymentsAPI(transport))
    await #expect(throws: APIError.http(403)) { try await service.read(period: paymentsPeriod(), user: paymentsUser(["contabilista"])) }
    #expect(await transport.count("/v1/financeiro/repasses/meus") == 0)
}

private actor HeldPaymentsTransport: HTTPTransport {
    private var started = false
    private var starter: CheckedContinuation<Void, Never>?
    private var release: CheckedContinuation<Void, Never>?
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        started = true; starter?.resume(); starter = nil
        await withCheckedContinuation { release = $0 }
        return (try JSONSerialization.data(withJSONObject: paymentsPayload()),
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
    func waitForRequest() async {
        if !started { await withCheckedContinuation { starter = $0 } }
    }
    func finish() { release?.resume(); release = nil }
}

@Test func ownPaymentsDiscardsReadAfterSessionBoundary() async throws {
    let transport = HeldPaymentsTransport(), user = try paymentsUser(["medico"]), period = try paymentsPeriod()
    let api = try await paymentsAPI(transport), service = OwnPaymentsService(api: api)
    let task = Task { try await service.read(period: period, user: user) }
    await transport.waitForRequest(); try await api.logout(); await transport.finish()
    await #expect(throws: APIError.contextChanged) { try await task.value }
}
