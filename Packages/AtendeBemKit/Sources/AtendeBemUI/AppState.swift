import AtendeBemCore
import Foundation
import Observation
import SwiftUI

@MainActor @Observable
final class AppState {
    enum Phase: Equatable {
        case loading, signedOut, ready, accountOnly, subscriptionRequired, changePassword, recoverableError(String), installationUnavailable(String)
    }

    private(set) var api: APIClient
    private(set) var subscriptions: AppleSubscriptionStore
    private(set) var aiConsent: AIConsentPreferences
    private(set) var registration: RegistrationClient
    let consultations = ConsultationSessionStore()
    let lariTasks = LARITaskSessionStore()
    private(set) var deletionReceiptStorage: AccountDeletionReceiptStorage
    private let installationResolver: (any InstallationContextResolving)?
    private let sandboxBootstrap: SandboxBootstrapClient
    private let clientFactory: @Sendable (RuntimeEnvironment) -> APIClient
    private let aiConsentFactory: @MainActor (RuntimeEnvironment) -> AIConsentPreferences
    private let receiptLoader: @Sendable (RuntimeEnvironment) throws -> AccountDeletionReceiptStorage.Saved?
    private var installation: InstallationContext?
    private var installationResolved: Bool
    var deletionReceipt: AccountDeletionReceiptStorage.Saved?
    var deletionReceiptDetail: String?
    var phase: Phase = .loading
    var user: User?
    var clinics: [Clinic] = []
    var activeClinicID: String?
    var accessUpdatedAt: Date?
    var recentChartIDs: [String] = []
    var contextID = UUID() {
        didSet { if oldValue != contextID { recentChartIDs.removeAll(); consultations.invalidateAll(); lariTasks.invalidateAll() } }
    }
    private var operationID = UUID()
    private var appleAuthorizations: [UUID: UUID] = [:]
    var purchaseConfirmation: String?

    init(api: APIClient? = nil, installationResolver: (any InstallationContextResolving)? = nil,
         sandboxBootstrap: SandboxBootstrapClient = SandboxBootstrapClient(),
         clientFactory: @escaping @Sendable (RuntimeEnvironment) -> APIClient = { APIClient(environment: $0) },
         aiConsentFactory: @escaping @MainActor (RuntimeEnvironment) -> AIConsentPreferences = { AIConsentPreferences(environment: $0) },
         receiptLoader: @escaping @Sendable (RuntimeEnvironment) throws -> AccountDeletionReceiptStorage.Saved? = {
             let receipts = try AccountDeletionReceiptStorage(environment: $0).all()
             return receipts.count == 1 ? receipts.first : nil
         }) {
        let client = api ?? APIClient()
        self.api = client
        self.subscriptions = AppleSubscriptionStore(api: client)
        self.aiConsent = aiConsentFactory(client.environment)
        self.registration = RegistrationClient(environment: client.environment)
        self.deletionReceiptStorage = AccountDeletionReceiptStorage(environment: client.environment)
        self.installationResolver = installationResolver ?? (api == nil ? StoreKitInstallationResolver() : nil)
        self.installationResolved = api != nil && installationResolver == nil
        self.sandboxBootstrap = sandboxBootstrap
        self.clientFactory = clientFactory
        self.aiConsentFactory = aiConsentFactory
        self.receiptLoader = receiptLoader
    }

    var environment: RuntimeEnvironment { api.environment }

    func shouldHideContent(in scenePhase: ScenePhase) -> Bool {
        scenePhase == .background || (scenePhase == .inactive && !appleAuthorizations.values.contains(contextID))
    }

    func withAppleSystemAuthorization<Value: Sendable>(
        _ operation: @MainActor () async throws -> Value
    ) async rethrows -> Value {
        let permit = UUID()
        appleAuthorizations[permit] = contextID
        defer { appleAuthorizations.removeValue(forKey: permit) }
        return try await operation()
    }

    /// Recheck authorization without destroying the purchase screen when the
    /// person, clinic and roles remain the same. Changed access still resets it.
    func refreshBillingContext(expectedContext: UUID, clinicID: String, ownerID: String) async throws {
        let uiContext = contextID
        let operation = operationID
        let client = api
        guard activeClinicID == clinicID, user?.id == ownerID else { throw APIError.contextChanged }
        async let access = client.appleBillingAccess(clinicID: clinicID, expectedContext: expectedContext)
        async let profile: User = client.get(["me"])
        async let memberships: [Clinic] = client.get(["clinicas-do-usuario"])
        let (freshAccess, freshProfile, freshMemberships) = try await (access, profile, memberships)
        guard operationID == operation, contextID == uiContext, api === client,
              activeClinicID == clinicID, user?.id == ownerID,
              await client.requestContextID() == expectedContext else { throw APIError.contextChanged }
        guard freshProfile.id == ownerID, freshMemberships.contains(where: { $0.id == clinicID }) else {
            throw APIError.invalidResponse
        }
        guard Set(freshProfile.papeis) == Set(user?.papeis ?? []),
              [BillingAccessState.ativa, .trial].contains(freshAccess.estadoEfetivo), freshAccess.propagacao == .confirmada else {
            await loadContext()
            throw APIError.contextChanged
        }
        user = freshProfile
        clinics = freshMemberships
        subscriptions.access = freshAccess
        accessUpdatedAt = .now
        if phase == .subscriptionRequired { phase = .ready }
    }

