import Testing
import Foundation
import AtendeBemCore
@testable import AtendeBemUI

@Test func draftScopeIsolation() {
    let accounts = [["prod","a","b","cd"],["prod","a","bc","d"],["test","a","b","cd"],["prod","a","b","d"],["prod","a","x","cd"],["prod","x","b","cd"]]
    #expect(Set(accounts.map { LocalPrescription.account($0[0],$0[1],$0[2],$0[3]) }).count == accounts.count)
}
@Test func draftRestoresNoClinicalDecision() throws {
    let sample = LocalPrescription(type:"comum",items:[PrescriptionItem(medicamento:"Fictício",posologia:"Teste",quantidade:"1 caixa")],medicine:"Rascunho",dosage:"",quantity:"",guidance:"Exemplo")
    let data = try JSONEncoder().encode(sample)
    let restored = try JSONDecoder().decode(LocalPrescription.self,from:data)
    #expect(restored.items.first?.quantidade == "1 caixa")
    #expect(restored.medicine == "Rascunho")
    #expect(!restored.empty)
    let object = try #require(JSONSerialization.jsonObject(with:data) as? [String:Any])
    #expect(Set(object.keys) == ["type","items","medicine","dosage","quantity","guidance","saved"])
}

@MainActor @Test func bareQuantityCannotProceed() {
    #expect(PrescriptionForm.concentrationOnly("100mg"))
    #expect(PrescriptionForm.concentrationOnly("1 mg/mL"))
    #expect(!PrescriptionForm.concentrationOnly("Exemplo de instrução fictícia"))
    #expect(!PrescriptionForm.hasUnit("2"))
    #expect(PrescriptionForm.hasUnit("2 caixas"))
}
@Test func requireDispatchEvidence() throws {
    let raw: [String:Any] = ["id":"doc","pacienteId":"fixture","profissionalId":"p","tipo":"comum","status":"emitida","itens":[],"podeEnviar":true,"enviosCount":1,"procedencia":"assinada_no_atendebem","assinatura":["padrao":"ICP-Brasil","certificado":"qa","carimboTempo":"qa","validador":"qa","codigoVerificacao":"qa"]]
    func snapshot(_ input: [String:Any]) throws -> ClinicalDocumentSnapshot {
        ClinicalDocumentSnapshot(try JSONDecoder().decode(Prescription.self, from:JSONSerialization.data(withJSONObject:input)))
    }
    let signed = try snapshot(raw)
    #expect(signed.dispatchAllowed)
    #expect(signed.dispatchLabel.contains("sem confirmação"))
    for field in ["assinatura","procedencia","podeEnviar","enviosCount"] {
        var copy = raw
        copy.removeValue(forKey:field)
        let blocked = try snapshot(copy)
        #expect(!blocked.dispatchAllowed)
    }
}
