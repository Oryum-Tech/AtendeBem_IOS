import Foundation
import Testing
@testable import AtendeBemCore

private let recoveryID = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
private let recoveryToken = "rct_11111111-1111-4111-8111-111111111111_" + String(repeating: "a", count: 64)
private let recoveryReceipt = #"{"id":"11111111-1111-4111-8111-111111111111","estado":"recebida","versao":1,"solicitadoEm":"2026-01-01T00:00:00Z","atualizadoEm":"2026-01-01T00:00:00Z","podeCancelar":true,"mensagem":"Pedido recebido","retencoes":[]}"#
private func recoveryProof(tracking: Bool = true) throws -> AccountDeletionProof {
    var body: [String: Any] = ["prova": String(repeating: "x", count: 48), "finalidade": "solicitar-exclusao",
        "intencao": recoveryID.uuidString, "expiraEm": "2030-01-01T00:00:00Z"]
    if tracking { body["acompanhamento"] = ["id": recoveryID.uuidString, "token": recoveryToken] }
    return try JSONDecoder().decode(AccountDeletionProof.self, from: JSONSerialization.data(withJSONObject: body))
}
private func recoveryAPI(_ transport: StubTransport) async throws -> APIClient {
    let pair = try JSONDecoder().decode(TokenPair.self, from: Data(#"{"accessToken":"synthetic-access","refreshToken":"synthetic-refresh","expiraEm":900}"#.utf8))
    let api = APIClient(storage: MemoryStorage(StoredSession(tokens: pair)), transport: transport)
    _ = try await api.restoreSession()
    return api
}
private final class RecoveryReceiptStore: AccountDeletionReceiptStore, @unchecked Sendable {
    private let lock = NSLock()
    private var saves = 0
    private let storage: AccountDeletionReceiptStorage
    let fails: Bool
    let environment: RuntimeEnvironment
    init(fails: Bool = false, environment: RuntimeEnvironment = .production) {
        self.fails = fails; self.environment = environment
        self.storage = AccountDeletionReceiptStorage(environment: environment, keychain: TestDeletionKeychain())
    }
    var count: Int { lock.withLock { saves } }
    func prepare(_ receipt: AccountDeletionPreparedReceipt, ownerID: String, intention: UUID) throws -> AccountDeletionReceiptStorage.Reservation {
        if fails { throw APIError.secureStorage }
        let result = try storage.prepare(receipt, ownerID: ownerID, intention: intention)
        lock.withLock { saves += 1 }
        return result
    }
    func all() throws -> [AccountDeletionReceiptStorage.Saved] { try storage.all() }
    func recordOutcome(_ saved: AccountDeletionReceiptStorage.Saved, outcome: AccountDeletionReceiptStorage.LocalOutcome) throws -> AccountDeletionReceiptStorage.Saved {
        try storage.recordOutcome(saved, outcome: outcome)
    }
    func associateLegacy(_ saved: AccountDeletionReceiptStorage.Saved, ownerID: String, confirmedReceiptID: UUID) throws -> AccountDeletionReceiptStorage.Saved {
        try storage.associateLegacy(saved, ownerID: ownerID, confirmedReceiptID: confirmedReceiptID)
    }
}

@Test func review131StorageFailurePreventsDestructiveRequest() async throws {
    let transport = StubTransport { _ in Issue.record("No request is allowed without retained receipt"); return ("{}", 500) }
    let api = try await recoveryAPI(transport)
    await #expect(throws: APIError.secureStorage) {
        _ = try await deliverAccountDeletion(api: api, store: RecoveryReceiptStore(fails: true),
            ownerID: "synthetic-owner", intention: recoveryID, proof: recoveryProof(), expectedContext: api.requestContextID())
    }
    #expect(await transport.all().isEmpty)
}

@Test func review131LegacyProofCannotStartUnrecoverableDeletion() async throws {
    let transport = StubTransport { _ in Issue.record("No destructive request for unsupported recovery contract"); return ("{}", 500) }
    let api = try await recoveryAPI(transport)
    await #expect(throws: APIError.invalidResponse) {
        _ = try await deliverAccountDeletion(api: api, store: RecoveryReceiptStore(),
            ownerID: "synthetic-owner", intention: recoveryID, proof: recoveryProof(tracking: false), expectedContext: api.requestContextID())
    }
    #expect(await transport.all().isEmpty)
}

