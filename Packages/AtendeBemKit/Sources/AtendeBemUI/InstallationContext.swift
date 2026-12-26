import AtendeBemCore
import StoreKit

struct InstallationContext: Sendable, CustomStringConvertible {
    let environment: RuntimeEnvironment
    let signedAppTransaction: String?
    var description: String { "InstallationContext(\(environment.rawValue), redacted)" }
}

protocol InstallationContextResolving: Sendable {
    func resolve() async throws -> InstallationContext
}

struct StoreKitInstallationResolver: InstallationContextResolving {
    func resolve() async throws -> InstallationContext {
        #if DEBUG
        // Development and UI tests must inject their installation context explicitly.
        throw APIError.sandboxVerificationRequired
        #else
        let result = try await AppTransaction.shared
        guard case .verified(let transaction) = result, transaction.bundleID == "io.atendebem.app",
              transaction.revocationDate == nil
        else { throw APIError.sandboxVerificationRequired }
        return try Self.contextForVerifiedAppTransaction(
            environment: transaction.environment, signedAppTransaction: result.jwsRepresentation)
        #endif
    }

    /// Called only after StoreKit has verified this app's acquisition.
    static func contextForVerifiedAppTransaction(environment: AppStore.Environment,
                                                  signedAppTransaction: String) throws -> InstallationContext {
        switch environment {
        case .production:
            return InstallationContext(environment: .production, signedAppTransaction: nil)
        case .sandbox:
            guard !signedAppTransaction.isEmpty else { throw APIError.sandboxVerificationRequired }
            // TestFlight and App Review use the same accounts and service as the
            // released app. Billing selects the allowed transaction environment
            // for the authenticated clinic; an acquisition receipt is not a route.
            return InstallationContext(environment: .production, signedAppTransaction: nil)
        default:
            throw APIError.sandboxVerificationRequired
        }
    }
}
