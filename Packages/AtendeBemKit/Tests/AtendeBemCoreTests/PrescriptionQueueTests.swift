import Foundation
import Testing
@testable import AtendeBemCore

struct PrescriptionQueueTests {
    private func decode(status: String, provenance: String, signed: Bool, count: Int?, date: String? = nil) throws -> Prescription {
        var fixture: [String: Any] = [
            "id": "rx-synthetic", "pacienteId": "patient-synthetic", "profissionalId": "author-synthetic",
            "tipo": "comum", "itens": [], "status": status, "procedencia": provenance,
            "assinada": signed, "podeEnviar": signed
        ]
        if signed {
            fixture["assinatura"] = ["padrao": "ICP-Brasil", "certificado": "A1",
                "carimboTempo": "2026-12-21T14:00:00-03:00", "validador": "synthetic", "codigoVerificacao": "synthetic"]
        }
        if let count { fixture["enviosCount"] = count }
        if let date { fixture["enviadaEm"] = date }
        return try JSONDecoder().decode(Prescription.self, from: JSONSerialization.data(withJSONObject: fixture))
    }

    @Test func signedIsNotDelivered() throws {
        let rx = try decode(status: "emitida", provenance: "assinada_no_atendebem", signed: true, count: 0)
        #expect(rx.queueStage == .awaitingSend)
        let sent = try decode(status: "emitida", provenance: "assinada_no_atendebem", signed: true, count: 1)
        #expect(sent.queueStage == .dispatched)
        #expect(sent.canDispatch)
        #expect(sent.queueStage.label.contains("entrega não informada"))
    }
    @Test func missingAndConflictingDeliveryEvidenceRemainUnknown() throws {
        let missing = try decode(status: "emitida", provenance: "assinada_no_atendebem", signed: true, count: nil)
        #expect(missing.queueStage == .unknown)
        #expect(!missing.canDispatch)
        let conflict = try decode(status: "emitida", provenance: "assinada_no_atendebem", signed: true, count: 0, date: "2026-12-21T14:00:00-03:00")
        #expect(conflict.queueStage == .unknown)
    }
    @Test func neverDispatchHistoricalOrDraft() throws {
        let legacy = try decode(status: "emitida", provenance: "historico_importado", signed: false, count: 0)
        #expect(legacy.queueStage == .historical)
        #expect(!legacy.canDispatch)
        let draft = try decode(status: "rascunho", provenance: "rascunho", signed: false, count: 0)
        #expect(draft.queueStage == .review)
        #expect(!draft.canDispatch)
    }
    @Test func quantityOnlyMultipliesExplicitValues() {
        #expect(PrescriptionQuantity.total(unitsPerAdministration: 2, administrationsPerDay: 3, days: 5) == 30)
        #expect(PrescriptionQuantity.total(unitsPerAdministration: 0, administrationsPerDay: 3, days: 5) == nil)
        #expect(PrescriptionQuantity.total(unitsPerAdministration: Int.max, administrationsPerDay: 3, days: 5) == nil)
    }
}
