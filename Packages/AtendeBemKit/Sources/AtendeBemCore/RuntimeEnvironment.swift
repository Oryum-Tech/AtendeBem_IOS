import Foundation

/// A transport boundary, never an authorization or subscription grant.
/// Origins are compiled in; no server response or preference may provide a URL.
public enum RuntimeEnvironment: String, Codable, Sendable, CaseIterable {
    case production
    case sandbox

    public var apiURL: URL {
        switch self {
        case .production: URL(string: "https://api.atendebem.io/v1")!
        case .sandbox: URL(string: "https://api.atendebem.io/sandbox/v1")!
        }
    }

    /// Keep the legacy production entry in place; test credentials use another service.
    public func keychainService(_ productionService: String) -> String {
        self == .production ? productionService : productionService + ".sandbox"
    }
}
