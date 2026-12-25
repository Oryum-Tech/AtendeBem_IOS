import Foundation
import Testing
@testable import AtendeBemCore

@Test func suspendedSocialReadsAndWritesFailBeforeAuthenticationInBothEnvironments() async throws {
    for environment in RuntimeEnvironment.allCases {
        let tokens = TokenPair(accessToken: "expired-fixture", refreshToken: "private-fixture", expiraEm: 0)
        let storage = MemoryStorage(StoredSession(tokens: tokens, savedAt: .distantPast, environment: environment))
        let transport = StubTransport { _ in
            Issue.record("Suspended modules must not authenticate, refresh, read, or mutate")
            return ("{}", 500)
        }
        let api = APIClient(storage: storage, transport: transport, environment: environment)
        for root in ["comunidade", "equipe"] {
            await #expect(throws: APIError.featureUnavailable) {
                let _: EmptyResponse = try await api.get([root, "conversas"])
            }
            await #expect(throws: APIError.featureUnavailable) {
                let _: EmptyResponse = try await api.post([root, "conversas"], body: ["texto": "fixture"])
            }
            await #expect(throws: APIError.featureUnavailable) {
                let _: EmptyResponse = try await api.delete([root, "fixture"])
            }
        }
        #expect(await transport.all().isEmpty)
        #expect(try storage.load()?.tokens.refreshToken == "private-fixture")
    }
}

@Test func supportedConversationAndUserRoutesRemainAvailableInBothEnvironments() async throws {
    for environment in RuntimeEnvironment.allCases {
        let tokens = TokenPair(accessToken: "fixture-access", refreshToken: "fixture-refresh", expiraEm: 900)
        let transport = StubTransport { request in
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture-access")
            return ("{}", 200)
        }
        let api = APIClient(storage: MemoryStorage(StoredSession(tokens: tokens, environment: environment)),
                            transport: transport, environment: environment)
        _ = try await api.restoreSession()
        let _: EmptyResponse = try await api.get(["usuarios"])
        let _: EmptyResponse = try await api.get(["conversas", "lari-fixture"])
        #expect(await transport.all().count == 2)
    }
}