    func prepareSandboxAuthentication() async throws {
        guard installationResolved else { throw APIError.sandboxVerificationRequired }
        guard api.environment == .sandbox else { return }
        guard let evidence = installation?.signedAppTransaction else { throw APIError.sandboxVerificationRequired }
        let uiContext = contextID
        let client = api
        let registration = registration
        let grant = try await sandboxBootstrap.verifyInstallation(signedAppTransaction: evidence)
        try Task.checkCancellation()
        guard contextID == uiContext, api === client else { throw APIError.contextChanged }
        try await client.installSandboxGrant(grant)
        try await registration.installSandboxGrant(grant)
    }

    func requestPasswordReset(email: String) async throws {
        try await prepareSandboxAuthentication()
        try await api.requestPasswordReset(email: email)
    }

    var clinicName: String { clinics.first { $0.id == activeClinicID }?.nome ?? "Clínica ativa" }

    func consultationSession(patient: Patient) async -> ConsultationSessionStore.Entry? {
        guard phase == .ready, let user, user.canReadClinicalData, let clinicID = activeClinicID else { return nil }
        let uiContext = contextID
        let apiContext = await api.requestContextID()
        guard contextID == uiContext, phase == .ready else { return nil }
        let key = ConsultationSessionStore.Key(uiContext: uiContext, apiContext: apiContext,
            clinicID: clinicID, authorID: user.id, patientID: patient.id)
        return consultations.session(key: key, patientName: patient.nome) {
            ConsultationWorkflow(api: api, context: apiContext, patientID: patient.id, authorID: user.id,
                canWrite: user.canWriteClinicalDraft, isContextValid: { [weak self] in
                    self?.contextID == uiContext && self?.phase == .ready && self?.user?.canReadClinicalData == true
                })
        }
    }

    func start() async {
        let operation = UUID()
        operationID = operation
        phase = .loading
        do {
            if !installationResolved {
                guard let installationResolver else { throw APIError.invalidConfiguration }
                let resolved = try await installationResolver.resolve()
                try Task.checkCancellation()
                guard operationID == operation else { return }
                if resolved.environment == .sandbox && resolved.signedAppTransaction == nil {
                    throw APIError.sandboxVerificationRequired
                }
                installation = resolved
                let client = clientFactory(resolved.environment)
                guard client.environment == resolved.environment else { throw APIError.invalidConfiguration }
                api = client
                subscriptions = AppleSubscriptionStore(api: client)
                registration = RegistrationClient(environment: resolved.environment)
                deletionReceiptStorage = AccountDeletionReceiptStorage(environment: resolved.environment)
                aiConsent = aiConsentFactory(resolved.environment)
                contextID = UUID()
                installationResolved = true
            }
            let restored = try await api.restoreSession()
            guard operationID == operation else { return }
            guard restored else {
                deletionReceipt = try receiptLoader(environment)
                phase = .signedOut
                return
            }
            await loadContext()
            if phase == .signedOut { deletionReceipt = try receiptLoader(environment) }
        } catch {
            guard operationID == operation else { return }
            phase = installationResolved ? .recoverableError(message(for: error)) : .installationUnavailable(message(for: error))
        }
    }

    func login(email: String, password: String) async throws -> String? {
        try await prepareSandboxAuthentication()
        let result = try await api.login(email: email, password: password)
        switch result {
        case .mfa(let ticket): return ticket
        case .authenticated: await loadContext(); return nil
        }
    }

    func verifyMFA(ticket: String, code: String) async throws {
        try await prepareSandboxAuthentication()
        try await api.verifyMFA(ticket: ticket, code: code)
        await loadContext()
    }

