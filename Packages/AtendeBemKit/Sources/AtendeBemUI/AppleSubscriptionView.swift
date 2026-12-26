import SwiftUI
import StoreKit
import AtendeBemCore

@MainActor @Observable
final class AppleSubscriptionStore {
    struct Offer: Identifiable {
        let descriptor: AppleBillingProduct
        let product: Product
        var id: String { product.id }
        var period: String { descriptor.periodo == .month ? "mês" : "ano" }
    }
    enum PurchaseAttemptPhase {
        case preflight, applePurchaseStarted, deliveryConfirmed
    }

    static func purchaseFailureMessage(_ errorMessage: String, phase: PurchaseAttemptPhase) -> String {
        switch phase {
        case .preflight:
            return errorMessage + " Nenhuma nova compra foi iniciada nesta tentativa."
        case .applePurchaseStarted:
            return errorMessage + " Confira ou restaure suas compras. Não inicie outra compra até confirmar o resultado."
        case .deliveryConfirmed:
            return "A compra já foi conferida com o serviço. Não foi possível atualizar o acesso. Não compre novamente. " + errorMessage
        }
    }

    var offers: [Offer] = []
    var access: AppleBillingAccess?
    var busy = false
    var notice: String?
    private let api: APIClient
    private let pendingPurchases: ApplePurchaseStorage
    private var transactionEnvironment: AppleBillingEnvironment?
    init(api: APIClient) {
        self.api = api
        self.pendingPurchases = ApplePurchaseStorage(environment: api.environment)
    }

    func clearPresentation() { offers = []; access = nil; notice = nil; transactionEnvironment = nil }

