import Foundation
import Testing
@testable import AtendeBemCore

private let billingAccessJSON = #"{"clinicaId":"clinic-test","planoId":"plan-test","provedor":"app_store","estadoApple":"ativa","estadoEfetivo":"ativa","acessoAte":"2027-01-01T00:00:00.000Z","versao":2,"propagacao":"confirmada","recursos":["agenda"],"podeComprar":false}"#

@Test func appleDeliveryWaitsForServerPropagation() throws {
    let pending = "{\"recebida\":true,\"duplicada\":false,\"estado\":\"aguardando_confirmacao\",\"acesso\":" + billingAccessJSON + "}"
    let result = try JSONDecoder().decode(AppleTransactionReceipt.self, from: Data(pending.utf8))
    try result.validate(clinicID: "clinic-test")
    #expect(!result.deliveryConfirmed)
    let inconsistent = pending.replacingOccurrences(of: "\"propagacao\":\"confirmada\"", with: "\"propagacao\":\"pendente\"")
        .replacingOccurrences(of: "\"estado\":\"aguardando_confirmacao\"", with: "\"estado\":\"confirmada\"")
    #expect(!(try JSONDecoder().decode(AppleTransactionReceipt.self, from: Data(inconsistent.utf8))).deliveryConfirmed)
}

@Test func appleReceiptFromAnotherClinicCannotFinishDelivery() throws {
    let value = "{\"recebida\":true,\"duplicada\":true,\"estado\":\"confirmada\",\"acesso\":" + billingAccessJSON + "}"
    let result = try JSONDecoder().decode(AppleTransactionReceipt.self, from: Data(value.utf8))
    #expect(throws: APIError.invalidResponse) { try result.validate(clinicID: "other-clinic") }
    try result.validate(clinicID: "clinic-test")
    #expect(result.deliveryConfirmed)
}

@Test func appleCatalogRejectsDuplicateAndUnconfiguredProducts() throws {
    let product = #"{"produtoId":"io.test.monthly","planoId":"plan-test","grupoId":"group-test","periodo":"P1M","nome":"Teste","recursos":[],"profissionais":1}"#
    for products in ["[]", "[" + product + "," + product + "]", "[" + product.replacingOccurrences(of: "io.test.monthly", with: " ") + "]"] {
        let catalog = try JSONDecoder().decode(AppleBillingCatalog.self, from: Data(("{\"ambiente\":\"Sandbox\",\"produtos\":" + products + "}").utf8))
        #expect(throws: APIError.invalidResponse) { try catalog.validate() }
    }
    #expect(throws: (any Error).self) {
        _ = try JSONDecoder().decode(AppleBillingCatalog.self, from: Data(("{\"ambiente\":\"Unknown\",\"produtos\":[" + product + "]}").utf8))
    }
}

@Test func signedAppleTransactionStaysInOneNonReplayedRequest() async throws {
    let pair = try JSONDecoder().decode(TokenPair.self, from: Data(#"{"accessToken":"test-access","refreshToken":"test-refresh","expiraEm":900}"#.utf8))
    let transport = StubTransport { request in
        #expect(request.url?.path == "/v1/compras-apple/transacoes")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-access")
        let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: String]
        #expect(body["transacaoAssinada"] == "header.payload.signature")
        #expect(body["usuarioId"] == nil && body["clinicaId"] == nil)
        return ("{}", 401)
    }
    let api = APIClient(storage: MemoryStorage(StoredSession(tokens: pair)), transport: transport)
    _ = try await api.restoreSession()
    let epoch = await api.requestContextID()
    await #expect(throws: APIError.http(401)) {
        _ = try await api.submitAppleTransaction(signedTransaction: "header.payload.signature", purchaseContextID: nil,
            clinicID: "clinic-test", expectedContext: epoch)
    }
    #expect(await transport.all().count == 1)
}

@Test func appleContextMustMatchProductClinicAndLifetime() throws {
    let json = #"{"contextoId":"11111111-1111-4111-8111-111111111111","clinicaId":"clinic-test","appAccountToken":"22222222-2222-4222-8222-222222222222","produtoId":"io.test.monthly","expiraEm":"2027-01-01T00:00:00Z","provedorAtual":"trial"}"#
    let context = try JSONDecoder().decode(ApplePurchaseContext.self, from: Data(json.utf8))
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    try context.validate(clinicID: "clinic-test", productID: "io.test.monthly", now: now)
    #expect(throws: APIError.invalidResponse) { try context.validate(clinicID: "other", productID: "io.test.monthly", now: now) }
    #expect(throws: APIError.invalidResponse) { try context.validate(clinicID: "clinic-test", productID: "io.test.other", now: now) }
    #expect(throws: APIError.invalidResponse) { try context.validate(clinicID: "clinic-test", productID: "io.test.monthly", now: .distantFuture) }
}