    func loadContext() async {
        guard installationResolved else { phase = .installationUnavailable("Verifique a instalação antes de entrar."); return }
        let operation = UUID()
        operationID = operation
        phase = .loading
        contextID = UUID()
        user = nil
        clinics = []
        activeClinicID = nil
        accessUpdatedAt = nil
        subscriptions.clearPresentation()
        do {
            let requestContext = await api.requestContextID()
            let account: OwnAccount
            do {
                account = try await api.ownAccount()
            } catch APIError.http(404) {
                // The consolidated account route is not deployed on this service yet.
                // Fall back to the legacy profile and membership routes so the person
                // can still open the clinic; billing gating is skipped below in that case.
                let profile: User = try await api.get(["me"])
                let memberships: [Clinic] = try await api.get(["clinicas-do-usuario"])
                let clinicID = await api.activeClinicID()
                guard operationID == operation else { return }
                guard await api.requestContextID() == requestContext else { throw APIError.contextChanged }
                user = profile
                clinics = memberships
                accessUpdatedAt = .now
                guard let clinicID, memberships.contains(where: { $0.id == clinicID }) else {
                    phase = .accountOnly
                    return
                }
                activeClinicID = clinicID
                phase = profile.deveTrocarSenha == true ? .changePassword : .ready
                return
            }
            guard operationID == operation else { return }
            let selectedClinic = await api.activeClinicID()
            user = account.profile(clinicID: selectedClinic)
            clinics = account.clinicas.map(\.clinic)
            guard let selectedClinic, clinics.contains(where: { $0.id == selectedClinic }) else {
                accessUpdatedAt = .now
                phase = .accountOnly
                return
            }
            activeClinicID = selectedClinic
            // The billing projection gates the clinical area only when the service
            // publishes it. A 404 means the billing route is not deployed on this
            // service yet; the account keeps its server-authorized access and the
            // subscription screen reports that plans are unavailable for now.
            let access: AppleBillingAccess?
            do {
                access = try await api.appleBillingAccess(clinicID: selectedClinic, expectedContext: requestContext)
            } catch APIError.http(404) {
                access = nil
            }
            guard operationID == operation else { return }
            subscriptions.access = access
            if let access, ![BillingAccessState.ativa, .trial].contains(access.estadoEfetivo) || access.propagacao != .confirmada {
                accessUpdatedAt = .now
                phase = .subscriptionRequired
                return
            }
            let profile: User = try await api.get(["me"])
            let memberships: [Clinic] = try await api.get(["clinicas-do-usuario"])
            let clinicID = await api.activeClinicID()
            guard operationID == operation else { return }
            guard await api.requestContextID() == requestContext else { throw APIError.contextChanged }
            guard let clinicID, memberships.contains(where: { $0.id == clinicID }) else { throw APIError.invalidResponse }
            user = profile
            clinics = memberships
            activeClinicID = clinicID
            accessUpdatedAt = .now
            phase = profile.deveTrocarSenha == true ? .changePassword : .ready
        } catch {
            guard operationID == operation else { return }
            if await api.hasSession() { phase = .recoverableError(message(for: error)) }
            else { phase = .signedOut }
        }
    }

    func switchClinic(_ clinic: Clinic) async {
        guard [.ready, .accountOnly, .subscriptionRequired].contains(phase), clinic.id != activeClinicID, clinics.contains(where: { $0.id == clinic.id }) else { return }
        let operation = UUID()
        operationID = operation
        purchaseConfirmation = nil
        contextID = UUID()
        user = nil
        clinics = []
        activeClinicID = nil
        accessUpdatedAt = nil
        phase = .loading
        do {
            try await api.switchClinic(id: clinic.id)
            guard operationID == operation else { return }
            await loadContext()
        } catch {
            guard operationID == operation else { return }
            phase = .recoverableError(message(for: error))
        }
    }

    func signOut() async {
        operationID = UUID()
        purchaseConfirmation = nil
        contextID = UUID()
        user = nil
        clinics = []
        activeClinicID = nil
        accessUpdatedAt = nil
        subscriptions.clearPresentation()
        do { try await api.logout(); phase = installationResolved ? .signedOut : .installationUnavailable("Verifique a instalação antes de entrar.") }
        catch { phase = .recoverableError(message(for: error)) }
    }

    func checkSession(after error: Error) async {
        let hasSession = await api.hasSession()
        if error as? APIError == .sessionExpired || !hasSession {
            await signOut()
        }
    }
}

func message(for error: Error) -> String {
    if let api = error as? APIError { return api.localizedDescription }
    if let receipt = error as? AccountDeletionStorageFailure { return receipt.localizedDescription }
    if let network = error as? URLError {
        switch network.code {
        case .notConnectedToInternet, .networkConnectionLost:
            return "Sem conexão. Seus dados serão atualizados quando a conexão voltar."
        case .timedOut: return "A conexão demorou mais que o esperado. Tente novamente."
        default: return "Não foi possível conectar ao AtendeBem. Tente novamente."
        }
    }
    return "Não foi possível concluir. Tente novamente."
}

@MainActor @Observable
final class RemoteResource<Value: Sendable> {
    var value: Value?
    var isLoading = false
    var error: String?
    var updatedAt: Date?
    private var requestID = UUID()

    func clear() {
        requestID = UUID()
        value = nil
        updatedAt = nil
        error = nil
        isLoading = false
    }

    func load(reset: Bool = false, app: AppState,
              fetch: @MainActor () async throws -> Value) async {
        let ticket = UUID()
        let context = app.contextID
        requestID = ticket
        if reset { value = nil; updatedAt = nil }
        isLoading = true
        error = nil
        do {
            let result = try await fetch()
            try Task.checkCancellation()
            guard requestID == ticket, app.contextID == context else { return }
            value = result
            updatedAt = .now
        } catch is CancellationError {
            // A search/date change cancels the previous request without presenting an error.
        } catch {
            guard requestID == ticket, app.contextID == context else { return }
            if Task.isCancelled {
                isLoading = false
                return
            }
            self.error = message(for: error)
            if let api = error as? APIError,
               [.http(401), .http(403), .http(404), .sessionExpired, .contextChanged].contains(api) {
                value = nil
                updatedAt = nil
            }
            await app.checkSession(after: error)
        }
        if requestID == ticket { isLoading = false }
    }
}
