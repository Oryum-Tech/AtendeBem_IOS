import Foundation
import Testing
@testable import AtendeBemCore

func sandboxGrantForTests(seconds: Double = 600, environment: String = "sandbox") throws -> SandboxAccessGrant {
    try JSONDecoder().decode(SandboxAccessGrant.self, from: JSONSerialization.data(withJSONObject: [
        "ambiente": environment, "capacidade": "hmlv1.synthetic." + String(repeating: "a", count: 43),
        "expiraEm": Date.now.timeIntervalSince1970 + seconds,
    ]))
}

@Test func sandboxBootstrapUsesOnlyFixedOriginAndNoCredentialsOrAuthorization() async throws {
    let grant = try JSONSerialization.data(withJSONObject: ["ambiente":"sandbox",
        "capacidade":"hmlv1.synthetic." + String(repeating:"a", count:43), "expiraEm":Date.now.timeIntervalSince1970 + 600])
    let response = String(decoding: grant, as: UTF8.self)
    let transport = StubTransport { request in
        #expect(request.url?.absoluteString == "https://api.atendebem.io/sandbox/v1/bootstrap/apple")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(request.value(forHTTPHeaderField: "x-sandbox-bootstrap") == nil)
        #expect(request.timeoutInterval == 15)
        let body = try JSONDecoder().decode([String:String].self, from: request.httpBody!)
        #expect(body == ["appTransaction":"synthetic.installation.proof"])
        return (response, 200)
    }
    let result = try await SandboxBootstrapClient(transport: transport).verifyInstallation(signedAppTransaction: "synthetic.installation.proof")
    #expect(try result.header().hasPrefix("hmlv1."))
    #expect(!result.description.contains("synthetic"))
}

@Test func invalidInstallationEvidenceNeverReachesNetwork() async throws {
    let transport = StubTransport { _ in Issue.record("No request for malformed evidence"); return ("{}", 500) }
    let client = SandboxBootstrapClient(transport: transport)
    for value in ["", "a.b", "a.b.c.", String(repeating: "a", count: 64_001)] {
        await #expect(throws: APIError.sandboxVerificationRequired) { _ = try await client.verifyInstallation(signedAppTransaction: value) }
    }
    #expect(await transport.all().isEmpty)
}

@Test func bootstrapFailureCannotReturnAnIdentityOrFallBackToProduction() async throws {
    let transport = StubTransport { _ in (#"{"accessToken":"must-not-install","ambiente":"production"}"#, 401) }
    await #expect(throws: APIError.sandboxVerificationRequired) {
        _ = try await SandboxBootstrapClient(transport: transport).verifyInstallation(signedAppTransaction: "synthetic.installation.proof")
    }
    #expect(await transport.all().count == 1)
    #expect(await transport.all().first?.url?.path == "/sandbox/v1/bootstrap/apple")
}

@Test func expiredWrongEnvironmentAndUnboundedGrantsAreRejected() throws {
    for grant in [try sandboxGrantForTests(seconds: -1), try sandboxGrantForTests(seconds: 3600),
        try sandboxGrantForTests(environment: "production")] {
        #expect(throws: APIError.sandboxVerificationRequired) { _ = try grant.header() }
    }
}

@Test func sandboxAuthenticationRequiresCapabilityBeforeTransmittingCredentials() async throws {
    let transport = StubTransport { _ in Issue.record("No credential transport without installation grant"); return ("{}", 500) }
    let api = APIClient(storage: MemoryStorage(), transport: transport, environment: .sandbox)
    await #expect(throws: APIError.sandboxVerificationRequired) { _ = try await api.login(email: "synthetic@example.invalid", password: "private-synthetic") }
    await #expect(throws: APIError.sandboxVerificationRequired) { try await api.requestPasswordReset(email: "synthetic@example.invalid") }
    #expect(await transport.all().isEmpty)
}

@Test func sandboxLoginUsesCapabilityOnlyForAuthenticationNotAsIdentityBearer() async throws {
    let transport = StubTransport { request in
        if request.url?.path == "/sandbox/v1/auth/login" {
            #expect(request.value(forHTTPHeaderField: "x-sandbox-bootstrap")?.hasPrefix("hmlv1.") == true)
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            return (#"{"accessToken":"synthetic-identity","refreshToken":"synthetic-refresh","expiraEm":900}"#, 200)
        }
        #expect(request.value(forHTTPHeaderField: "x-sandbox-bootstrap") == nil)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer synthetic-identity")
        return (#"{"id":"synthetic","nome":"Teste","email":"synthetic@example.invalid","papeis":[]}"#, 200)
    }
    let api = APIClient(storage: MemoryStorage(), transport: transport, environment: .sandbox, sandboxGrant: try sandboxGrantForTests())
    _ = try await api.login(email: "synthetic@example.invalid", password: "private-synthetic")
    let _: User = try await api.get(["me"])
    let production = APIClient(storage: MemoryStorage(), transport: transport)
    await #expect(throws: APIError.invalidConfiguration) { try await production.installSandboxGrant(sandboxGrantForTests()) }
}

@Test func sandboxRegistrationMissingGrantKeepsSingleSubmissionReadyAndDoesNotSend() async throws {
    let transport = StubTransport { _ in Issue.record("No registration without installation grant"); return ("{}", 500) }
    let client = RegistrationClient(transport: transport, environment: .sandbox)
    let value = try RegistrationRequest(clinicName: "Clinica Ficticia", responsibleName: "Pessoa Ficticia", email: "synthetic@example.invalid", password: "Synthetic123", profession: .medico)
    await #expect(throws: APIError.sandboxVerificationRequired) { _ = try await client.register(value) }
    #expect(await client.state == .ready)
    #expect(await transport.all().isEmpty)
}
