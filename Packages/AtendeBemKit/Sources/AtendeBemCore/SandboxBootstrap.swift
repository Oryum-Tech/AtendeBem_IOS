import Foundation

/// Only permits attempting authentication in the isolated test environment.
/// It is neither an account session nor an Apple subscription entitlement.
public struct SandboxAccessGrant: Decodable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    private let ambiente: RuntimeEnvironment
    private let capacidade: String
    private let expiraEm: TimeInterval
    public var description: String { "SandboxAccessGrant(redacted)" }
    public var debugDescription: String { description }

    func header(now: Date = .now) throws -> String {
        let remaining = expiraEm - now.timeIntervalSince1970
        guard ambiente == .sandbox, expiraEm.isFinite, remaining > 0, remaining <= 660,
              capacidade.count <= 2048,
              capacidade.range(of: #"^hmlv1\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]{43}$"#, options: .regularExpression) != nil else {
            throw APIError.sandboxVerificationRequired
        }
        return capacidade
    }
}

/// This client has one compiled origin and never transmits login credentials.
public actor SandboxBootstrapClient {
    private let transport: any HTTPTransport
    public init(transport: any HTTPTransport = URLSessionTransport()) { self.transport = transport }

    public func verifyInstallation(signedAppTransaction: String) async throws -> SandboxAccessGrant {
        guard signedAppTransaction.utf8.count <= 64_000,
              signedAppTransaction.range(of: #"^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil else {
            throw APIError.sandboxVerificationRequired
        }
        struct Evidence: Encodable { let appTransaction: String }
        var request = try APIClient.makeRequest(baseURL: RuntimeEnvironment.sandbox.apiURL,
            path: ["bootstrap", "apple"], method: "POST", body: Evidence(appTransaction: signedAppTransaction))
        request.timeoutInterval = 15
        try Task.checkCancellation()
        let (data, response) = try await transport.send(request)
        guard response.statusCode == 200 else { throw APIError.sandboxVerificationRequired }
        let grant: SandboxAccessGrant
        do { grant = try JSONDecoder().decode(SandboxAccessGrant.self, from: data) }
        catch { throw APIError.invalidResponse }
        _ = try grant.header()
        return grant
    }
}

extension RuntimeEnvironment {
    func authenticationHeaders(path: [String], method: String, grant: SandboxAccessGrant?) throws -> [String: String] {
        guard self == .sandbox, method == "POST" else { return [:] }
        let entry = ["onboarding", "auth/login", "auth/mfa/verificar", "auth/senha/solicitar",
            "auth/social/apple/login", "auth/social/google/login", "auth/social/facebook/login"]
        guard entry.contains(path.joined(separator: "/")) else { return [:] }
        guard let grant else { throw APIError.sandboxVerificationRequired }
        return ["x-sandbox-bootstrap": try grant.header()]
    }
}
