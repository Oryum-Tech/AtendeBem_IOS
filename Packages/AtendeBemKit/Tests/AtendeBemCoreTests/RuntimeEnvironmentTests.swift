import Foundation
import Testing
@testable import AtendeBemCore

private func boundaryTokens() throws -> TokenPair {
    try JSONDecoder().decode(TokenPair.self, from: Data(#"{"accessToken":"synthetic-access","refreshToken":"synthetic-refresh","expiraEm":900}"#.utf8))
}

@Test func runtimeOriginsAreClosedAndKeychainNamespacesPreserveProduction() {
    #expect(RuntimeEnvironment.allCases.count == 2)
    #expect(RuntimeEnvironment.production.apiURL.absoluteString == "https://api.atendebem.io/v1")
    #expect(RuntimeEnvironment.sandbox.apiURL.absoluteString == "https://api.atendebem.io/sandbox/v1")
    #expect(RuntimeEnvironment.production.keychainService("legacy") == "legacy")
    #expect(RuntimeEnvironment.sandbox.keychainService("legacy") == "legacy.sandbox")
}

@Test func legacySessionMigratesOnlyToProductionAndUnknownEnvironmentFailsClosed() throws {
    let legacy = #"{"tokens":{"accessToken":"a","refreshToken":"r","expiraEm":900},"savedAt":0}"#
    let value = try JSONDecoder().decode(StoredSession.self, from: Data(legacy.utf8))
    #expect(value.environment == .production)
    let invalid = legacy.dropLast() + #", "environment":"https://untrusted.invalid"}"#
    #expect(throws: (any Error).self) { try JSONDecoder().decode(StoredSession.self, from: Data(invalid.utf8)) }
}

@Test func crossEnvironmentSessionIsRejectedBeforeAnyNetworkOrRefresh() async throws {
    for (stored, selected) in [(RuntimeEnvironment.production, RuntimeEnvironment.sandbox), (.sandbox, .production)] {
        let store = MemoryStorage(StoredSession(tokens: try boundaryTokens(), savedAt: .distantPast, environment: stored))
        let transport = StubTransport { _ in Issue.record("Cross-environment credentials must not reach transport"); return ("{}", 500) }
        let api = APIClient(storage: store, transport: transport, environment: selected)
        await #expect(throws: APIError.contextChanged) { _ = try await api.restoreSession() }
        #expect(await api.hasSession() == false)
        #expect(await transport.all().isEmpty)
        #expect(try store.load()?.environment == stored)
    }
}

@Test func sandboxLoginStaysInSandboxAndSavesEnvironment() async throws {
    let store = MemoryStorage()
    let transport = StubTransport { request in
        #expect(request.url?.host == "api.atendebem.io")
        #expect(request.url?.path.hasPrefix("/sandbox/v1/") == true)
        return (#"{"accessToken":"new","refreshToken":"new-refresh","expiraEm":900}"#, 200)
    }
    let api = APIClient(storage: store, transport: transport, environment: .sandbox, sandboxGrant: try sandboxGrantForTests())
    _ = try await api.login(email: "synthetic@example.invalid", password: "synthetic")
    #expect(try store.load()?.environment == .sandbox)
    #expect(await transport.all().map(\.url?.path) == ["/sandbox/v1/auth/login"])
}

@Test func sandboxFailureNeverFallsBackToProduction() async throws {
    let transport = StubTransport { _ in throw URLError(.cannotConnectToHost) }
    let api = APIClient(storage: MemoryStorage(), transport: transport, environment: .sandbox, sandboxGrant: try sandboxGrantForTests())
    await #expect(throws: URLError.self) { _ = try await api.login(email: "synthetic@example.invalid", password: "synthetic") }
    let calls = await transport.all()
    #expect(calls.count == 1)
    #expect(calls.first?.url?.path == "/sandbox/v1/auth/login")
}

@Test func deletionReceiptRemembersOriginAfterRestartAndRejectsWrongClient() async throws {
    let id = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
    let token = "rct_11111111-1111-4111-8111-111111111111_" + String(repeating: "a", count: 64)
    let original = AccountDeletionReceiptStorage.Saved(id: id, token: token, environment: .sandbox)
    let restored = try JSONDecoder().decode(AccountDeletionReceiptStorage.Saved.self, from: JSONEncoder().encode(original))
    #expect(restored.environment == .sandbox)
    #expect(!restored.description.contains(token))
    let transport = StubTransport { _ in Issue.record("Private receipt must not reach another environment"); return ("{}", 500) }
    let production = APIClient(storage: MemoryStorage(), transport: transport)
    await #expect(throws: APIError.contextChanged) { _ = try await production.accountDeletionReceipt(restored) }
    #expect(await transport.all().isEmpty)
    let old = try JSONSerialization.data(withJSONObject: ["id":id.uuidString,"token":token])
    #expect(try JSONDecoder().decode(AccountDeletionReceiptStorage.Saved.self, from: old).environment == .production)
}

@Test func sandboxExpiredSessionRefreshesOnlyAtItsOwnOrigin() async throws {
    let store = MemoryStorage(StoredSession(tokens: try boundaryTokens(), savedAt: .distantPast, environment: .sandbox))
    let transport = StubTransport { request in
        #expect(request.url?.path.hasPrefix("/sandbox/v1/") == true)
        if request.url?.path == "/sandbox/v1/auth/refresh" {
            return (#"{"accessToken":"rotated","refreshToken":"rotated-refresh","expiraEm":900}"#, 200)
        }
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer rotated")
        return (#"{"id":"synthetic","nome":"Teste","email":"synthetic@example.invalid","papeis":[]}"#, 200)
    }
    let api = APIClient(storage: store, transport: transport, environment: .sandbox)
    _ = try await api.restoreSession()
    let _: User = try await api.get(["me"])
    #expect(await transport.all().map(\.url?.path) == ["/sandbox/v1/auth/refresh", "/sandbox/v1/me"])
    #expect(try store.load()?.environment == .sandbox)
}
