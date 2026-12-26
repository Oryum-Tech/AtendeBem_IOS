import Foundation
import Observation

/// Transient disclosure response; deliberately separate from the stored patient directory model.
public struct PatientCareCPF: Decodable, Sendable {
    public let id: String
    public let cpf: String?

    private enum CodingKeys: String, CodingKey { case id, cpf }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        // The contract requires the key. Null means unavailable, not a missing registration.
        cpf = try values.decode(String?.self, forKey: .cpf)
    }

    public func validate(patientID: String) throws {
        guard !patientID.isEmpty, id == patientID else { throw APIError.invalidResponse }
        if let cpf {
            guard cpf.utf8.count == 11, cpf.utf8.allSatisfy({ (48...57).contains($0) })
            else { throw APIError.invalidResponse }
        }
    }
}

public extension User {
    /// Platform administration alone does not grant clinical disclosure.
    var canRevealPatientCPF: Bool { containsAnyRole(Self.careRoles) }
}

public struct PatientCPFService: Sendable {
    private let api: APIClient
    public init(api: APIClient) { self.api = api }

    public func reveal(patientID: String, user: User, context: UUID) async throws -> PatientCareCPF {
        guard user.canRevealPatientCPF else { throw APIError.http(403) }
        return try await api.patientCareCPF(patientID: patientID, expectedContext: context)
    }
}

/// Owned by one visible patient row. No persistence, automatic loading, polling or clipboard writes.
@MainActor @Observable public final class PatientCPFDisclosure {
    public private(set) var cpf: String?
    public private(set) var failure: (any Error)?
    public private(set) var isLoading = false
    private var didLoad = false
    private var isActive = true
    private var requestID = UUID()
    private let service: PatientCPFService
    private let patientID: String
    private let context: UUID
    private let isContextCurrent: @MainActor () -> Bool

    public init(api: APIClient, patientID: String, context: UUID,
                isContextCurrent: @escaping @MainActor () -> Bool = { true }) {
        service = PatientCPFService(api: api)
        self.patientID = patientID
        self.context = context
        self.isContextCurrent = isContextCurrent
    }

    public var isUnavailable: Bool { didLoad && cpf == nil && failure == nil }

    public var formattedCPF: String? {
        guard let cpf else { return nil }
        let digits = Array(cpf)
        return "\(String(digits[0..<3])).\(String(digits[3..<6])).\(String(digits[6..<9]))-\(String(digits[9..<11]))"
    }

    public func hide() {
        requestID = UUID()
        cpf = nil
        didLoad = false
        failure = nil
        isLoading = false
    }

    /// A row that left its scope cannot disclose again, even if an old button task was queued.
    public func invalidate() {
        isActive = false
        hide()
    }

    public func reveal(user: User) async {
        guard isActive, isContextCurrent() else {
            hide()
            failure = APIError.contextChanged
            return
        }
        guard user.canRevealPatientCPF else {
            hide()
            failure = APIError.http(403)
            return
        }
        guard !isLoading else { return }
        hide()
        let ticket = requestID
        isLoading = true
        do {
            let result = try await service.reveal(patientID: patientID, user: user, context: context)
            guard ticket == requestID else { return }
            guard isActive, !Task.isCancelled, isContextCurrent() else { hide(); return }
            cpf = result.cpf
            didLoad = true
            isLoading = false
        } catch {
            guard ticket == requestID else { return }
            guard isActive, !Task.isCancelled, isContextCurrent() else { hide(); return }
            cpf = nil
            didLoad = false
            failure = error
            isLoading = false
        }
    }
}
