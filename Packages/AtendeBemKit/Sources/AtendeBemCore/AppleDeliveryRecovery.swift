import Foundation

/// Coordinates already approved transactions. It never opens a purchase sheet.
@MainActor
public enum AppleDeliveryRecovery {
    public static func waitUntilIdle(isBusy: () -> Bool, isCurrent: () -> Bool, claim: () -> Void,
        pause: () async throws -> Void = { try await Task.sleep(for: .milliseconds(100)) }) async throws -> Bool {
        while isBusy() {
            guard isCurrent() else { return false }
            try Task.checkCancellation()
            try await pause()
        }
        try Task.checkCancellation()
        guard isCurrent() else { return false }
        claim()
        return true
    }

    /// Finalizes durable delivery before fallible authorization/UI refresh. A
    /// confirmed receipt can still deny access; finishing does not grant access.
    @discardableResult
    public static func finalize(receipt: AppleTransactionReceipt, clinicID: String,
        isCurrent: () async -> Bool, finish: () async -> Void,
        removeIntent: () throws -> Void, refresh: () async throws -> Void) async throws -> Bool {
        try Task.checkCancellation()
        try receipt.validate(clinicID: clinicID)
        guard receipt.deliveryConfirmed else { return false }
        guard await isCurrent() else { throw APIError.contextChanged }
        try Task.checkCancellation()
        await finish()
        try Task.checkCancellation()
        guard await isCurrent() else { throw APIError.contextChanged }
        try Task.checkCancellation()
        try removeIntent()
        try await refresh()
        try Task.checkCancellation()
        guard await isCurrent() else { throw APIError.contextChanged }
        return true
    }

    /// Re-delivers the same signed transaction to the idempotent service while its
    /// identity projection is pending. StoreKit remains unfinished until confirmation.
    public static func reconcile(api: APIClient, signedTransaction: String, purchaseContextID: UUID?,
        clinicID: String, expectedContext: UUID, isCurrent: () -> Bool,
        pause: () async throws -> Void = { try await Task.sleep(for: .seconds(2)) }) async throws -> AppleTransactionReceipt {
        for attempt in 0..<4 {
            guard isCurrent() else { throw APIError.contextChanged }
            try Task.checkCancellation()
            let receipt = try await api.submitAppleTransaction(signedTransaction: signedTransaction,
                purchaseContextID: purchaseContextID, clinicID: clinicID, expectedContext: expectedContext)
            guard isCurrent() else { throw APIError.contextChanged }
            if receipt.deliveryConfirmed || attempt == 3 { return receipt }
            try await pause()
        }
        throw APIError.invalidResponse
    }
}