    private func refreshTransactionEnvironment(app: AppState, uiContext: UUID, clinic: String,
                                               owner: String, context: UUID) async throws {
        let catalog = try await api.appleBillingCatalog(expectedContext: context)
        guard isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner) else {
            throw APIError.contextChanged
        }
        guard api.environment != .sandbox || catalog.ambiente == .sandbox else {
            throw APIError.invalidResponse
        }
        transactionEnvironment = catalog.ambiente
    }

    private func isAttached(to app: AppState) -> Bool {
        app.subscriptions === self && app.api === api && !Task.isCancelled
    }

    private func isCurrent(_ app: AppState, uiContext: UUID, clinic: String, owner: String) -> Bool {
        isAttached(to: app) && app.contextID == uiContext
            && app.activeClinicID == clinic && app.user?.id == owner
    }

    func load(app: AppState, productLoader: @Sendable ([String]) async throws -> [Product] = {
        try await Product.products(for: $0)
    }) async {
        guard isAttached(to: app), !busy else { return }
        guard let clinic = app.activeClinicID, let owner = app.user?.id else {
            clearPresentation()
            notice = "Selecione uma clínica vinculada à sua conta para consultar os planos."
            return
        }
        busy = true
        access = nil
        notice = nil
        transactionEnvironment = nil
        defer { busy = false }
        let uiContext = app.contextID
        do {
            let context = await api.requestContextID()
            guard isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner) else { return }
            async let accessResult = api.appleBillingAccess(clinicID: clinic, expectedContext: context)
            let catalog = try await api.appleBillingCatalog(expectedContext: context)
            let eligible = catalog.produtos.filter {
                NativeClinicalPlans.supportsSale(planID: $0.planoId, productID: $0.produtoId)
            }
            guard isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner) else { return }
            guard api.environment != .sandbox || catalog.ambiente == .sandbox else { throw APIError.invalidResponse }
            transactionEnvironment = catalog.ambiente
            let products = eligible.isEmpty ? [] : try await productLoader(eligible.map(\.produtoId))
            var loadedAccess: AppleBillingAccess?
            var accessNotice: String?
            do {
                loadedAccess = try await accessResult
            } catch {
                accessNotice = "Não foi possível conferir o acesso desta clínica. As compras e a restauração ficam indisponíveis até uma nova conferência."
            }
            guard isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner) else { return }
            access = loadedAccess
            offers = eligible.compactMap { descriptor in
                guard let product = products.first(where: { $0.id == descriptor.produtoId }),
                      product.type == .autoRenewable, let subscription = product.subscription,
                      subscription.subscriptionGroupID == descriptor.grupoId,
                      subscription.subscriptionPeriod.value == 1,
                      (descriptor.periodo == .month && subscription.subscriptionPeriod.unit == .month)
                        || (descriptor.periodo == .year && subscription.subscriptionPeriod.unit == .year) else { return nil }
                return Offer(descriptor: descriptor, product: product)
            }
            let productNotice: String?
            if offers.isEmpty {
                productNotice = "Nenhum plano está disponível na App Store neste momento. Atualize para tentar novamente."
            } else if offers.count != eligible.count {
                productNotice = "Alguns planos ainda não estão disponíveis na App Store. Atualize para tentar novamente."
            } else {
                productNotice = nil
            }
            let notices = [productNotice, accessNotice].compactMap { $0 }
            notice = notices.isEmpty ? nil : notices.joined(separator: "\n\n")
        } catch APIError.http(404) {
            guard isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner) else { return }
            offers = []
            access = nil
            notice = "Os planos por assinatura ainda não estão disponíveis para esta conta neste momento. Tente novamente mais tarde."
        } catch {
            guard isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner) else { return }
            offers = []
            access = nil
            notice = message(for: error)
        }
    }

    /// A fresh server decision is required before starting either purchase or restoration.
    func revalidateAccess(app: AppState, uiContext: UUID, clinic: String, owner: String,
                          requiresPurchasePermission: Bool) async throws -> (context: UUID, access: AppleBillingAccess)? {
        guard isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner) else {
            throw APIError.contextChanged
        }
        access = nil
        let context = await api.requestContextID()
        guard isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner) else {
            throw APIError.contextChanged
        }
        let fresh = try await api.appleBillingAccess(clinicID: clinic, expectedContext: context)
        guard isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner) else {
            throw APIError.contextChanged
        }
        access = fresh
        guard !requiresPurchasePermission || fresh.podeComprar else {
            notice = "Não é possível iniciar uma nova assinatura para esta clínica. Confira o acesso atualizado antes de tentar novamente."
            return nil
        }
        return (context, fresh)
    }

    func buy(_ offer: Offer, app: AppState) async {
        guard isAttached(to: app), NativeClinicalPlans.supportsSale(planID: offer.descriptor.planoId, productID: offer.id),
              !busy, access?.podeComprar == true, let clinic = app.activeClinicID, let owner = app.user?.id else { return }
        busy = true
        defer { busy = false }
        let uiContext = app.contextID
        var phase = PurchaseAttemptPhase.preflight
        do {
            guard let preflight = try await revalidateAccess(app: app, uiContext: uiContext,
                clinic: clinic, owner: owner, requiresPurchasePermission: true) else { return }
            try await refreshTransactionEnvironment(app: app, uiContext: uiContext, clinic: clinic,
                owner: owner, context: preflight.context)
            for await result in StoreKit.Transaction.currentEntitlements {
                guard isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner) else { return }
                guard case .verified(let existing) = result, matchesEnvironment(existing.environment) else { continue }
                if existing.subscriptionGroupID == offer.descriptor.grupoId
                    && (preflight.access.appAccountToken == nil || existing.appAccountToken != preflight.access.appAccountToken) {
                    notice = "Esta conta Apple já tem uma assinatura vinculada a outra conta ou clínica. Restaure o acesso na conta correspondente."
                    return
                }
            }
            guard isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner) else { return }
            let purchase = try await api.prepareApplePurchase(productID: offer.id, idempotencyKey: UUID(),
                clinicID: clinic, expectedContext: preflight.context)
            guard isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner) else { return }
            try pendingPurchases.save(ownerID: owner, purchase: purchase)
            let result = try await app.withAppleSystemAuthorization {
                phase = .applePurchaseStarted
                return try await offer.product.purchase(options: [.appAccountToken(purchase.appAccountToken)])
            }
            guard isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner) else { return }
            switch result {
            case .success(let verification):
                try await deliver(verification, app: app, clinic: clinic, owner: owner,
                    uiContext: uiContext, context: preflight.context, purchaseContext: purchase.contextoId,
                    onDeliveryConfirmed: { phase = .deliveryConfirmed })
            case .pending: notice = "A compra aguarda confirmação da Apple. O acesso será atualizado quando ela for aprovada."
            case .userCancelled:
                try pendingPurchases.remove(purchase.contextoId)
                notice = "Compra cancelada. Nenhuma assinatura foi confirmada nesta ação."
            @unknown default: notice = "Confira suas assinaturas e atualize o acesso antes de tentar novamente."
            }
        } catch {
            guard isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner) else { return }
            notice = Self.purchaseFailureMessage(message(for: error), phase: phase)
        }
    }

    func restore(app: AppState) async {
        guard isAttached(to: app), !busy, access != nil,
              let clinic = app.activeClinicID, let owner = app.user?.id else { return }
        busy = true
        defer { busy = false }
        let uiContext = app.contextID
        do {
            guard let preflight = try await revalidateAccess(app: app, uiContext: uiContext,
                clinic: clinic, owner: owner, requiresPurchasePermission: false) else { return }
            try await refreshTransactionEnvironment(app: app, uiContext: uiContext, clinic: clinic,
                owner: owner, context: preflight.context)
            try await app.withAppleSystemAuthorization { try await AppStore.sync() }
            guard isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner) else { return }
            var found = false
            for await verification in StoreKit.Transaction.currentEntitlements {
                guard isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner) else { return }
                guard case .verified(let transaction) = verification,
                      transaction.productType == .autoRenewable, matchesEnvironment(transaction.environment) else { continue }
                found = true
                try await deliver(verification, app: app, clinic: clinic, owner: owner,
                    uiContext: uiContext, context: preflight.context, purchaseContext: nil)
            }
            if !found { notice = "Nenhuma assinatura ativa foi encontrada para esta conta Apple." }
        } catch {
            guard isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner) else { return }
            notice = message(for: error)
        }
    }

    func observe(app: AppState) async {
        guard isAttached(to: app) else { return }
        for await verification in StoreKit.Transaction.updates {
            guard isAttached(to: app) else { return }
            guard case .verified(let transaction) = verification else { continue }
            guard let clinic = app.activeClinicID, let owner = app.user?.id else { continue }
            let uiContext = app.contextID
            do {
                guard try await AppleDeliveryRecovery.waitUntilIdle(isBusy: { self.busy },
                    isCurrent: { self.isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner) },
                    claim: { self.busy = true }) else { continue }
                defer { busy = false }
                let context = await api.requestContextID()
                guard isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner) else { return }
                try await refreshTransactionEnvironment(app: app, uiContext: uiContext, clinic: clinic,
                    owner: owner, context: context)
                guard matchesEnvironment(transaction.environment) else { continue }
                try await deliver(verification, app: app, clinic: clinic, owner: owner,
                    uiContext: uiContext, context: context, purchaseContext: nil)
            } catch {
                if isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner) {
                    notice = "Uma compra ainda precisa ser reconciliada. Abra Assinatura e toque em Restaurar compras."
                }
            }
        }
    }

    func reconcileUnfinished(app: AppState) async {
        guard isAttached(to: app), let clinic = app.activeClinicID, let owner = app.user?.id else { return }
        let uiContext = app.contextID
        do {
            guard try await AppleDeliveryRecovery.waitUntilIdle(isBusy: { self.busy },
                isCurrent: { self.isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner) },
                claim: { self.busy = true }) else { return }
        } catch { return }
        defer { busy = false }
        do {
            let context = await api.requestContextID()
            try await refreshTransactionEnvironment(app: app, uiContext: uiContext, clinic: clinic,
                owner: owner, context: context)
        } catch { return }
        for await verification in StoreKit.Transaction.unfinished {
            guard isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner) else { return }
            guard case .verified(let transaction) = verification, matchesEnvironment(transaction.environment) else { continue }
            do {
                let context = await api.requestContextID()
                guard isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner) else { return }
                try await deliver(verification, app: app, clinic: clinic, owner: owner,
                    uiContext: uiContext, context: context, purchaseContext: nil)
            } catch {
                if isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner) {
                    notice = "Uma compra aguarda confirmação. Restaure as compras para conferir o acesso."
                }
            }
        }
    }

    func matchesEnvironment(_ environment: AppStore.Environment) -> Bool {
        // The authenticated catalog binds this choice to the selected clinic.
        // The server still verifies the JWS, purchase intent and account token.
        switch transactionEnvironment {
        case .sandbox: environment == .sandbox
        case .production: environment == .production
        case nil: false
        }
    }

    private func deliver(_ result: VerificationResult<StoreKit.Transaction>, app: AppState, clinic: String,
                         owner: String, uiContext: UUID, context: UUID, purchaseContext: UUID?,
                         onDeliveryConfirmed: () -> Void = {}) async throws {
        guard isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner) else { throw APIError.contextChanged }
        guard case .verified(let transaction) = result, transaction.productType == .autoRenewable,
              matchesEnvironment(transaction.environment) else { throw APIError.invalidResponse }
        let retained = try pendingPurchases.find(ownerID: owner, clinicID: clinic, productID: transaction.productID, accountToken: transaction.appAccountToken)
        let intentID = purchaseContext ?? retained?.contextoId
        let receipt = try await AppleDeliveryRecovery.reconcile(api: api, signedTransaction: result.jwsRepresentation,
            purchaseContextID: intentID, clinicID: clinic, expectedContext: context,
            isCurrent: { self.isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner) })
        guard isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner) else { throw APIError.contextChanged }
        guard receipt.deliveryConfirmed else {
            notice = "Compra recebida. Aguardando a confirmação do acesso pelo serviço. Não é necessário comprar novamente."
            return
        }
        onDeliveryConfirmed()
        var didFinish = false
        do {
            try await AppleDeliveryRecovery.finalize(receipt: receipt, clinicID: clinic,
                isCurrent: {
                    guard self.isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner) else { return false }
                    let currentContext = await self.api.requestContextID()
                    return currentContext == context
                        && self.isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner)
                }, finish: {
                    await transaction.finish()
                    didFinish = true
                }, removeIntent: {
                    if let intentID { try self.pendingPurchases.remove(intentID) }
                }, refresh: {
                    try await self.api.renewAuthorization(expectedContext: context)
                    guard self.isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner) else {
                        throw APIError.contextChanged
                    }
                    try await app.refreshBillingContext(expectedContext: context, clinicID: clinic, ownerID: owner)
                })
        } catch {
            guard didFinish else { throw error }
            guard isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner) else { return }
            guard await api.requestContextID() == context else { return }
            guard isCurrent(app, uiContext: uiContext, clinic: clinic, owner: owner) else { return }
            notice = Self.purchaseFailureMessage(message(for: error), phase: .deliveryConfirmed)
            return
        }
        notice = "Compra conferida com o serviço. O acesso da clínica foi atualizado."
        app.purchaseConfirmation = notice
    }
}

