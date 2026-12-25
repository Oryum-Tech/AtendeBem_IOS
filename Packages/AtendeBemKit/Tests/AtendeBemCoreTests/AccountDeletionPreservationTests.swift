import Foundation
import Testing
@testable import AtendeBemCore

final class TestDeletionKeychain: AccountDeletionKeychain, @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [String: [String: Data]] = [:]
    var failRead = false
    var failAdd = false
    var failUpdate = false
    var failDeleteAccount: String?
    private var deleted: [String] = []
    var deletedAccounts: [String] { lock.withLock { deleted } }
    func records(service: String) throws -> [String: Data] {
        try lock.withLock { if failRead { throw APIError.secureStorage }; return entries[service] ?? [:] }
    }
    func add(service: String, account: String, data: Data) throws {
        try lock.withLock {
            if failAdd || entries[service]?[account] != nil { throw APIError.secureStorage }
            entries[service, default: [:]][account] = data
        }
    }
    func update(service: String, account: String, data: Data) throws {
        try lock.withLock {
            guard !failUpdate, entries[service]?[account] != nil else { throw APIError.secureStorage }
            entries[service]?[account] = data
        }
    }
    func delete(service: String, account: String, matching data: Data) throws {
        try lock.withLock {
            guard failDeleteAccount != account, entries[service]?[account] == data else { throw APIError.secureStorage }
            entries[service]?[account] = nil
            deleted.append(account)
        }
    }
    func seed(service: String, account: String, data: Data) { lock.withLock { entries[service, default: [:]][account] = data } }
}

