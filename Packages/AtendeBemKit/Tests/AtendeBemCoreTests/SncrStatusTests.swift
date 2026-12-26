import Foundation
import Testing
@testable import AtendeBemCore

private let sncrManualStockJSON = #"{"ativo":false,"authUrl":null,"saldo":{"RCE":12},"estoque":[{"tipo":"RCE","livres":12,"usados":3}],"estoqueBaixo":[],"limiteEstoqueBaixo":10}"#

private func sncrAPI(_ transport: StubTransport) async throws -> APIClient {
    let tokens = try JSONDecoder().decode(TokenPair.self, from: Data(#"{"accessToken":"test-access","refreshToken":"test-refresh","expiraEm":900}"#.utf8))
    let api = APIClient(storage: MemoryStorage(StoredSession(tokens: tokens)), transport: transport)
    _ = try await api.restoreSession()
    return api
}

@Suite struct SncrStatusTests {
    @Test func disabledIntegrationCanStillHaveManualStock() throws {
        let status = try JSONDecoder().decode(SncrStatus.self, from: Data(sncrManualStockJSON.utf8))
        #expect(!status.ativo)
        #expect(status.authUrl == nil)
        #expect(status.saldo["RCE"] == 12)
        let stock = try #require(status.estoque?.first)
        #expect(stock.tipo == "RCE")
        #expect(stock.livres == 12)
        #expect(stock.usados == 3)
        #expect(status.estoqueBaixo == [])
        #expect(status.limiteEstoqueBaixo == 10)
    }

    @Test func legacyResponseKeepsDetailedStockUnavailable() throws {
        let body = #"{"ativo":true,"authUrl":"https://example.invalid/synthetic-auth","saldo":{"RCE":12}}"#
        let status = try JSONDecoder().decode(SncrStatus.self, from: Data(body.utf8))
        #expect(status.ativo)
        #expect(status.saldo["RCE"] == 12)
        #expect(status.estoque == nil)
        #expect(status.estoqueBaixo == nil)
        #expect(status.limiteEstoqueBaixo == nil)
    }

    @Test func lowStockIsAnArrayOfIndependentTypeCounts() throws {
        let body = #"{"ativo":false,"authUrl":null,"saldo":{"RCE":4,"FUTURE_TYPE":0},"estoque":[{"tipo":"RCE","livres":4,"usados":2},{"tipo":"FUTURE_TYPE","livres":0,"usados":1}],"estoqueBaixo":[{"tipo":"FUTURE_TYPE","livres":0,"usados":1}],"limiteEstoqueBaixo":10}"#
        let status = try JSONDecoder().decode(SncrStatus.self, from: Data(body.utf8))
        #expect(status.estoque?.count == 2)
        let low = try #require(status.estoqueBaixo)
        #expect(low.count == 1)
        #expect(low.first?.tipo == "FUTURE_TYPE")
        #expect(low.first?.livres == 0)
        #expect(low.first?.usados == 1)
    }

    @Test func openTypesAndBalanceRemainAsReturnedWithoutDoubleCounting() throws {
        let body = #"{"ativo":false,"authUrl":null,"saldo":{"RCE":12,"FUTURE_TYPE":7},"estoque":[{"tipo":"RCE","livres":12,"usados":3},{"tipo":"FUTURE_TYPE","livres":7,"usados":2}],"estoqueBaixo":[{"tipo":"FUTURE_TYPE","livres":7,"usados":2}],"limiteEstoqueBaixo":10}"#
        let status = try JSONDecoder().decode(SncrStatus.self, from: Data(body.utf8))
        #expect(status.saldo == ["RCE": 12, "FUTURE_TYPE": 7])
        #expect(status.estoque?.map(\.tipo) == ["RCE", "FUTURE_TYPE"])
        #expect(status.estoque?.map(\.livres) == [12, 7])
    }

    @Test(arguments: [
        #"{"ativo":false,"authUrl":null,"saldo":{"RCE":-1}}"#,
        #"{"ativo":false,"authUrl":null,"saldo":{"RCE":1.5}}"#,
        #"{"ativo":false,"authUrl":null,"saldo":{},"estoque":[{"tipo":"RCE","livres":-1,"usados":0}]}"#,
        #"{"ativo":false,"authUrl":null,"saldo":{},"estoque":[{"tipo":"RCE","livres":0,"usados":-1}]}"#,
        #"{"ativo":false,"authUrl":null,"saldo":{},"estoqueBaixo":[{"tipo":"RCE","livres":-1,"usados":0}]}"#,
        #"{"ativo":false,"authUrl":null,"saldo":{},"limiteEstoqueBaixo":-1}"#,
        #"{"ativo":false,"authUrl":null,"saldo":{},"estoqueBaixo":true}"#
    ]) func malformedCountsAndBooleanLowStockAreRejected(_ body: String) throws {
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(SncrStatus.self, from: Data(body.utf8))
        }
    }

    @Test func authenticatedReadUsesOnlyTheFixedStatusRoute() async throws {
        let transport = StubTransport { request in
            #expect(request.url?.path == "/v1/receitas/sncr")
            #expect(request.url?.query == nil)
            #expect(request.httpMethod == "GET")
            #expect(request.httpBody == nil)
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-access")
            return (sncrManualStockJSON, 200)
        }
        let api = try await sncrAPI(transport)
        let status = try await api.sncrStatus(expectedContext: api.requestContextID())
        #expect(status.saldo["RCE"] == 12)
        #expect(await transport.all().count == 1)
    }

    @Test func previousContextIsRejectedBeforeAnyRequest() async throws {
        let transport = StubTransport { _ in (sncrManualStockJSON, 200) }
        let api = try await sncrAPI(transport)
        let context = await api.requestContextID()
        try await api.logout()
        await #expect(throws: APIError.contextChanged) {
            try await api.sncrStatus(expectedContext: context)
        }
        #expect(await transport.all().isEmpty)
    }

    @Test func clinicChangeDiscardsThePreviousStockResponse() async throws {
        let gate = ResponseGate()
        let transport = StubTransport { request in
            if request.url?.path == "/v1/auth/trocar-clinica" {
                return (#"{"accessToken":"next-access","refreshToken":"next-refresh","expiraEm":900}"#, 200)
            }
            await gate.suspend()
            return (sncrManualStockJSON, 200)
        }
        let api = try await sncrAPI(transport)
        let context = await api.requestContextID()
        let pending = Task { try await api.sncrStatus(expectedContext: context) }
        try await gate.waitForRequest()
        try await api.switchClinic(id: "clinic-test-next")
        await gate.resume()
        await #expect(throws: APIError.contextChanged) { try await pending.value }
    }

    @Test func readRetainsTheAuthenticatedGETRefreshPolicy() async throws {
        let transport = StubTransport { request in
            if request.url?.path == "/v1/auth/refresh" {
                return (#"{"accessToken":"next-access","refreshToken":"next-refresh","expiraEm":900}"#, 200)
            }
            return request.value(forHTTPHeaderField: "Authorization") == "Bearer test-access"
                ? ("{}", 401) : (sncrManualStockJSON, 200)
        }
        let api = try await sncrAPI(transport)
        let status = try await api.sncrStatus(expectedContext: api.requestContextID())
        #expect(status.saldo["RCE"] == 12)
        #expect(await transport.count("/v1/receitas/sncr") == 2)
        #expect(await transport.count("/v1/auth/refresh") == 1)
    }

    @Test func cancellationDiscardsTheDelayedStockResponse() async throws {
        let gate = ResponseGate()
        let api = try await sncrAPI(StubTransport { _ in
            await gate.suspend()
            return (sncrManualStockJSON, 200)
        })
        let context = await api.requestContextID()
        let pending = Task { try await api.sncrStatus(expectedContext: context) }
        try await gate.waitForRequest()
        pending.cancel()
        await gate.resume()
        await #expect(throws: CancellationError.self) { try await pending.value }
    }
}