struct AppleSubscriptionView: View {
    @Environment(AppState.self) private var app
    var body: some View {
        List {
            Section {
                Text("Mais tempo para cuidar").font(.title2.bold())
                Text("Escolha o plano da sua clínica e gerencie a assinatura pela App Store.")
                LabeledContent("Clínica", value: app.clinicName)
            }
            if app.environment == .sandbox {
                Section {
                    Label("Ambiente de teste da Apple. As compras usam o sandbox.", systemImage: "testtube.2")
                }
            }
            if app.activeClinicID == nil {
                Section {
                    Text("Selecione uma clínica vinculada à sua conta para consultar os planos.")
                    if !app.clinics.isEmpty {
                        NavigationLink("Selecionar clínica") { ClinicsView() }
                    }
                }
            }
            if let notice = app.subscriptions.notice {
                Section { Text(notice).accessibilityIdentifier("subscription.notice") }
            }
            if let access = app.subscriptions.access {
                Section("Seu acesso") {
                    Label(accessDescription(access), systemImage: access.propagacao == .confirmada ? "checkmark.circle" : "clock")
                        .accessibilityIdentifier("subscription.accessState")
                    if let current = app.subscriptions.offers.first(where: { $0.descriptor.planoId == access.planoId }) {
                        LabeledContent("Plano", value: current.descriptor.nome)
                    }
                }
            }
            if let access = app.subscriptions.access, !access.podeComprar, !app.subscriptions.offers.isEmpty {
                Section {
                    Text(purchaseUnavailableReason(access)).accessibilityIdentifier("subscription.purchaseUnavailable")
                }
            }
            ForEach(app.subscriptions.offers) { offer in
                Section {
                    Text(offer.descriptor.nome).font(.headline)
                    Text("\(offer.product.displayPrice) por \(offer.period)").font(.title3.bold())
                    Text(offer.product.description)
                    Button(isCurrentPlan(offer) ? "Plano atual" : "Assinar por \(offer.product.displayPrice)/\(offer.period)") {
                        Task { await app.subscriptions.buy(offer, app: app) }
                    }
                    .disabled(app.subscriptions.busy || app.subscriptions.access?.podeComprar != true || isCurrentPlan(offer))
                    .accessibilityIdentifier("subscription.buy.\(offer.id)")
                }
            }
            Section {
                Button("Restaurar compras") { Task { await app.subscriptions.restore(app: app) } }
                    .disabled(app.subscriptions.busy || app.subscriptions.access == nil || app.activeClinicID == nil).accessibilityIdentifier("subscription.restore")
                Button("Atualizar planos") { Task { await app.subscriptions.load(app: app) } }.disabled(app.subscriptions.busy || app.activeClinicID == nil)
                Link("Gerenciar ou cancelar na Apple", destination: URL(string: "https://apps.apple.com/account/subscriptions")!)
            }
            Section {
                Text("A assinatura renova automaticamente pelo período indicado até ser cancelada. A cobrança é confirmada pela Apple. Você pode gerenciar ou cancelar pelas assinaturas da sua conta Apple.")
                Text("O teste gratuito do cadastro e uma assinatura Apple são condições diferentes. Confira o valor e as condições na confirmação da App Store.")
                Link("Termos de uso", destination: URL(string: "https://www.atendebem.io/legal/termos/")!)
                Link("Política de privacidade", destination: URL(string: "https://www.atendebem.io/legal/privacidade/")!)
            }.font(.footnote)
        }
        .navigationTitle("Assinatura").inlineTitle()
        .overlay { if app.subscriptions.busy && app.subscriptions.offers.isEmpty { ProgressView("Consultando planos…") } }
        .task(id: app.contextID) { await app.subscriptions.load(app: app) }
    }

