import Foundation
import Testing
@testable import AtendeBemCore

private let deletionID = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
private let deletionJSON = #"{"id":"11111111-1111-4111-8111-111111111111","estado":"recebida","versao":1,"solicitadoEm":"2026-01-01T00:00:00Z","atualizadoEm":"2026-01-01T00:00:00Z","podeCancelar":true,"mensagem":"Pedido recebido","retencoes":[]}"#

@Test func deletionReceiptNeverTurnsReceivedIntoCompleted() throws {
    let result = try JSONDecoder().decode(AccountDeletionReceipt.self, from: Data(deletionJSON.utf8))
    try result.validate(expectedID: deletionID)
    #expect(result.estado == .received)
    #expect(result.estado != .completed)
    #expect(throws: APIError.invalidResponse) { try result.validate(expectedID: UUID()) }
}

@Test func deletionRejectsContradictoryAndUnknownReceiptStates() throws {
    let conflicting = deletionJSON.replacingOccurrences(of: "recebida", with: "concluida")
    let result = try JSONDecoder().decode(AccountDeletionReceipt.self, from: Data(conflicting.utf8))
    #expect(throws: APIError.invalidResponse) { try result.validate() }
    #expect(throws: (any Error).self) {
        _ = try JSONDecoder().decode(AccountDeletionReceipt.self, from: Data(deletionJSON.replacingOccurrences(of: "recebida", with: "unknown").utf8))
    }
}

@Test func deletionProofCannotBeReusedForAnotherIntent() throws {
    let proofJSON = "{\"prova\":\"" + String(repeating: "x", count: 48) + "\",\"finalidade\":\"solicitar-exclusao\",\"intencao\":\"\(deletionID)\",\"expiraEm\":\"2030-01-01T00:00:00Z\"}"
    let proof = try JSONDecoder().decode(AccountDeletionProof.self, from: Data(proofJSON.utf8))
    let fixedTime = Date(timeIntervalSince1970: 1_700_000_000)
    try proof.validate(purpose: .request, intention: deletionID, now: fixedTime)
    #expect(throws: APIError.invalidResponse) { try proof.validate(purpose: .cancel, intention: deletionID, now: fixedTime) }
    #expect(throws: APIError.invalidResponse) { try proof.validate(purpose: .request, intention: UUID(), now: fixedTime) }
    #expect(!proof.description.contains(String(repeating: "x", count: 48)))
}

@Test func deletionReceiptSurvivesRevokedLoginWithoutSendingBearerOrQueryToken() async throws {
    let token = "rct_" + deletionID.uuidString.lowercased() + "_" + String(repeating: "a", count: 64)
    let saved = AccountDeletionReceiptStorage.Saved(id: deletionID, token: token)
    let transport = StubTransport { request in
        #expect(request.url?.path == "/v1/usuarios/me/exclusao/recibo")
        #expect(request.url?.query == nil)
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(request.value(forHTTPHeaderField: "x-deletion-receipt") == token)
        return ("{\"recibo\":" + deletionJSON + "}", 200)
    }
    let api = APIClient(storage: MemoryStorage(), transport: transport)
    let receipt = try await api.accountDeletionReceipt(saved)
    #expect(receipt.id == deletionID)
    #expect(await transport.all().count == 1)
    #expect(!saved.description.contains(token))
}

@Test func deletionInvalidReceiptTokenNeverReachesNetwork() async throws {
    let api = APIClient(storage: MemoryStorage(), transport: StubTransport { _ in Issue.record("Unexpected request"); return ("{}", 200) })
    await #expect(throws: APIError.invalidResponse) {
        _ = try await api.accountDeletionReceipt(.init(id: deletionID, token: "not-a-private-receipt"))
    }
}

@Test func deletionChallengeRequiresExplicitAppleAndMFAPolicy() throws {
    let nonce = String(repeating: "a", count: 64)
    let json = "{\"desafioId\":\"\(deletionID)\",\"nonce\":\"opaque-nonce\",\"nonceApple\":\"\(nonce)\",\"expiraEm\":\"2030-01-01T00:00:00Z\",\"requerApple\":true,\"mfaHabilitado\":true}"
    let challenge = try JSONDecoder().decode(AccountDeletionChallenge.self, from: Data(json.utf8))
    try challenge.validate(now: Date(timeIntervalSince1970: 1_700_000_000))
    #expect(challenge.requerApple && challenge.mfaHabilitado)
    let missingPolicy = json.replacingOccurrences(of: ",\"requerApple\":true", with: "")
    #expect(throws: (any Error).self) {
        _ = try JSONDecoder().decode(AccountDeletionChallenge.self, from: Data(missingPolicy.utf8))
    }
    let wrongNonce = try JSONDecoder().decode(AccountDeletionChallenge.self,
        from: Data(json.replacingOccurrences(of: nonce, with: String(repeating: "z", count: 64)).utf8))
    #expect(throws: APIError.invalidResponse) { try wrongNonce.validate() }
}

