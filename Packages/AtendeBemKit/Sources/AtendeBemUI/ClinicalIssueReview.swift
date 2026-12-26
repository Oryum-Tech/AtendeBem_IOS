import AtendeBemCore
import SwiftUI

extension View {
    func clinicalIssueAction(_ identifier: String) -> some View {
        buttonStyle(.borderedProminent)
            .tint(Color(red: 0, green: 0.39, blue: 0.26))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .accessibilityIdentifier(identifier)
    }
}

/// The confirmation and the write share a single immutable copy of the input.
struct ClinicalIssueDraft: Identifiable {
    enum Request {
        case certificate(CreateMedicalDocument)
        case exam(CreateExamRequest)
    }

    let id = UUID()
    let context: UUID
    let authorID: String
    let patient: Patient
    let request: Request

    @MainActor func isCurrent(in app: AppState) -> Bool {
        guard app.phase == .ready, app.contextID == context, let user = app.user, user.id == authorID else { return false }
        switch request {
        case .certificate(let body):
            return user.canIssueDocument && body.pacienteId == patient.id && body.profissionalId == user.id
        case .exam(let body):
            return user.canRequestExam && body.pacienteId == patient.id && body.pacienteNome == patient.nome
        }
    }
}

/// One review with the actual patient and contents, followed by a single
/// explicit authorization. Dismissing or editing the sheet never writes.
struct ClinicalIssueReview: View {
    let draft: ClinicalIssueDraft
    let confirm: () -> Void
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            if draft.isCurrent(in: app) {
                List {
                    Section("Paciente") {
                        LARIPatientIdentity(patient: draft.patient)
                        Text(app.clinicName).font(.subheadline).foregroundStyle(.secondary)
                    }
                    switch draft.request {
                    case .exam(let order): examSummary(order)
                    case .certificate(let document): certificateSummary(document)
                    }
                }
                .navigationTitle("Revisar emissão")
                .inlineTitle()
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Editar") { dismiss() } } }
            } else {
                RestrictedState()
            }
        }
    }

    @ViewBuilder
    private func examSummary(_ order: CreateExamRequest) -> some View {
        Section("Exames") {
            LabeledContent("Tipo", value: order.tipo.capitalized)
            ForEach(Array(order.itens.enumerated()), id: \.offset) { index, item in
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(index + 1). \(item.descricao)").font(.headline)
                    if let code = item.tuss { Text("TUSS \(code)").foregroundStyle(.secondary) }
                }
            }
            if let reason = order.indicacaoClinica {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Indicação clínica").font(.subheadline).foregroundStyle(.secondary)
                    Text(reason).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        Section("Assinatura") {
            Text("Ao confirmar, você autoriza a emissão e a tentativa de assinatura com seu certificado. Sem certificado válido, o pedido pode ficar sem assinatura.")
            Text("O envio ao paciente será uma ação separada.").font(.subheadline).foregroundStyle(.secondary)
            confirmButton("Confirmar e solicitar assinatura")
        }
    }

    @ViewBuilder
    private func certificateSummary(_ document: CreateMedicalDocument) -> some View {
        let destination = PrescriptionDeliveryReview(draft.patient)
        Section("Documento") {
            LabeledContent("Tipo", value: document.tipo == "declaracao" ? "Declaração" : document.tipo.capitalized)
            if let title = document.titulo { Text(title).font(.headline) }
            if let days = document.diasAfastamento { LabeledContent("Afastamento", value: days == 1 ? "1 dia" : "\(days) dias") }
            if let code = document.cid { LabeledContent("CID autorizado", value: code) }
            if let text = document.descricao { Text(text).fixedSize(horizontal: false, vertical: true) }
        }
        Section("Assinatura e envio") {
            if let phone = destination.phone { LabeledContent("WhatsApp", value: phone) }
            if let email = destination.email { LabeledContent("E-mail", value: email) }
            Text(destination.hasDestination
                 ? "Ao confirmar, você autoriza a emissão, a tentativa de assinatura e o envio pelos contatos acima. Confira o destinatário."
                 : "Ao confirmar, você autoriza a emissão e a tentativa de assinatura. Não há contato cadastrado para entrega eletrônica.")
            Text("Sem certificado válido, a assinatura digital pode ficar indisponível. Confira o resultado após a emissão.")
                .font(.subheadline).foregroundStyle(.secondary)
            confirmButton(destination.hasDestination ? "Confirmar emissão e envio" : "Confirmar emissão")
        }
    }

    private func confirmButton(_ title: String) -> some View {
        Button {
            guard draft.isCurrent(in: app) else { return }
            confirm()
        } label: {
            Text(title).font(.headline).frame(maxWidth: .infinity, minHeight: 44)
        }
        .clinicalIssueAction("clinical.issue.confirm")
    }
}