    private func isCurrentPlan(_ offer: AppleSubscriptionStore.Offer) -> Bool {
        guard let access = app.subscriptions.access else { return false }
        return access.provedor == .appStore && access.planoId == offer.descriptor.planoId
            && access.propagacao == .confirmada && access.estadoEfetivo == .ativa
    }

    private func accessDescription(_ access: AppleBillingAccess) -> String {
        guard access.propagacao == .confirmada else { return "Aguardando confirmação do acesso" }
        switch access.estadoEfetivo {
        case .ativa: return access.provedor == .appStore ? "Assinatura Apple ativa" : "Acesso da clínica ativo"
        case .trial: return "Período de teste da clínica"
        case .inadimplente: return "O acesso da clínica precisa de regularização"
        case .cancelada: return "Assinatura da clínica encerrada"
        }
    }

    /// Explains a disabled purchase button instead of leaving it silently inactive.
    private func purchaseUnavailableReason(_ access: AppleBillingAccess) -> String {
        switch access.provedor {
        case .appStore where access.estadoEfetivo == .ativa:
            "Esta clínica já tem uma assinatura Apple ativa. Use Restaurar compras para reconferir o acesso neste aparelho."
        case .stripe:
            "Esta clínica tem um plano contratado fora da App Store. Nenhuma nova assinatura é necessária neste aparelho."
        default:
            "Novas assinaturas para esta clínica só podem ser contratadas pela conta responsável pela clínica. Confira com o administrador da clínica."
        }
    }
}