@Test func deletionAppleCredentialsAreBoundToOneAuthenticatedNonReplayedProof() async throws {
    let pair = try JSONDecoder().decode(TokenPair.self, from: Data(#"{"accessToken":"test-access","refreshToken":"test-refresh","expiraEm":900}"#.utf8))
    let transport = StubTransport { request in
        #expect(request.url?.path == "/v1/usuarios/me/exclusao/reauth/prova")
        #expect(request.url?.query == nil)
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-access")
        let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: String]
        #expect(body["metodo"] == "social" && body["provedor"] == "apple")
        #expect(body["credencial"] == "test-identity-token" && body["codigoApple"] == "test-authorization-code")
        #expect(body["codigoMfa"] == "123456")
        #expect(body["usuarioId"] == nil && body["clinicaId"] == nil && body["senha"] == nil)
        return ("{}", 401)
    }
    let api = APIClient(storage: MemoryStorage(StoredSession(tokens: pair)), transport: transport)
    _ = try await api.restoreSession()
    let epoch = await api.requestContextID()
    await #expect(throws: APIError.reauthenticationRejected) {
        _ = try await api.deletionAppleProof(challengeID: deletionID, identityToken: "test-identity-token",
            authorizationCode: "test-authorization-code", mfaCode: "123456", purpose: .request,
            intention: deletionID, expectedContext: epoch)
    }
    #expect(await transport.all().count == 1)
    let request = AccountDeletionAppleRequest(desafioId: deletionID, credencial: "test-identity-token",
        codigoApple: "test-authorization-code", codigoMfa: nil)
    #expect(!request.description.contains("test-identity-token"))
    #expect(!request.debugDescription.contains("test-authorization-code"))
}

@Test func accountDeletionUsesCanonicalUUIDsForPasswordAppleAndTracking() throws {
    let identifier = UUID(uuidString: "abcdef12-abcd-4abc-8abc-abcdef123456")!
    func object<T: Encodable>(_ value: T) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as! [String: Any]
    }
    let challenge = try object(AccountDeletionChallengeRequest(finalidade: .request, intencao: identifier))
    let password = try object(AccountDeletionPasswordRequest(desafioId: identifier, senha: "synthetic-password", codigoMfa: nil))
    let apple = try object(AccountDeletionAppleRequest(desafioId: identifier, credencial: "synthetic-credential", codigoApple: "synthetic-code", codigoMfa: nil))
    let deletion = try object(AccountDeletionRequest(intencao: identifier, prova: "synthetic-proof", acompanhamentoId: identifier))
    for (body, key) in [(challenge, "intencao"), (password, "desafioId"), (apple, "desafioId"),
                         (deletion, "intencao"), (deletion, "acompanhamentoId")] {
        #expect(body[key] as? String == "abcdef12-abcd-4abc-8abc-abcdef123456")
    }
    #expect(password["metodo"] as? String == "senha")
    #expect(apple["metodo"] as? String == "social")
    #expect(password["codigoMfa"] == nil)
    #expect(deletion["confirmarExclusao"] as? Bool == true)
}

@Test func rejectedDeletionProofKeepsSessionAndIsNeverReplayed() async throws {
    let pair = try JSONDecoder().decode(TokenPair.self, from: Data(#"{"accessToken":"test-access","refreshToken":"test-refresh","expiraEm":900}"#.utf8))
    let identifier = UUID(uuidString: "abcdef12-abcd-4abc-8abc-abcdef123456")!
    let transport = StubTransport { request in
        #expect(request.url?.path == "/v1/usuarios/me/exclusao/reauth/prova")
        let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: String]
        #expect(body["desafioId"] == identifier.uuidString.lowercased())
        return (#"{"detail":"Não foi possível reautenticar a conta."}"#, 401)
    }
    let api = APIClient(storage: MemoryStorage(StoredSession(tokens: pair)), transport: transport)
    _ = try await api.restoreSession()
    let context = await api.requestContextID()
    await #expect(throws: APIError.reauthenticationRejected) {
        _ = try await api.deletionPasswordProof(challengeID: identifier, password: "synthetic-wrong-password",
            mfaCode: nil, purpose: .request, intention: identifier, expectedContext: context)
    }
    #expect(await transport.all().count == 1)
    #expect(await api.hasSession())
    #expect(await api.requestContextID() == context)
    #expect(APIError.reauthenticationRejected.statusCode == 401)
    #expect(APIError.reauthenticationRejected.localizedDescription.contains("sessão expirou") == false)
}
