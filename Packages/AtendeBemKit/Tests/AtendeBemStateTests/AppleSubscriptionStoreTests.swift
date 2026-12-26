import AtendeBemCore
import Foundation
import StoreKit
import Testing
import SwiftUI
@testable import AtendeBemUI

@MainActor @Test func authorizedAppleSheetsDoNotBlankTheForegroundButAlwaysHideTheBackground() async throws {
    let app = try await subscriptionApp(SubscriptionTransport())
    #expect(app.shouldHideContent(in: .inactive))
    #expect(!app.shouldHideContent(in: .active))
    let completed = await app.withAppleSystemAuthorization {
        #expect(!app.shouldHideContent(in: .inactive))
        #expect(app.shouldHideContent(in: .background))
        return true
    }
    #expect(completed)
    #expect(app.shouldHideContent(in: .inactive))
}

@MainActor @Test func cancelledAppleAuthorizationDoesNotLeaveThePrivacyShieldDisabled() async throws {
    let app = try await subscriptionApp(SubscriptionTransport())
    await #expect(throws: CancellationError.self) {
        try await app.withAppleSystemAuthorization { () async throws -> Bool in
            throw CancellationError()
        }
    }
    #expect(app.shouldHideContent(in: .inactive))
    #expect(app.shouldHideContent(in: .background))
}

@MainActor @Test func changedAccountContextRevokesAnOldApplePresentationPermit() async throws {
    let app = try await subscriptionApp(SubscriptionTransport())
    await app.withAppleSystemAuthorization {
        #expect(!app.shouldHideContent(in: .inactive))
        app.contextID = UUID()
        #expect(app.shouldHideContent(in: .inactive))
        #expect(app.shouldHideContent(in: .background))
    }
}

@MainActor private func isolatedSubscriptionConsent(_ environment: RuntimeEnvironment) -> AIConsentPreferences {
    let defaults = UserDefaults(suiteName: "io.atendebem.tests.subscriptions.\(UUID().uuidString)")!
    return AIConsentPreferences(defaults: defaults, environment: environment)
}

private final class SubscriptionMemoryStorage: SessionStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var value: StoredSession?
    init(_ value: StoredSession? = nil) { self.value = value }
    func load() throws -> StoredSession? { lock.withLock { value } }
    func save(_ session: StoredSession) throws { lock.withLock { value = session } }
    func clear() throws { lock.withLock { value = nil } }
}

private actor SubscriptionProductRequests {
    private(set) var values: [[String]] = []
    func record(_ ids: [String]) { values.append(ids) }
}

