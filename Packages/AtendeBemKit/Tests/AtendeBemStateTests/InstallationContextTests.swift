import AtendeBemCore
import Foundation
import StoreKit
import Testing
@testable import AtendeBemUI

@MainActor private func isolatedInstallationConsent(_ environment: RuntimeEnvironment) -> AIConsentPreferences {
    let defaults = UserDefaults(suiteName: "io.atendebem.tests.installation.\(UUID().uuidString)")!
    return AIConsentPreferences(defaults: defaults, environment: environment)
}

private struct SelectedInstallation: InstallationContextResolving {
    let value: InstallationContext?
    func resolve() async throws -> InstallationContext {
        guard let value else { throw APIError.sandboxVerificationRequired }
        return value
    }
}
private final class InstallationMemoryStorage: SessionStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var session: StoredSession?
    func load() throws -> StoredSession? { lock.withLock { session } }
    func save(_ value: StoredSession) throws { lock.withLock { session = value } }
    func clear() throws { lock.withLock { session = nil } }
}
private actor InstallationTransport: HTTPTransport {
    private(set) var calls: [URLRequest] = []
    let kind: String
    init(_ kind: String) { self.kind = kind }
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        calls.append(request)
        let response: [String: Any]
        if kind == "bootstrap" {
            #expect(request.url?.path == "/sandbox/v1/bootstrap/apple")
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            response = ["ambiente":"sandbox", "capacidade":"hmlv1.synthetic." + String(repeating:"a",count:43),
                "expiraEm":Date.now.timeIntervalSince1970 + 600]
        } else {
            #expect(request.url?.path == "/sandbox/v1/auth/login")
            #expect(request.value(forHTTPHeaderField: "x-sandbox-bootstrap") != nil)
            response = ["mfaTicket":"synthetic-mfa"]
        }
        return (try JSONSerialization.data(withJSONObject: response), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}

@MainActor @Test func unavailableInstallationCannotOpenLoginOrSendCredentialsThroughRecovery() async throws {
    let transport = InstallationTransport("identity")
    let api = APIClient(storage: InstallationMemoryStorage(), transport: transport)
    let app = AppState(api: api, installationResolver: SelectedInstallation(value: nil), aiConsentFactory: isolatedInstallationConsent, receiptLoader: { _ in nil })
    await app.start()
    guard case .installationUnavailable = app.phase else { Issue.record("Unknown installation must stay unavailable"); return }
    await #expect(throws: APIError.sandboxVerificationRequired) { _ = try await app.login(email:"synthetic@example.invalid", password:"synthetic") }
    await app.loadContext()
    guard case .installationUnavailable = app.phase else { Issue.record("Context retry must not bypass installation"); return }
    #expect(await transport.calls.isEmpty)
}

@MainActor @Test func sandboxSelectionRequiresEvidenceAndNeverRestoresProductionClient() async throws {
    let transport = InstallationTransport("identity")
    let production = APIClient(storage: InstallationMemoryStorage(), transport: transport)
    let app = AppState(api: production,
        installationResolver: SelectedInstallation(value: InstallationContext(environment:.sandbox, signedAppTransaction:nil)),
        aiConsentFactory: isolatedInstallationConsent, receiptLoader: { _ in nil })
    await app.start()
    guard case .installationUnavailable = app.phase else { Issue.record("Missing Sandbox proof must fail closed"); return }
    #expect(await transport.calls.isEmpty)
}

@MainActor @Test func verifiedSandboxSelectsOwnClientsBeforeAllowingAuthentication() async throws {
    let identity = InstallationTransport("identity")
    let bootstrap = InstallationTransport("bootstrap")
    let storage = InstallationMemoryStorage()
    let app = AppState(api: APIClient(storage: InstallationMemoryStorage(), transport: identity),
        installationResolver: SelectedInstallation(value: InstallationContext(environment:.sandbox, signedAppTransaction:"synthetic.installation.proof")),
        sandboxBootstrap: SandboxBootstrapClient(transport: bootstrap),
        clientFactory: { APIClient(storage:storage, transport:identity, environment:$0) }, aiConsentFactory: isolatedInstallationConsent, receiptLoader: { _ in nil })
    await app.start()
    #expect(app.environment == .sandbox)
    #expect(app.api.environment == .sandbox)
    #expect(app.deletionReceiptStorage.environment == .sandbox)
    #expect(app.phase == .signedOut)
    let ticket = try await app.login(email:"synthetic@example.invalid", password:"synthetic")
    #expect(ticket == "synthetic-mfa")
    #expect(await bootstrap.calls.count == 1)
    #expect(await identity.calls.count == 1)
    #expect(InstallationContext(environment:.sandbox, signedAppTransaction:"private-proof").description.contains("private-proof") == false)
}

@MainActor @Test func wrongEnvironmentFactoryCannotInstallProductionClientForSandbox() async {
    let transport = InstallationTransport("identity")
    let app = AppState(api: APIClient(storage: InstallationMemoryStorage(), transport: transport),
        installationResolver: SelectedInstallation(value: InstallationContext(environment:.sandbox, signedAppTransaction:"synthetic.installation.proof")),
        clientFactory: { _ in APIClient(storage:InstallationMemoryStorage(), transport:transport, environment:.production) }, aiConsentFactory: isolatedInstallationConsent, receiptLoader: { _ in nil })
    await app.start()
    guard case .installationUnavailable = app.phase else { Issue.record("Mismatched client must not be installed"); return }
    #expect(await transport.calls.isEmpty)
}


@Test func verifiedDistributedInstallationsUseProductionAccounts() throws {
    let production = try StoreKitInstallationResolver.contextForVerifiedAppTransaction(
        environment: .production, signedAppTransaction: "verified.production.proof")
    #expect(production.environment == .production)
    #expect(production.signedAppTransaction == nil)

    let sandbox = try StoreKitInstallationResolver.contextForVerifiedAppTransaction(
        environment: .sandbox, signedAppTransaction: "verified.sandbox.proof")
    #expect(sandbox.environment == .production)
    #expect(sandbox.signedAppTransaction == nil)
}

@Test func localStoreKitEnvironmentAndMissingSandboxEvidenceAreRejected() {
    #expect(throws: APIError.sandboxVerificationRequired) {
        try StoreKitInstallationResolver.contextForVerifiedAppTransaction(
            environment: .xcode, signedAppTransaction: "local.testing.proof")
    }
    #expect(throws: APIError.sandboxVerificationRequired) {
        try StoreKitInstallationResolver.contextForVerifiedAppTransaction(
            environment: .sandbox, signedAppTransaction: "")
    }
}

#if DEBUG
@Test func defaultDebugResolverCannotAssumeProduction() async {
    await #expect(throws: APIError.sandboxVerificationRequired) {
        try await StoreKitInstallationResolver().resolve()
    }
}
#endif