private let ownerA10009 = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"
private let ownerB10009 = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"
private let idA10009 = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
private let idB10009 = UUID(uuidString: "22222222-2222-4222-8222-222222222222")!
private func token10009(_ id: UUID, suffix: String = "a") -> String { "rct_" + id.uuidString.lowercased() + "_" + String(repeating: suffix, count: 64) }
private func prepared10009(_ id: UUID, suffix: String = "a") throws -> AccountDeletionPreparedReceipt {
    try JSONDecoder().decode(AccountDeletionPreparedReceipt.self, from: JSONSerialization.data(withJSONObject: ["id": id.uuidString, "token": token10009(id, suffix: suffix)]))
}
private func proof10009(_ id: UUID, intention: UUID? = nil) throws -> AccountDeletionProof {
    let body: [String: Any] = ["prova": String(repeating: "x", count: 48), "finalidade": "solicitar-exclusao",
        "intencao": (intention ?? id).uuidString, "expiraEm": "2030-01-01T00:00:00Z",
        "acompanhamento": ["id": id.uuidString, "token": token10009(id)]]
    return try JSONDecoder().decode(AccountDeletionProof.self, from: JSONSerialization.data(withJSONObject: body))
}
private func jsonReceipt10009(_ id: UUID, state: String = "recebida") -> String {
    let cancellable = ["recebida", "verificacao_necessaria"].contains(state)
    return "{\"id\":\"\(id.uuidString)\",\"estado\":\"\(state)\",\"versao\":1,\"solicitadoEm\":\"2026-01-01T00:00:00Z\",\"atualizadoEm\":\"2026-01-01T00:00:00Z\",\"podeCancelar\":\(cancellable),\"mensagem\":\"Conta sintética\",\"retencoes\":[]}"
}
private func api10009(_ transport: StubTransport) async throws -> APIClient {
    let pair = try JSONDecoder().decode(TokenPair.self, from: Data(#"{"accessToken":"synthetic-access","refreshToken":"synthetic-refresh","expiraEm":900}"#.utf8))
    let api = APIClient(storage: MemoryStorage(StoredSession(tokens: pair)), transport: transport)
    _ = try await api.restoreSession()
    return api
}
private func deliver10009(_ api: APIClient, _ store: AccountDeletionReceiptStorage, id: UUID = idB10009,
                          owner: String = ownerA10009) async throws -> AccountDeletionDelivery {
    try await deliverAccountDeletion(api: api, store: store, ownerID: owner, intention: id,
        proof: proof10009(id), expectedContext: api.requestContextID())
}

@Test func review10009StorageKeepsAllReceiptsAcrossRestartAndUsesCompositeIdentity() throws {
    let keychain = TestDeletionKeychain()
    let store = AccountDeletionReceiptStorage(keychain: keychain)
    let a = try store.prepare(prepared10009(idA10009), ownerID: ownerA10009, intention: idA10009).saved
    _ = try store.recordOutcome(a, outcome: .accepted)
    _ = try store.prepare(prepared10009(idB10009), ownerID: ownerB10009, intention: idB10009)
    let restored = try AccountDeletionReceiptStorage(keychain: keychain).all()
    #expect(restored.count == 2)
    #expect(Set(restored.compactMap(\.ownerID)) == [ownerA10009, ownerB10009])
    #expect(restored.first(where: { $0.receiptID == idA10009 })?.outcome == .accepted)
    let sandbox = AccountDeletionReceiptStorage(environment: .sandbox, keychain: keychain)
    let other = try sandbox.prepare(prepared10009(idA10009), ownerID: ownerA10009, intention: idA10009).saved
    #expect(a.id != other.id)
    #expect(try sandbox.all().count == 1)
    #expect(!String(reflecting: a).contains(a.token))
    #expect(!a.description.contains(ownerA10009))
}

@Test func review10009SameReceiptCannotOverwriteTokenOwnerOrIntention() throws {
    let store = AccountDeletionReceiptStorage(keychain: TestDeletionKeychain())
    _ = try store.prepare(prepared10009(idA10009), ownerID: ownerA10009, intention: idA10009)
    #expect(try !store.prepare(prepared10009(idA10009), ownerID: ownerA10009, intention: idA10009).maySubmit)
    for (owner, intention, suffix) in [(ownerB10009, idA10009, "a"), (ownerA10009, idB10009, "a"), (ownerA10009, idA10009, "b")] {
        #expect(throws: AccountDeletionStorageFailure.identityConflict) {
            _ = try store.prepare(prepared10009(idA10009, suffix: suffix), ownerID: owner, intention: intention)
        }
    }
    let saved = try #require(store.all().first)
    #expect(saved.ownerID == ownerA10009 && saved.intention == idA10009)
    #expect(saved.token == token10009(idA10009))
}

@Test func review10009LegacyMigrationIsCopyOnlyDeduplicatedAndFailsClosed() throws {
    let keychain = TestDeletionKeychain()
    let service = "io.atendebem.account-deletion-receipt"
    let legacy = try JSONSerialization.data(withJSONObject: ["id": idA10009.uuidString, "token": token10009(idA10009)])
    keychain.seed(service: service, account: "latest", data: legacy)
    let store = AccountDeletionReceiptStorage(keychain: keychain)
    keychain.failAdd = true
    #expect(throws: APIError.secureStorage) { _ = try store.all() }
    #expect(try keychain.records(service: service)["latest"] == legacy)
    keychain.failAdd = false
    #expect(try store.all().count == 1)
    #expect(try store.all().count == 1)
    #expect(try keychain.records(service: service).count == 2)
    let old = try #require(store.all().first)
    #expect(old.ownerID == nil && old.intention == nil)
    #expect(throws: APIError.invalidResponse) { _ = try store.associateLegacy(old, ownerID: ownerA10009, confirmedReceiptID: idB10009) }
    let associated = try store.associateLegacy(old, ownerID: ownerA10009, confirmedReceiptID: idA10009)
    #expect(associated.ownerID == ownerA10009)
    #expect(try keychain.records(service: service)["latest"] == legacy)
    keychain.seed(service: service, account: "latest", data: try JSONEncoder().encode(AccountDeletionReceiptStorage.Saved(id: idA10009, token: token10009(idA10009, suffix: "b"))))
    #expect(throws: AccountDeletionStorageFailure.identityConflict) { _ = try store.all() }
}

@Test func review10009CapacityAndKeychainFailuresBlockEveryPost() async throws {
    for failure in ["capacity", "add", "read"] {
        let keychain = TestDeletionKeychain()
        let store = AccountDeletionReceiptStorage(keychain: keychain)
        if failure == "capacity" {
            for _ in 0..<32 { let id = UUID(); _ = try store.prepare(prepared10009(id), ownerID: ownerA10009, intention: id) }
        }
        keychain.failAdd = failure == "add"; keychain.failRead = failure == "read"
        let transport = StubTransport { _ in Issue.record("No HTTP request is allowed when reservation failed"); return ("{}", 500) }
        let api = try await api10009(transport)
        await #expect(throws: (any Error).self) { _ = try await deliver10009(api, store) }
        #expect(await transport.all().isEmpty)
        keychain.failRead = false
        if failure == "capacity" { #expect(try store.all().count == 32) }
    }
}

@Test func review10009ConcurrentReservationsNeverExceedLimitOrEvict() async throws {
    let keychain = TestDeletionKeychain()
    let successful = await withTaskGroup(of: Bool.self) { tasks in
        for _ in 0..<40 {
            tasks.addTask {
                let store = AccountDeletionReceiptStorage(keychain: keychain), id = UUID()
                do { return try store.prepare(prepared10009(id), ownerID: ownerA10009, intention: id).maySubmit }
                catch { return false }
            }
        }
        var count = 0
        for await result in tasks { if result { count += 1 } }
        return count
    }
    #expect(successful == 32)
    #expect(try AccountDeletionReceiptStorage(keychain: keychain).all().count == 32)
}

@Test func review10009LostResponseRetainsAAndBAndDoesNotReplayAfterRestart() async throws {
    let keychain = TestDeletionKeychain(), store = AccountDeletionReceiptStorage(keychain: TestDeletionKeychain())
    let persistent = AccountDeletionReceiptStorage(keychain: keychain)
    let a = try persistent.prepare(prepared10009(idA10009), ownerID: ownerA10009, intention: idA10009).saved
    _ = try persistent.recordOutcome(a, outcome: .accepted)
    let transport = StubTransport { request in
        let retainedCount = try persistent.all().count
        #expect(retainedCount == 2)
        #expect(request.httpMethod == "POST" && request.url?.query == nil)
        throw URLError(.networkConnectionLost)
    }
    let api = try await api10009(transport)
    let result = try await deliver10009(api, persistent)
    #expect(result.outcome == .uncertain)
    let restarted = AccountDeletionReceiptStorage(keychain: keychain)
    #expect(try restarted.all().count == 2)
    let repeated = try await deliver10009(api, restarted)
    #expect(repeated.outcome == .uncertain)
    #expect(await transport.all().count == 1)
    #expect(try store.all().isEmpty)
}

@Test func review10009ConflictSelectsOnlyExactOwnedActiveReceipt() async throws {
    for owner in [ownerA10009, ownerB10009] {
        let store = AccountDeletionReceiptStorage(keychain: TestDeletionKeychain())
        _ = try store.prepare(prepared10009(idA10009), ownerID: owner, intention: idA10009)
        let transport = StubTransport { _ in ("{\"status\":409,\"recibo\":" + jsonReceipt10009(idA10009) + "}", 409) }
        let api = try await api10009(transport)
        let result = try await deliver10009(api, store)
        #expect(result.outcome == .conflict)
        #expect(result.saved?.receiptID == (owner == ownerA10009 ? idA10009 : nil))
        #expect(await api.hasSession())
        #expect(try store.all().count == 2)
        #expect(await transport.all().count == 1)
    }
}

@Test func review10009MissingInvalidOrTerminalConflictNeverShowsPreparedBAsExisting() async throws {
    for body in ["{}", "{\"recibo\":{\"id\":\"invalid\"}}", "{\"recibo\":" + jsonReceipt10009(idA10009, state: "concluida") + "}"] {
        let store = AccountDeletionReceiptStorage(keychain: TestDeletionKeychain())
        let transport = StubTransport { _ in (body, 409) }
        let api = try await api10009(transport)
        let result = try await deliver10009(api, store)
        #expect(result.outcome == .conflict && result.saved == nil)
        #expect(await api.hasSession())
        #expect(try store.all().count == 1)
        #expect(await transport.all().count == 1)
    }
}

@Test func review10009LegacyOwnershipRequiresAuthenticatedExactIDAndUnchangedContext() async throws {
    for exact in [true, false] {
        let keychain = TestDeletionKeychain()
        keychain.seed(service: "io.atendebem.account-deletion-receipt", account: "latest", data: try JSONEncoder().encode(AccountDeletionReceiptStorage.Saved(id: idA10009, token: token10009(idA10009))))
        let store = AccountDeletionReceiptStorage(keychain: keychain)
        let transport = StubTransport { request in
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer synthetic-access")
            if request.httpMethod == "POST" { return ("{\"recibo\":" + jsonReceipt10009(idA10009) + "}", 409) }
            return ("{\"recibo\":" + jsonReceipt10009(exact ? idA10009 : idB10009) + "}", 200)
        }
        let api = try await api10009(transport)
        let result = try await deliver10009(api, store)
        #expect(result.saved?.receiptID == (exact ? idA10009 : nil))
        #expect(try store.all().first(where: { $0.receiptID == idA10009 })?.ownerID == (exact ? ownerA10009 : nil))
        #expect(await transport.all().count == 2)
    }
}

@Test func review10009MetadataFailureAfterPostKeepsCredentialAndAcknowledgement() async throws {
    let keychain = TestDeletionKeychain(), store = AccountDeletionReceiptStorage(keychain: TestDeletionKeychain())
    let persistent = AccountDeletionReceiptStorage(keychain: keychain)
    let transport = StubTransport { request in
        let retainedCount = try persistent.all().count
        #expect(retainedCount == 1)
        keychain.failUpdate = true
        return ("{\"recibo\":" + jsonReceipt10009(idB10009) + ",\"reciboToken\":\"" + token10009(idB10009) + "\",\"repetida\":false}", 201)
    }
    let api = try await api10009(transport)
    let result = try await deliver10009(api, persistent)
    #expect(result.outcome == .accepted && result.acknowledged && result.saved != nil)
    #expect(result.detail?.contains("pedido foi recebido") == true)
    #expect(try persistent.all().first?.outcome == .prepared)
    #expect(await transport.all().count == 1)
    #expect(try store.all().isEmpty)
}

@Test func review10009DefinitiveRefusalKeepsAuthenticationAndAllCredentials() async throws {
    for status in [400, 401, 403, 422, 429] {
        let store = AccountDeletionReceiptStorage(keychain: TestDeletionKeychain())
        let transport = StubTransport { _ in ("{}", status) }
        let api = try await api10009(transport)
        let result = try await deliver10009(api, store)
        #expect(result.outcome == .rejected && result.saved == nil)
        #expect(try store.all().first?.outcome == .rejected)
        #expect(await api.hasSession())
        #expect(await transport.all().count == 1)
    }
}

@Test func review10009ConflictTypingIsRestrictedToDeletionPost() async throws {
    let transport = StubTransport { _ in ("{\"status\":409,\"detail\":\"Conflito sintético\",\"recibo\":" + jsonReceipt10009(idA10009) + "}", 409) }
    let api = try await api10009(transport)
    await #expect(throws: APIError.problem(409, "Conflito sintético")) {
        _ = try await api.accountDeletionStatus(expectedContext: api.requestContextID())
    }
    await #expect(throws: APIError.problem(409, "Conflito sintético")) {
        let _: EmptyResponse = try await api.post(["outro", "recurso"])
    }
}