private actor SubscriptionResponseGate {
    private var reached = false
    private var released = false
    private var continuation: CheckedContinuation<Void, Never>?
    func pause() async {
        reached = true
        guard !released else { return }
        await withCheckedContinuation { continuation = $0 }
    }
    func waitUntilReached() async throws {
        for _ in 0..<200 {
            if reached { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw APIError.invalidResponse
    }
    func release() {
        released = true
        let pending = continuation
        continuation = nil
        pending?.resume()
    }
}

private actor SubscriptionTransport: HTTPTransport {
    private(set) var paths: [String] = []
    let accessStatus: Int
    let canPurchase: Bool
    let accessGate: SubscriptionResponseGate?
    let supportedCatalog: Bool
    let catalogEnvironment: String
    let catalogStatus: Int
    init(accessStatus: Int = 200, canPurchase: Bool = false, accessGate: SubscriptionResponseGate? = nil, supportedCatalog: Bool = true,
         catalogEnvironment: String = "Production", catalogStatus: Int = 200) {
        self.accessStatus = accessStatus
        self.canPurchase = canPurchase
        self.accessGate = accessGate
        self.supportedCatalog = supportedCatalog
        self.catalogEnvironment = catalogEnvironment
        self.catalogStatus = catalogStatus
    }
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let path = request.url!.path
        paths.append(path)
        let data: Data
        let status: Int
        switch path {
        case "/v1/compras-apple/catalogo":
            data = try subscriptionCatalogData(supported: supportedCatalog, environment: catalogEnvironment)
            status = catalogStatus
        case "/v1/compras-apple/acesso":
            await accessGate?.pause()
            data = try subscriptionAccessData(canPurchase: canPurchase)
            status = accessStatus
        default:
            Issue.record("Unexpected request: \(path)")
            throw APIError.invalidResponse
        }
        return (data, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

private func subscriptionAccessData(canPurchase: Bool) throws -> Data {
    try JSONSerialization.data(withJSONObject: [
        "clinicaId": "subscription-clinic",
        "planoId": "pln_consultorio",
        "provedor": "trial",
        "estadoApple": NSNull(),
        "estadoEfetivo": "trial",
        "acessoAte": NSNull(),
        "versao": 0,
        "propagacao": "confirmada",
        "recursos": [],
        "podeComprar": canPurchase,
        "appAccountToken": "5D3DC2BD-81E4-4711-9267-73276327772E"
    ])
}

private let subscriptionProducts: [(plan: String, product: String)] = [
    ("pln_consultorio", "io.atendebem.medico.monthly"),
    ("pln_clinica", "io.atendebem.clinica.monthly"),
    ("pln_fisio", "io.atendebem.fisioterapia.monthly"),
    ("pln_odonto", "io.atendebem.odontologia.monthly"),
    ("pln_psico", "io.atendebem.psicologia.monthly"),
    ("pln_fono", "io.atendebem.fonoaudiologia.monthly"),
    ("pln_nutri", "io.atendebem.nutricao.monthly")
]

private func subscriptionCatalogData(supported: Bool = true, environment: String = "Production") throws -> Data {
    let entries = supported ? subscriptionProducts : [(plan: "unsupported-plan", product: "unsupported.product")]
    let products = entries.map { pair in
        ["produtoId": pair.product, "planoId": pair.plan, "grupoId": "22469664",
         "periodo": "P1M", "nome": "Plano fictício \(pair.plan)", "recursos": []] as [String: Any]
    }
    return try JSONSerialization.data(withJSONObject: ["ambiente": environment, "produtos": products])
}

@MainActor
private func subscriptionApp(_ transport: SubscriptionTransport) async throws -> AppState {
    let payload = try JSONSerialization.data(withJSONObject: ["clinicaId": "subscription-clinic"])
        .base64EncodedString().replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    let pair = try JSONDecoder().decode(TokenPair.self, from: JSONSerialization.data(withJSONObject: [
        "accessToken": "fixture.\(payload).fixture", "refreshToken": "fixture-refresh", "expiraEm": 900
    ]))
    let api = APIClient(storage: SubscriptionMemoryStorage(StoredSession(tokens: pair)), transport: transport)
    #expect(try await api.restoreSession())
    let app = AppState(api: api, aiConsentFactory: isolatedSubscriptionConsent)
    app.user = try JSONDecoder().decode(User.self, from: Data(#"{"id":"subscription-user","nome":"Pessoa fictícia","email":"subscription@example.invalid","papeis":["gestor"]}"#.utf8))
    app.activeClinicID = "subscription-clinic"
    return app
}


@MainActor @Test
func accessFailureStillRequestsSevenConfiguredStoreKitProducts() async throws {
    let transport = SubscriptionTransport(accessStatus: 404)
    let app = try await subscriptionApp(transport)
    let requests = SubscriptionProductRequests()
    await app.subscriptions.load(app: app, productLoader: { ids in
        await requests.record(ids)
        return []
    })
    #expect(await requests.values == [subscriptionProducts.map { $0.product }])
    #expect(app.subscriptions.access == nil)
    #expect(app.subscriptions.offers.isEmpty)
    #expect(app.subscriptions.notice?.contains("Nenhum plano") == true)
    #expect(app.subscriptions.notice?.contains("conferir o acesso") == true)
}

@MainActor @Test
func freshDeniedAccessReplacesPreviouslyAllowedPurchase() async throws {
    let transport = SubscriptionTransport(canPurchase: false)
    let app = try await subscriptionApp(transport)
    app.subscriptions.access = try JSONDecoder().decode(AppleBillingAccess.self,
        from: subscriptionAccessData(canPurchase: true))
    let result = try await app.subscriptions.revalidateAccess(app: app, uiContext: app.contextID,
        clinic: "subscription-clinic", owner: "subscription-user", requiresPurchasePermission: true)
    #expect(result == nil)
    #expect(app.subscriptions.access?.podeComprar == false)
    #expect(app.subscriptions.notice != nil)
    #expect(await transport.paths == ["/v1/compras-apple/acesso"])
}

@MainActor @Test
func restoreRevalidationDoesNotRequireNewSalePermission() async throws {
    let transport = SubscriptionTransport(canPurchase: false)
    let app = try await subscriptionApp(transport)
    let result = try await app.subscriptions.revalidateAccess(app: app, uiContext: app.contextID,
        clinic: "subscription-clinic", owner: "subscription-user", requiresPurchasePermission: false)
    #expect(result != nil)
    #expect(result?.access.podeComprar == false)
    #expect(await transport.paths == ["/v1/compras-apple/acesso"])
}

@MainActor @Test
func detachedSubscriptionStoreDoesNotLoadFromOldClient() async throws {
    let transport = SubscriptionTransport()
    let app = try await subscriptionApp(transport)
    let detached = AppleSubscriptionStore(api: app.api)
    let requests = SubscriptionProductRequests()
    await detached.load(app: app, productLoader: { ids in
        await requests.record(ids)
        return []
    })
    #expect(await transport.paths.isEmpty)
    #expect(await requests.values.isEmpty)
}

@MainActor @Test
func lateAccessResponseCannotRestorePermissionInChangedContext() async throws {
    let gate = SubscriptionResponseGate()
    let transport = SubscriptionTransport(canPurchase: true, accessGate: gate)
    let app = try await subscriptionApp(transport)
    let originalContext = app.contextID
    let store = app.subscriptions
    let request = Task { @MainActor in
        try await store.revalidateAccess(app: app, uiContext: originalContext,
            clinic: "subscription-clinic", owner: "subscription-user", requiresPurchasePermission: true)
    }
    defer { request.cancel() }
    do {
        try await gate.waitUntilReached()
    } catch {
        await gate.release()
        request.cancel()
        _ = try? await request.value
        throw error
    }
    app.contextID = UUID()
    await gate.release()
    await #expect(throws: APIError.contextChanged) { try await request.value }
    #expect(store.access == nil)
}

@MainActor @Test
func subscriptionStoreRequiresExactTransactionEnvironment() async throws {
    let app = try await subscriptionApp(SubscriptionTransport())
    #expect(!app.subscriptions.matchesEnvironment(.production))
    #expect(!app.subscriptions.matchesEnvironment(.sandbox))
    await app.subscriptions.load(app: app, productLoader: { _ in [] })
    #expect(app.subscriptions.matchesEnvironment(.production))
    #expect(!app.subscriptions.matchesEnvironment(.sandbox))
    #expect(!app.subscriptions.matchesEnvironment(.xcode))

    let demo = try await subscriptionApp(SubscriptionTransport(catalogEnvironment: "Sandbox"))
    #expect(demo.api.environment == .production)
    await demo.subscriptions.load(app: demo, productLoader: { _ in [] })
    #expect(demo.subscriptions.matchesEnvironment(.sandbox))
    #expect(!demo.subscriptions.matchesEnvironment(.production))
    #expect(!demo.subscriptions.matchesEnvironment(.xcode))
    demo.subscriptions.clearPresentation()
    #expect(!demo.subscriptions.matchesEnvironment(.sandbox))
}

@MainActor @Test
func missingCatalogDoesNotAuthorizeAnyTransactionEnvironment() async throws {
    let app = try await subscriptionApp(SubscriptionTransport(catalogStatus: 404))
    await app.subscriptions.load(app: app, productLoader: { _ in
        Issue.record("A missing catalog must not request StoreKit products")
        return []
    })
    #expect(!app.subscriptions.matchesEnvironment(.sandbox))
    #expect(!app.subscriptions.matchesEnvironment(.production))
    #expect(app.subscriptions.access == nil)
}

@MainActor @Test
func subscriptionLoadWithoutClinicExplainsSelectionAndDoesNotRequestProducts() async throws {
    let transport = SubscriptionTransport()
    let app = try await subscriptionApp(transport)
    app.activeClinicID = nil
    let requests = SubscriptionProductRequests()
    await app.subscriptions.load(app: app, productLoader: { ids in
        await requests.record(ids)
        return []
    })
    #expect(await transport.paths.isEmpty)
    #expect(await requests.values.isEmpty)
    #expect(app.subscriptions.notice?.contains("Selecione uma clínica") == true)
    #expect(app.subscriptions.access == nil)
}


@MainActor @Test
func unsupportedCatalogIsNotRequestedFromStoreKitAndExplainsEmptyState() async throws {
    let transport = SubscriptionTransport(supportedCatalog: false)
    let app = try await subscriptionApp(transport)
    let requests = SubscriptionProductRequests()
    await app.subscriptions.load(app: app, productLoader: { ids in
        await requests.record(ids)
        return []
    })
    #expect(await requests.values.isEmpty)
    #expect(app.subscriptions.offers.isEmpty)
    #expect(app.subscriptions.notice?.contains("Nenhum plano") == true)
}
