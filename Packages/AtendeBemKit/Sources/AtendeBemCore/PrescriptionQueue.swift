import Foundation

/// A dispatch/enqueue is not a delivery receipt. No inference from prescription status.
public enum PrescriptionQueueStage: String, Sendable {
    case review, unsignedUnknown, awaitingSend, dispatched, unknown, historical
    public var label: String {
        switch self {
        case .review: "Rascunho · revisar"
        case .unsignedUnknown: "Assinatura não comprovada"
        case .awaitingSend: "Assinada · envio pendente"
        case .dispatched: "Despacho registrado · entrega não informada"
        case .unknown: "Envio não informado"
        case .historical: "Histórico"
        }
    }
    public var needsAttention: Bool { self == .review || self == .awaitingSend || self == .unsignedUnknown || self == .unknown }
}

extension Prescription {
    public var queueStage: PrescriptionQueueStage {
        if status == "cancelada" || procedencia == "historico_importado" { return .historical }
        if status == "rascunho", assinatura == nil, assinada != true, procedencia == nil || procedencia == "rascunho" { return .review }
        guard assinatura != nil, assinada == true, podeEnviar == true, procedencia == "assinada_no_atendebem" else {
            return .unsignedUnknown
        }
        if let count = enviosCount, count >= 0 {
            if count > 0 { return .dispatched }
            return enviadaEm == nil ? .awaitingSend : .unknown
        }
        return .unknown
    }

    public var canDispatch: Bool { queueStage == .awaitingSend || queueStage == .dispatched }
}

public struct RenewalQueueItem: Decodable, Sendable, Identifiable {
    public let id: String
    public let pacienteId: String
    public let receitaOrigemId: String
    public let pacienteNome: String
    public let medicamentosResumo: String
    public let posologia: String?
    public let status: String
    public let solicitadoEm: String
    public let modelo: String?
    public let modeloRotulo: String?
    public let bloqueio: String?
}

public struct PrescriptionDispatchReceipt: Decodable, Sendable {
    public let status: String
    public let receitaId: String
    public let canais: [String]
    public let enviadaEm: String?
    public let enviosCount: Int
}

public struct PrescriptionQueueService: Sendable {
    public let api: APIClient
    public init(api: APIClient) { self.api = api }

    public func ownPrescriptions(user: User) async throws -> [Prescription] {
        guard user.canPrescribe else { throw APIError.http(403) }
        let context = await api.requestContextID()
        let result: [Prescription] = try await api.get(["receitas"])
        guard await api.requestContextID() == context,
              result.allSatisfy({ !$0.id.isEmpty && !$0.pacienteId.isEmpty && $0.profissionalId == user.id }),
              Set(result.map(\.id)).count == result.count else { throw APIError.invalidResponse }
        return result
    }

    public func renewals(user: User) async throws -> [RenewalQueueItem] {
        guard user.canPrescribe else { throw APIError.http(403) }
        let context = await api.requestContextID()
        let result: [RenewalQueueItem] = try await api.get(["renovacoes"], query: [.init(name: "status", value: "pendente")])
        guard await api.requestContextID() == context,
              result.allSatisfy({ !$0.id.isEmpty && !$0.pacienteId.isEmpty && !$0.receitaOrigemId.isEmpty && $0.status == "pendente" }),
              Set(result.map(\.id)).count == result.count else { throw APIError.invalidResponse }
        return result
    }

    /// Explicit resend is a separate action. Revalidate the ID, author, patient,
    /// signature, contacts and count immediately before any dispatch.
    public func dispatch(_ reviewed: Prescription, patient: Patient, channels: [String], user: User) async throws -> PrescriptionDispatchReceipt {
        guard user.canPrescribe, reviewed.profissionalId == user.id, patient.id == reviewed.pacienteId,
              reviewed.canDispatch, !channels.isEmpty, Set(channels).isSubset(of: ["whatsapp", "email"]) else { throw APIError.http(403) }
        let context = await api.requestContextID()
        let prescriptions: [Prescription] = try await api.get(["receitas"], query: [.init(name: "pacienteId", value: patient.id)])
        let currentPatient: Patient = try await api.get(["pacientes", patient.id])
        guard currentPatient.id == patient.id && currentPatient.nome == patient.nome &&
              currentPatient.telefone == patient.telefone && currentPatient.email == patient.email,
              prescriptions.filter({ $0.id == reviewed.id }).count == 1,
              let current = prescriptions.first(where: { $0.id == reviewed.id }),
              current.pacienteId == patient.id, current.profissionalId == user.id,
              current.signatureMatches(reviewed), current.canDispatch,
              current.enviosCount == reviewed.enviosCount, current.enviadaEm == reviewed.enviadaEm,
              await api.requestContextID() == context else { throw APIError.http(409) }
        if channels.contains("whatsapp"), patient.telefone?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false { throw APIError.http(422) }
        if channels.contains("email"), patient.email?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false { throw APIError.http(422) }
        let result: PrescriptionDispatchReceipt = try await api.post(["receitas", reviewed.id, "enviar"], body: ["canais": channels], expectedContext: context)
        guard result.receitaId == reviewed.id, result.status == "enfileirado",
              result.enviosCount > (reviewed.enviosCount ?? -1),
              Set(result.canais) == Set(channels), await api.requestContextID() == context else { throw APIError.invalidResponse }
        return result
    }
}

private extension Prescription {
    func signatureMatches(_ other: Prescription) -> Bool {
        guard let signature = assinatura, let prior = other.assinatura else { return false }
        return signature == prior
    }
}

/// Arithmetic only for clinician-entered whole units, never a dose recommendation.
public enum PrescriptionQuantity {
    public static func total(unitsPerAdministration: Int, administrationsPerDay: Int, days: Int) -> Int? {
        guard unitsPerAdministration > 0, administrationsPerDay > 0, days > 0 else { return nil }
        let (daily, overflow1) = unitsPerAdministration.multipliedReportingOverflow(by: administrationsPerDay)
        let (total, overflow2) = daily.multipliedReportingOverflow(by: days)
        return overflow1 || overflow2 ? nil : total
    }
}
