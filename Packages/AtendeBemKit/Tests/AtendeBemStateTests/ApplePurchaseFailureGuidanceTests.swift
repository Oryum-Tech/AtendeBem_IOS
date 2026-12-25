import Testing
@testable import AtendeBemUI

@MainActor @Test func preflightFailureDoesNotImplyThatANewPurchaseStarted() {
    let notice = AppleSubscriptionStore.purchaseFailureMessage("Há muitas solicitações.", phase: .preflight)
    #expect(notice.contains("Nenhuma nova compra foi iniciada nesta tentativa."))
    #expect(!notice.contains("restaure"))
    #expect(!notice.contains("compra já foi conferida"))
}

@MainActor @Test func unknownApplePurchaseOutcomeRequiresCheckingBeforeAnotherPurchase() {
    let notice = AppleSubscriptionStore.purchaseFailureMessage("Falha de comunicação.", phase: .applePurchaseStarted)
    #expect(notice.contains("Confira ou restaure suas compras"))
    #expect(notice.contains("Não inicie outra compra"))
    #expect(!notice.contains("Nenhuma nova compra foi iniciada"))
}

@MainActor @Test func confirmedDeliveryRefreshFailureNeverEncouragesRepurchase() {
    let notice = AppleSubscriptionStore.purchaseFailureMessage("Há muitas solicitações.", phase: .deliveryConfirmed)
    #expect(notice.contains("A compra já foi conferida com o serviço."))
    #expect(notice.contains("atualizar o acesso"))
    #expect(notice.contains("Não compre novamente."))
    #expect(!notice.contains("restaure"))
    #expect(!notice.contains("Nenhuma nova compra foi iniciada"))
}