@Test func review10009CancelledAndCompletedReceiptsAreRetainedWithoutEviction() async throws {
    let store = AccountDeletionReceiptStorage(keychain: TestDeletionKeychain())
    for state in ["concluida", "cancelada"] {
        let id = UUID()
        let transport = StubTransport { _ in ("{\"recibo\":" + jsonReceipt10009(id, state: state) + ",\"reciboToken\":\"" + token10009(id) + "\",\"repetida\":false}", 200) }
        let api = try await api10009(transport)
        #expect(try await deliver10009(api, store, id: id).outcome == .accepted)
    }
    #expect(try store.all().count == 2)
}

@Test func review10009InvalidOwnerAndStaleContextCannotReserveOrPost() async throws {
    let store = AccountDeletionReceiptStorage(keychain: TestDeletionKeychain())
    let transport = StubTransport { _ in Issue.record("Invalid context must not send a request"); return ("{}", 500) }
    let api = try await api10009(transport)
    await #expect(throws: APIError.invalidResponse) { _ = try await deliver10009(api, store, owner: "") }
    await #expect(throws: APIError.contextChanged) {
        _ = try await deliverAccountDeletion(api: api, store: store, ownerID: ownerA10009, intention: idB10009,
            proof: proof10009(idB10009), expectedContext: UUID())
    }
    #expect(try store.all().isEmpty)
    #expect(await transport.all().isEmpty)
}

