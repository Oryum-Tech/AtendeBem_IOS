import Foundation
import Testing
@testable import AtendeBemCore

@Test func prescriptionReviewIncludesFinalMedicineExactlyOnce() throws {
    let prepared = try #require(ClinicalDocumentInput.prescription([], medicine: " Item A ", dosage: " Uso de teste ", quantity: " 2 "))
    #expect(prepared.count == 1)
    #expect(prepared[0].medicamento == "Item A")
    #expect(prepared[0].posologia == "Uso de teste")
    #expect(prepared[0].quantidade == "2")
    let afterAdding = try #require(ClinicalDocumentInput.prescription(prepared, medicine: "", dosage: " ", quantity: ""))
    #expect(afterAdding.count == 1)
    let combined = try #require(ClinicalDocumentInput.prescription(prepared, medicine: "Item B", dosage: "Outro", quantity: ""))
    #expect(combined.map(\.medicamento) == ["Item A", "Item B"])
    #expect(combined[1].quantidade == nil)
    #expect(prepared.count == 1)
}

@Test func unfinishedMedicineCannotBeDroppedDuringReview() {
    let items = [PrescriptionItem(medicamento: "Item fictício", posologia: "Texto")]
    #expect(ClinicalDocumentInput.prescription([], medicine: " ", dosage: "", quantity: "") == nil)
    #expect(ClinicalDocumentInput.prescription(items, medicine: "Outro", dosage: "", quantity: "") == nil)
    #expect(ClinicalDocumentInput.prescription(items, medicine: "", dosage: "Posologia", quantity: "1") == nil)
    #expect(ClinicalDocumentInput.prescription(items, medicine: "", dosage: "", quantity: "1") == nil)
}

@Test func examReviewIncludesLastEntryAndNeverDropsAnOrphanTUSS() throws {
    let prepared = try #require(ClinicalDocumentInput.exams([], exam: " Exame A ", tuss: " 123 "))
    #expect(prepared.count == 1)
    #expect(prepared[0].descricao == "Exame A")
    #expect(prepared[0].tuss == "123")
    #expect(ClinicalDocumentInput.exams(prepared, exam: "", tuss: "999") == nil)
    #expect(ClinicalDocumentInput.exams([], exam: "", tuss: "") == nil)
    #expect(ClinicalDocumentInput.exams(prepared, exam: "", tuss: " ")?.count == 1)
    let combined = try #require(ClinicalDocumentInput.exams(prepared, exam: "Exame B", tuss: ""))
    #expect(combined.map(\.descricao) == ["Exame A", "Exame B"])
    #expect(combined[1].tuss == nil)
}

@Test func clinicalDocumentUsesOnlyReviewedFieldsAndAuthorizedCID() throws {
    func build(_ kind: String, cid: Bool, title: String = "Título", details: String = "Teste", days: Int = 1) -> CreateMedicalDocument? {
        ClinicalDocumentInput.certificate(patientID: "p", professionalID: "d", type: kind, title: title,
                                          days: days, cid: " Z00 ", cidAuthorized: cid, details: details)
    }
    let certificate = try #require(build("atestado", cid: true))
    #expect(certificate.cid == "Z00")
    #expect(certificate.titulo == nil)
    #expect(certificate.diasAfastamento == 1)
    let withoutCID = try #require(build("atestado", cid: false))
    #expect(withoutCID.cid == nil)
    let attendance = try #require(build("comparecimento", cid: true))
    #expect(attendance.cid == nil)
    #expect(attendance.diasAfastamento == nil)
    #expect(attendance.titulo == nil)
    #expect(build("atestado", cid: true, days: 366) == nil)
    #expect(build("documento", cid: false, title: "  ") == nil)
    #expect(build("documento", cid: false, title: String(repeating: "x", count: 121)) == nil)
    #expect(build("declaracao", cid: false, details: String(repeating: "a", count: 8_001)) == nil)
    #expect(build("declaracao", cid: false, details: " ") == nil)
    #expect(build("desconhecido", cid: false) == nil)
}

@Test func examReviewOnlyForMatchingOrderedContentPatientAndAuthor() throws {
    let body = CreateExamRequest(pacienteId: "p", pacienteNome: "Paciente teste", tipo: "laboratorial",
        itens: [ExamItem(tuss: "123", descricao: "Exame A"), ExamItem(descricao: "Exame B")],
        indicacaoClinica: "Teste", medicoNome: "Profissional teste", medicoCrm: nil)
    let payload = #"{"id":"doc","pacienteId":"p","pacienteNome":"Paciente teste","medicoId":"d","tipo":"laboratorial","itens":[{"tuss":"123","descricao":"Exame A"},{"descricao":"Exame B"}],"indicacaoClinica":"Teste","origem":"solicitada","status":"solicitado","criadoEm":"2026-12-10T10:00:00Z"}"#
    func decode(_ text: String) throws -> ExamRequest { try JSONDecoder().decode(ExamRequest.self, from: Data(text.utf8)) }
    let saved = try ClinicalDocumentInput.verifiedExam(decode(payload), request: body, authorID: "d")
    #expect(saved.serverID == "doc")
    for old in ["Paciente teste", "123", "Exame A", "Exame B", "Teste", "solicitada", "laboratorial", #""p""#, #""d""#] {
        let new = old.hasPrefix("\"") ? #""outro""# : "outro"
        let changed = try decode(payload.replacingOccurrences(of: old, with: new))
        #expect(throws: APIError.invalidResponse) {
            try ClinicalDocumentInput.verifiedExam(changed, request: body, authorID: "d")
        }
    }
}
