import Foundation
import Testing
@testable import AtendeBemCore

private func finalizationReceipt(received: Bool = true, state: String = "confirmada",
    propagation: String = "confirmada", clinicID: String = "finalization-clinic") throws -> AppleTransactionReceipt {
    let json = """
    {"recebida":\(received),"duplicada":false,"estado":"\(state)","acesso":{
      "clinicaId":"\(clinicID)","planoId":"clinica","provedor":"app_store",
      "estadoApple":"expirada","estadoEfetivo":"cancelada","acessoAte":null,
      "versao":2,"propagacao":"\(propagation)","recursos":[],"podeComprar":true}}
    """
    return try JSONDecoder().decode(AppleTransactionReceipt.self, from: Data(json.utf8))
}

@MainActor @Test func confirmedCancelledDeliveryFinishesBeforeRefresh429() async throws {
    let receipt = try finalizationReceipt()
    var events: [String] = []
    await #expect(throws: APIError.http(429)) {
        try await AppleDeliveryRecovery.finalize(receipt: receipt, clinicID: "finalization-clinic",
            isCurrent: { true }, finish: { events.append("finish") },
            removeIntent: { events.append("remove-intent") },
            refresh: { events.append("refresh"); throw APIError.http(429) })
    }
    #expect(events == ["finish", "remove-intent", "refresh"])
    #expect(events.filter { $0 == "finish" }.count == 1)
    #expect(receipt.acesso.estadoEfetivo == .cancelada)
}

@MainActor @Test func negativeAccessInvalidationCannotPreventConfirmedFinish() async throws {
    let receipt = try finalizationReceipt()
    var current = true
    var events: [String] = []
    await #expect(throws: APIError.contextChanged) {
        try await AppleDeliveryRecovery.finalize(receipt: receipt, clinicID: "finalization-clinic",
            isCurrent: { current }, finish: { events.append("finish") },
            removeIntent: { events.append("remove-intent") }, refresh: {
                events.append("refresh")
                current = false
                throw APIError.contextChanged
            })
    }
    #expect(events == ["finish", "remove-intent", "refresh"])
    #expect(!current)
}

@MainActor @Test(arguments: ["receipt", "projection"])
func pendingDeliveryNeverFinishesOrRefreshes(_ pending: String) async throws {
    let receipt = try finalizationReceipt(state: pending == "receipt" ? "aguardando_confirmacao" : "confirmada",
        propagation: pending == "projection" ? "pendente" : "confirmada")
    var events: [String] = []
    let finalized = try await AppleDeliveryRecovery.finalize(receipt: receipt, clinicID: "finalization-clinic",
        isCurrent: { true }, finish: { events.append("finish") },
        removeIntent: { events.append("remove-intent") }, refresh: { events.append("refresh") })
    #expect(!finalized)
    #expect(events.isEmpty)
}

@MainActor @Test func unreceivedTransactionCannotBeFinalized() async throws {
    let receipt = try finalizationReceipt(received: false)
    var events: [String] = []
    await #expect(throws: APIError.invalidResponse) {
        try await AppleDeliveryRecovery.finalize(receipt: receipt, clinicID: "finalization-clinic",
            isCurrent: { true }, finish: { events.append("finish") },
            removeIntent: { events.append("remove-intent") }, refresh: { events.append("refresh") })
    }
    #expect(events.isEmpty)
}

@MainActor @Test func foreignClinicReceiptCannotBeFinalized() async throws {
    let receipt = try finalizationReceipt(clinicID: "another-clinic")
    var events: [String] = []
    await #expect(throws: APIError.invalidResponse) {
        try await AppleDeliveryRecovery.finalize(receipt: receipt, clinicID: "finalization-clinic",
            isCurrent: { true }, finish: { events.append("finish") },
            removeIntent: { events.append("remove-intent") }, refresh: { events.append("refresh") })
    }
    #expect(events.isEmpty)
}

@MainActor @Test func staleContextCannotFinalizeConfirmedTransaction() async throws {
    let receipt = try finalizationReceipt()
    var events: [String] = []
    await #expect(throws: APIError.contextChanged) {
        try await AppleDeliveryRecovery.finalize(receipt: receipt, clinicID: "finalization-clinic",
            isCurrent: { false }, finish: { events.append("finish") },
            removeIntent: { events.append("remove-intent") }, refresh: { events.append("refresh") })
    }
    #expect(events.isEmpty)
}

@MainActor @Test func cancelledTaskCannotFinalizeConfirmedTransaction() async throws {
    let receipt = try finalizationReceipt()
    var events: [String] = []
    let task = Task { @MainActor in
        try await AppleDeliveryRecovery.finalize(receipt: receipt, clinicID: "finalization-clinic",
            isCurrent: { true }, finish: { events.append("finish") },
            removeIntent: { events.append("remove-intent") }, refresh: { events.append("refresh") })
    }
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
    #expect(events.isEmpty)
}

@MainActor @Test func contextChangeWhileFinishingPreventsForeignCleanupAndRefresh() async throws {
    let receipt = try finalizationReceipt()
    var current = true
    var events: [String] = []
    await #expect(throws: APIError.contextChanged) {
        try await AppleDeliveryRecovery.finalize(receipt: receipt, clinicID: "finalization-clinic",
            isCurrent: { current }, finish: { events.append("finish"); current = false },
            removeIntent: { events.append("remove-intent") }, refresh: { events.append("refresh") })
    }
    #expect(events == ["finish"])
}

@MainActor @Test func intentRemovalFailureDoesNotRepeatFinishOrRefresh() async throws {
    let receipt = try finalizationReceipt()
    var events: [String] = []
    await #expect(throws: APIError.invalidResponse) {
        try await AppleDeliveryRecovery.finalize(receipt: receipt, clinicID: "finalization-clinic",
            isCurrent: { true }, finish: { events.append("finish") }, removeIntent: {
                events.append("remove-intent")
                throw APIError.invalidResponse
            }, refresh: { events.append("refresh") })
    }
    #expect(events == ["finish", "remove-intent"])
}

@MainActor @Test func successfulRefreshCompletesOnlyAfterOneFinishAndIntentRemoval() async throws {
    let receipt = try finalizationReceipt()
    var events: [String] = []
    let finalized = try await AppleDeliveryRecovery.finalize(receipt: receipt, clinicID: "finalization-clinic",
        isCurrent: { true }, finish: { events.append("finish") },
        removeIntent: { events.append("remove-intent") }, refresh: { events.append("refresh") })
    #expect(finalized)
    #expect(events == ["finish", "remove-intent", "refresh"])
    #expect(receipt.acesso.estadoEfetivo == .cancelada)
}

@MainActor @Test func contextChangeDuringRefreshDoesNotReportSuccess() async throws {
    let receipt = try finalizationReceipt()
    var current = true
    var events: [String] = []
    await #expect(throws: APIError.contextChanged) {
        try await AppleDeliveryRecovery.finalize(receipt: receipt, clinicID: "finalization-clinic",
            isCurrent: { current }, finish: { events.append("finish") },
            removeIntent: { events.append("remove-intent") },
            refresh: { events.append("refresh"); current = false })
    }
    #expect(events == ["finish", "remove-intent", "refresh"])
}