@Test func review10009OneIntentionCannotReserveTwoDifferentCredentials() throws {
    let store = AccountDeletionReceiptStorage(keychain: TestDeletionKeychain())
    _ = try store.prepare(prepared10009(idA10009), ownerID: ownerA10009, intention: idA10009)
    #expect(throws: AccountDeletionStorageFailure.identityConflict) {
        _ = try store.prepare(prepared10009(idB10009), ownerID: ownerA10009, intention: idA10009)
    }
    #expect(try store.all().count == 1)
}

private actor DeletionClient10009 {
    var api: APIClient?
    func install(_ api: APIClient) { self.api = api }
    func logout() async throws { try await api?.logout() }
}

@Test func review10009ContextChangeDuringConflictNeverAssociatesAnOldAccount() async throws {
    for legacy in [false, true] {
        let keychain = TestDeletionKeychain(), holder = DeletionClient10009()
        let store = AccountDeletionReceiptStorage(keychain: keychain)
        if legacy {
            keychain.seed(service: "io.atendebem.account-deletion-receipt", account: "latest", data: try JSONEncoder().encode(AccountDeletionReceiptStorage.Saved(id: idA10009, token: token10009(idA10009))))
        } else {
            _ = try store.prepare(prepared10009(idA10009), ownerID: ownerA10009, intention: idA10009)
        }
        let transport = StubTransport { request in
            if request.httpMethod == "POST" {
                if !legacy { try await holder.logout() }
                return ("{\"recibo\":" + jsonReceipt10009(idA10009) + "}", 409)
            }
            try await holder.logout()
            return ("{\"recibo\":" + jsonReceipt10009(idA10009) + "}", 200)
        }
        let api = try await api10009(transport)
        await holder.install(api)
        let result = try await deliver10009(api, store)
        #expect(result.outcome == .conflict && result.saved == nil)
        if legacy { #expect(try store.all().first(where: { $0.receiptID == idA10009 })?.ownerID == nil) }
        #expect(try store.all().count == 2)
        #expect(await transport.all().filter { $0.httpMethod == "POST" }.count == 1)
    }
}

@Test func review10009ReceiptIDMismatchNeverSendsTrackingCredential() async throws {
    let transport = StubTransport { _ in Issue.record("A token must match the selected receipt UUID"); return ("{}", 200) }
    let api = APIClient(storage: MemoryStorage(), transport: transport)
    await #expect(throws: APIError.invalidResponse) {
        _ = try await api.accountDeletionReceipt(.init(id: idB10009, token: token10009(idA10009)))
    }
    #expect(await transport.all().isEmpty)
}