@Test func review131LostDeletionResponseRecoversByPrivateGetAfterLogout() async throws {
    let storage = RecoveryReceiptStore()
    let transport = StubTransport { request in
        #expect(storage.count == 1)
        if request.httpMethod == "POST" {
            let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
            #expect((body["acompanhamentoId"] as? String)?.lowercased() == recoveryID.uuidString.lowercased())
            throw URLError(.networkConnectionLost)
        }
        #expect(request.httpMethod == "GET")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(request.value(forHTTPHeaderField: "x-deletion-receipt") == recoveryToken)
        return ("{\"recibo\":" + recoveryReceipt + "}", 200)
    }
    let api = try await recoveryAPI(transport)
    let result = try await deliverAccountDeletion(api: api, store: storage, ownerID: "synthetic-owner", intention: recoveryID,
        proof: recoveryProof(), expectedContext: api.requestContextID())
    #expect(!result.acknowledged)
    try await api.logout()
    let read = try await api.accountDeletionReceipt(try #require(result.saved))
    #expect(read.estado == .received)
    let requests = await transport.all()
    #expect(requests.count == 2 && requests.filter { $0.httpMethod == "POST" }.count == 1)
    let savedDescription = result.saved?.description ?? ""
    #expect(!savedDescription.contains(recoveryToken))
}

@Test func review131DeletionAcknowledgementMustMatchPreparedReceipt() async throws {
    for wrongID in [false, true] {
        let receipt = wrongID ? recoveryReceipt.replacingOccurrences(of: recoveryID.uuidString.lowercased(), with: UUID().uuidString.lowercased()) : recoveryReceipt
        let transport = StubTransport { _ in
            ("{\"recibo\":" + receipt + ",\"reciboToken\":\"" + recoveryToken + "\",\"repetida\":false}", 201)
        }
        let api = try await recoveryAPI(transport)
        let result = try await deliverAccountDeletion(api: api, store: RecoveryReceiptStore(), ownerID: "synthetic-owner", intention: recoveryID,
            proof: recoveryProof(), expectedContext: api.requestContextID())
        #expect(result.acknowledged == !wrongID)
        #expect(result.saved?.receiptID == recoveryID)
        #expect(await transport.all().count == 1)
    }
}

private func recoveryAppleReceipt(confirmed: Bool) -> String {
    let state = confirmed ? "confirmada" : "aguardando_confirmacao"
    let propagation = confirmed ? "confirmada" : "pendente"
    return "{\"recebida\":true,\"duplicada\":true,\"estado\":\"\(state)\",\"acesso\":{\"clinicaId\":\"clinic-test\",\"planoId\":\"plan-test\",\"provedor\":\"app_store\",\"estadoApple\":\"ativa\",\"estadoEfetivo\":\"ativa\",\"acessoAte\":null,\"versao\":2,\"propagacao\":\"\(propagation)\",\"recursos\":[],\"podeComprar\":false}}"
}
private actor RecoveryAppleReplies {
    var remaining: Int
    init(pending: Int) { remaining = pending }
    func reply() -> String { let confirmed = remaining == 0; remaining = max(0, remaining - 1); return recoveryAppleReceipt(confirmed: confirmed) }
}

@Test @MainActor func review131ApplePendingPropagationRetriesSameTransactionWithoutNewPurchase() async throws {
    let replies = RecoveryAppleReplies(pending: 1)
    let transport = StubTransport { request in
        #expect(request.url?.path == "/v1/compras-apple/transacoes")
        return (await replies.reply(), 200)
    }
    let api = try await recoveryAPI(transport)
    var waits = 0
    let result = try await AppleDeliveryRecovery.reconcile(api: api, signedTransaction: "header.payload.signature",
        purchaseContextID: nil, clinicID: "clinic-test", expectedContext: api.requestContextID(), isCurrent: { true }, pause: { waits += 1 })
    #expect(result.deliveryConfirmed && waits == 1)
    let requests = await transport.all()
    #expect(requests.count == 2 && requests[0].httpBody == requests[1].httpBody)
}

@Test @MainActor func review131ApplePendingDeliveryHasBoundedRecoveryAndNoFalseConfirmation() async throws {
    let transport = StubTransport { _ in (recoveryAppleReceipt(confirmed: false), 200) }
    let api = try await recoveryAPI(transport)
    let result = try await AppleDeliveryRecovery.reconcile(api: api, signedTransaction: "header.payload.signature",
        purchaseContextID: nil, clinicID: "clinic-test", expectedContext: api.requestContextID(), isCurrent: { true }, pause: {})
    #expect(!result.deliveryConfirmed)
    #expect(await transport.all().count == 4)
}

@Test @MainActor func review131ContextChangeStopsAppleReconciliation() async throws {
    let transport = StubTransport { _ in (recoveryAppleReceipt(confirmed: false), 200) }
    let api = try await recoveryAPI(transport)
    var current = true
    await #expect(throws: APIError.contextChanged) {
        _ = try await AppleDeliveryRecovery.reconcile(api: api, signedTransaction: "header.payload.signature",
            purchaseContextID: nil, clinicID: "clinic-test", expectedContext: api.requestContextID(), isCurrent: { current }, pause: { current = false })
    }
    #expect(await transport.all().count == 1)
}

