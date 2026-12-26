import Foundation

/// Build the same list for review and submission. An incomplete last row blocks
/// the request even when the other rows are valid.
public enum ClinicalDocumentInput {
    private static func clean(_ text: String) -> String? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    public static func prescription(
        _ saved: [PrescriptionItem], medicine: String, dosage: String, quantity: String,
        concentration: String = "", form: String = "", category: String? = nil
    ) -> [PrescriptionItem]? {
        guard saved.allSatisfy({ clean($0.medicamento) != nil && clean($0.posologia) != nil }) else { return nil }
        let name = clean(medicine), instructions = clean(dosage), amount = clean(quantity)
        if name == nil, instructions == nil, amount == nil { return saved.isEmpty ? nil : saved }
        guard let name, let instructions else { return nil }
        return saved + [PrescriptionItem(medicamento: name, posologia: instructions, quantidade: amount,
                                         concentracao: clean(concentration), formaFarmaceutica: clean(form),
                                         categoriaRegulatoria: category)]
    }

    public static func exams(_ saved: [ExamItem], exam: String, tuss: String) -> [ExamItem]? {
        guard saved.allSatisfy({ clean($0.descricao) != nil }) else { return nil }
        let name = clean(exam), code = clean(tuss)
        if name == nil, code == nil { return saved.isEmpty ? nil : saved }
        guard let name else { return nil }
        return saved + [ExamItem(tuss: code, descricao: name)]
    }

    public static func certificate(
        patientID: String, professionalID: String, type: String, title: String,
        days: Int, cid: String, cidAuthorized: Bool, details: String
    ) -> CreateMedicalDocument? {
        guard ["atestado", "declaracao", "comparecimento", "documento"].contains(type),
              let text = clean(details), text.utf16.count <= 8_000 else { return nil }
        let heading = type == "documento" ? clean(title) : nil
        if type == "documento", heading == nil || (heading?.utf16.count ?? 0) > 120 { return nil }
        if type == "atestado", !(1...365).contains(days) { return nil }
        return CreateMedicalDocument(
            pacienteId: patientID, profissionalId: professionalID, tipo: type, titulo: heading,
            diasAfastamento: type == "atestado" ? days : nil,
            cid: type == "atestado" && cidAuthorized ? clean(cid) : nil, descricao: text
        )
    }

    /// A response for another order cannot authorize delivery of this request.
    public static func verifiedExam(
        _ result: ExamRequest, request: CreateExamRequest, authorID: String
    ) throws -> ClinicalDocumentSnapshot {
        let snapshot = ClinicalDocumentSnapshot(result)
        try snapshot.validate(patientID: request.pacienteId, authorID: authorID)
        guard result.origem == "solicitada", result.pacienteNome == request.pacienteNome,
              result.tipo == request.tipo, result.indicacaoClinica == request.indicacaoClinica,
              !request.itens.isEmpty, result.itens.count == request.itens.count,
              zip(result.itens, request.itens).allSatisfy({
                  $0.0.descricao == $0.1.descricao && $0.0.tuss == $0.1.tuss
              }) else { throw APIError.invalidResponse }
        return snapshot
    }
}