@Test func review10009InvalidOrOversizedStoredRecordsFailBeforeReservation() async throws {
    for data in [Data(), Data("null".utf8), Data("[]".utf8), Data(repeating: 0, count: 10_000)] {
        let keychain = TestDeletionKeychain()
        keychain.seed(service: "io.atendebem.account-deletion-receipt", account: "latest", data: data)
        let store = AccountDeletionReceiptStorage(keychain: keychain)
        let transport = StubTransport { _ in Issue.record("Corrupt existing credential must fail closed"); return ("{}", 200) }
        let api = try await api10009(transport)
        await #expect(throws: APIError.secureStorage) { _ = try await deliver10009(api, store) }
        #expect(await transport.all().isEmpty)
        #expect(try keychain.records(service: "io.atendebem.account-deletion-receipt")["latest"] == data)
    }
}

@Test func review10009OversizedInventoryFailsWithoutEvictingAnyCredential() throws {
    let keychain = TestDeletionKeychain()
    for index in 0..<10_000 {
        keychain.seed(service: "io.atendebem.account-deletion-receipt", account: "receipt:\(index)", data: Data())
    }
    let store = AccountDeletionReceiptStorage(keychain: keychain)
    #expect(throws: AccountDeletionStorageFailure.capacity) { _ = try store.all() }
    #expect(try keychain.records(service: "io.atendebem.account-deletion-receipt").count == 10_000)
}