@Test @MainActor func review131ApprovalWaitsForBusyOperationAndClaimsBeforeReturning() async throws {
    var busy = true
    var pauses = 0
    var claimed = false
    let ready = try await AppleDeliveryRecovery.waitUntilIdle(isBusy: { busy }, isCurrent: { true },
        claim: { busy = true; claimed = true }, pause: { pauses += 1; busy = false })
    #expect(ready && claimed && busy && pauses == 1)
    var obsolete = true
    let discarded = try await AppleDeliveryRecovery.waitUntilIdle(isBusy: { true }, isCurrent: { obsolete },
        claim: { Issue.record("An obsolete account must not claim delivery") }, pause: { obsolete = false })
    #expect(!discarded)
}

@Test @MainActor func review131CancellationWhileWaitingNeverClaimsDelivery() async throws {
    let task = Task { @MainActor in
        var busy = true
        await #expect(throws: CancellationError.self) {
            _ = try await AppleDeliveryRecovery.waitUntilIdle(isBusy: { busy }, isCurrent: { true },
                claim: { Issue.record("Cancelled wait must not claim delivery") }, pause: {
                    busy = false
                    withUnsafeCurrentTask { $0?.cancel() }
                })
        }
    }
    await task.value
}

@Test @MainActor func review131CancellationDuringPropagationStopsFurtherDelivery() async throws {
    let transport = StubTransport { _ in (recoveryAppleReceipt(confirmed: false), 200) }
    let api = try await recoveryAPI(transport)
    let task = Task { @MainActor in
        await #expect(throws: CancellationError.self) {
            _ = try await AppleDeliveryRecovery.reconcile(api: api, signedTransaction: "header.payload.signature",
                purchaseContextID: nil, clinicID: "clinic-test", expectedContext: api.requestContextID(),
                isCurrent: { true }, pause: { withUnsafeCurrentTask { $0?.cancel() } })
        }
    }
    await task.value
    #expect(await transport.all().count == 1)
}

@Test func crossEnvironmentDeletionStoreNeverWritesOrSubmits() async throws {
    let transport = StubTransport { _ in Issue.record("No request across environment boundary"); return ("{}", 500) }
    let pair = try JSONDecoder().decode(TokenPair.self, from: Data(#"{"accessToken":"synthetic","refreshToken":"synthetic","expiraEm":900}"#.utf8))
    let api = APIClient(storage: MemoryStorage(StoredSession(tokens: pair, environment: .sandbox)), transport: transport, environment: .sandbox)
    _ = try await api.restoreSession()
    let store = RecoveryReceiptStore(environment: .production)
    await #expect(throws: APIError.contextChanged) {
        _ = try await deliverAccountDeletion(api: api, store: store, ownerID: "synthetic-owner", intention: recoveryID,
            proof: recoveryProof(), expectedContext: api.requestContextID())
    }
    #expect(store.count == 0)
    #expect(await transport.all().isEmpty)
}

// Regression: the server rejects prepared B because the already accepted request is A.
// A must remain the selected, independently retained tracking credential.
@Test func review10009ConflictMustNotReplaceAcceptedReceipt() async throws {
    let nextID = UUID(uuidString: "22222222-2222-4222-8222-222222222222")!
    let nextToken = "rct_" + nextID.uuidString.lowercased() + "_" + String(repeating: "b", count: 64)
    let nextJSON: [String: Any] = ["prova": String(repeating: "x", count: 48), "finalidade": "solicitar-exclusao",
        "intencao": nextID.uuidString, "expiraEm": "2030-01-01T00:00:00Z",
        "acompanhamento": ["id": nextID.uuidString, "token": nextToken]]
    let nextProof = try JSONDecoder().decode(AccountDeletionProof.self, from: JSONSerialization.data(withJSONObject: nextJSON))
    let store = RecoveryReceiptStore()
    let original = try store.prepare(recoveryProof().acompanhamento!, ownerID: "synthetic-owner", intention: recoveryID).saved
    let transport = StubTransport { _ in ("{\"status\":409,\"recibo\":" + recoveryReceipt + "}", 409) }
    let api = try await recoveryAPI(transport)
    let result = try await deliverAccountDeletion(api: api, store: store, ownerID: "synthetic-owner", intention: nextID,
        proof: nextProof, expectedContext: api.requestContextID())
    #expect(result.saved?.id == original.id)
    #expect(result.saved?.token == original.token)
    #expect(await transport.all().count == 1)
}