@Test func review10009MetadataCannotReplaceAnotherOwnerOrToken() throws {
    let store = AccountDeletionReceiptStorage(keychain: TestDeletionKeychain())
    let saved = try store.prepare(prepared10009(idA10009), ownerID: ownerA10009, intention: idA10009).saved
    for replacement in [
        AccountDeletionReceiptStorage.Saved(id: idA10009, token: token10009(idA10009), ownerID: ownerB10009, intention: idA10009),
        AccountDeletionReceiptStorage.Saved(id: idA10009, token: token10009(idA10009, suffix: "b"), ownerID: ownerA10009, intention: idA10009),
        AccountDeletionReceiptStorage.Saved(id: idA10009, token: token10009(idA10009), ownerID: ownerA10009, intention: idB10009)
    ] {
        #expect(throws: AccountDeletionStorageFailure.identityConflict) { _ = try store.recordOutcome(replacement, outcome: .accepted) }
    }
    #expect(try store.all().first?.id == saved.id)
    #expect(try store.all().first?.outcome == .prepared)
}

@Test func review10009SpecialCharactersInOwnerRemainOpaqueProtectedMetadata() throws {
    let store = AccountDeletionReceiptStorage(keychain: TestDeletionKeychain())
    let opaqueOwner = "titular-ç-🧪-'--"
    let saved = try store.prepare(prepared10009(idA10009), ownerID: opaqueOwner, intention: idA10009).saved
    #expect(try store.all().first?.ownerID == opaqueOwner)
    #expect(!saved.description.contains(opaqueOwner))
    for invalid in ["", " ", "owner\n", String(repeating: "x", count: 129)] {
        #expect(throws: APIError.invalidResponse) { _ = try store.prepare(prepared10009(idB10009), ownerID: invalid, intention: idB10009) }
    }
}

@Test func review10009FullInventoryStillListsUnmigratedLegacyForExplicitManagement() throws {
    let keychain = TestDeletionKeychain(), store = AccountDeletionReceiptStorage(keychain: TestDeletionKeychain())
    let persistent = AccountDeletionReceiptStorage(keychain: keychain)
    for _ in 0..<32 { let id = UUID(); _ = try persistent.prepare(prepared10009(id), ownerID: ownerA10009, intention: id) }
    keychain.seed(service: "io.atendebem.account-deletion-receipt", account: "latest", data: try JSONEncoder().encode(AccountDeletionReceiptStorage.Saved(id: idA10009, token: token10009(idA10009))))
    let inventory = try persistent.all()
    #expect(inventory.count == 33)
    #expect(inventory.contains { $0.receiptID == idA10009 })
    #expect(try keychain.records(service: "io.atendebem.account-deletion-receipt").count == 33)
    #expect(try store.all().isEmpty)
}

@Test func review10009ExplicitRemovalFreesOnePlaceAndAllowsExactlyOneNewPost() async throws {
    let keychain = TestDeletionKeychain(), store = AccountDeletionReceiptStorage(keychain: TestDeletionKeychain())
    let persistent = AccountDeletionReceiptStorage(keychain: keychain)
    for _ in 0..<32 { let id = UUID(); _ = try persistent.prepare(prepared10009(id), ownerID: ownerA10009, intention: id) }
    let selected = try #require(persistent.all().first)
    let before = try keychain.records(service: "io.atendebem.account-deletion-receipt")
    try persistent.removeFromDevice(selected)
    let remaining = try persistent.all()
    #expect(remaining.count == 31 && !remaining.contains { $0.id == selected.id })
    let after = try keychain.records(service: "io.atendebem.account-deletion-receipt")
    for (account, data) in before where account != selected.account { #expect(after[account] == data) }
    let transport = StubTransport { _ in
        let count = try persistent.all().count
        #expect(count == 32)
        return ("{\"recibo\":" + jsonReceipt10009(idB10009) + ",\"reciboToken\":\"" + token10009(idB10009) + "\",\"repetida\":false}", 201)
    }
    let api = try await api10009(transport)
    #expect(try await deliver10009(api, persistent).outcome == .accepted)
    #expect(await transport.all().count == 1)
    #expect(try store.all().isEmpty)
}

@Test func review10009RemovalKeepsOtherIDsEnvironmentsAndUnrelatedLegacyBytes() throws {
    let keychain = TestDeletionKeychain(), production = AccountDeletionReceiptStorage(keychain: TestDeletionKeychain())
    let store = AccountDeletionReceiptStorage(keychain: keychain)
    let sandbox = AccountDeletionReceiptStorage(environment: .sandbox, keychain: keychain)
    let selected = try store.prepare(prepared10009(idB10009), ownerID: ownerB10009, intention: idB10009).saved
    _ = try sandbox.prepare(prepared10009(idB10009), ownerID: ownerB10009, intention: idB10009)
    let legacy = try JSONEncoder().encode(AccountDeletionReceiptStorage.Saved(id: idA10009, token: token10009(idA10009)))
    keychain.seed(service: "io.atendebem.account-deletion-receipt", account: "latest", data: legacy)
    let sandboxBefore = try sandbox.all()
    try store.removeFromDevice(selected)
    #expect(try keychain.records(service: "io.atendebem.account-deletion-receipt")["latest"] == legacy)
    #expect(try store.all().first?.receiptID == idA10009)
    #expect(try sandbox.all().map(\.id) == sandboxBefore.map(\.id))
    #expect(try production.all().isEmpty)
}

@Test func review10009RemovingLegacyAndItsCopyCannotResurrectProtocol() throws {
    let keychain = TestDeletionKeychain()
    let service = "io.atendebem.account-deletion-receipt"
    keychain.seed(service: service, account: "latest", data: try JSONEncoder().encode(AccountDeletionReceiptStorage.Saved(id: idA10009, token: token10009(idA10009))))
    let store = AccountDeletionReceiptStorage(keychain: keychain)
    let selected = try #require(store.all().first)
    #expect(try keychain.records(service: service).count == 2)
    try store.removeFromDevice(selected)
    #expect(keychain.deletedAccounts == ["latest", selected.account])
    #expect(try store.all().isEmpty)
    #expect(try AccountDeletionReceiptStorage(keychain: keychain).all().isEmpty)
    #expect(try keychain.records(service: service).isEmpty)
}

@Test func review10009DeleteFailureNeverReportsSuccessAndRetainsOtherProtocols() throws {
    for failAt in ["latest", "receipt:" + idA10009.uuidString.lowercased()] {
        let keychain = TestDeletionKeychain()
        let service = "io.atendebem.account-deletion-receipt"
        keychain.seed(service: service, account: "latest", data: try JSONEncoder().encode(AccountDeletionReceiptStorage.Saved(id: idA10009, token: token10009(idA10009))))
        let store = AccountDeletionReceiptStorage(keychain: keychain)
        let selected = try #require(store.all().first)
        let other = try store.prepare(prepared10009(idB10009), ownerID: ownerB10009, intention: idB10009).saved
        keychain.failDeleteAccount = failAt
        #expect(throws: APIError.secureStorage) { try store.removeFromDevice(selected) }
        let after = try store.all()
        #expect(after.contains { $0.id == selected.id } && after.contains { $0.id == other.id })
        if failAt == "latest" { #expect(keychain.deletedAccounts.isEmpty) }
        else { #expect(keychain.deletedAccounts == ["latest"]) }
    }
}

@Test func review10009WrongCredentialOwnerOrEnvironmentCannotDeleteAProtocol() throws {
    let keychain = TestDeletionKeychain(), store = AccountDeletionReceiptStorage(keychain: TestDeletionKeychain())
    let persistent = AccountDeletionReceiptStorage(keychain: keychain)
    let saved = try persistent.prepare(prepared10009(idA10009), ownerID: ownerA10009, intention: idA10009).saved
    for replacement in [
        AccountDeletionReceiptStorage.Saved(id: idA10009, token: token10009(idA10009, suffix: "b"), ownerID: ownerA10009, intention: idA10009),
        AccountDeletionReceiptStorage.Saved(id: idA10009, token: token10009(idA10009), ownerID: ownerB10009, intention: idA10009),
        AccountDeletionReceiptStorage.Saved(id: idA10009, token: token10009(idA10009), environment: .sandbox, ownerID: ownerA10009, intention: idA10009),
        AccountDeletionReceiptStorage.Saved(id: idB10009, token: token10009(idB10009), ownerID: ownerA10009, intention: idA10009)
    ] {
        #expect(throws: (any Error).self) { try persistent.removeFromDevice(replacement) }
    }
    #expect(try persistent.all().first?.id == saved.id)
    #expect(keychain.deletedAccounts.isEmpty)
    #expect(try store.all().isEmpty)
}

@Test func review10009FullInventoryCanExplicitlyRemoveUncopiedLegacy() throws {
    let keychain = TestDeletionKeychain(), store = AccountDeletionReceiptStorage(keychain: TestDeletionKeychain())
    let persistent = AccountDeletionReceiptStorage(keychain: keychain)
    for _ in 0..<32 { let id = UUID(); _ = try persistent.prepare(prepared10009(id), ownerID: ownerA10009, intention: id) }
    keychain.seed(service: "io.atendebem.account-deletion-receipt", account: "latest", data: try JSONEncoder().encode(AccountDeletionReceiptStorage.Saved(id: idA10009, token: token10009(idA10009))))
    let selected = try #require(persistent.all().first(where: { $0.receiptID == idA10009 }))
    try persistent.removeFromDevice(selected)
    #expect(try persistent.all().count == 32)
    #expect(try !persistent.all().contains { $0.receiptID == idA10009 })
    #expect(keychain.deletedAccounts == ["latest"])
    #expect(try store.all().isEmpty)
}
