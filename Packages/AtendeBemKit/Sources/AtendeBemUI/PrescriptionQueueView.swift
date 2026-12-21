import AtendeBemCore
import SwiftUI

struct PrescriptionQueueView: View {
    @Environment(AppState.self) private var app
    @State private var prescriptions = RemoteResource<[Prescription]>()
    @State private var renewals = RemoteResource<[RenewalQueueItem]>()
    @State private var names = RemoteResource<[String: String]>()
    @State private var search = ""
    @State private var showHistory = false
    private var visible: [Prescription] {
        (prescriptions.value ?? []).filter {
            search.isEmpty || ((names.value?[$0.pacienteId] ?? "") + " " + $0.itens.map(\.medicamento).joined(separator: " ") + " " + $0.id).localizedStandardContains(search)
        }
    }
    private var visibleRenewals: [RenewalQueueItem] {
        (renewals.value ?? []).filter { search.isEmpty || ($0.pacienteNome + " " + $0.medicamentosResumo).localizedStandardContains(search) }
    }
    var body: some View {
        Group {
            if app.user?.canPrescribe == true {
                List {
                    TextField("Paciente ou medicamento", text: $search)
                    if prescriptions.isLoading || renewals.isLoading { ProgressView("Carregando receitas…") }
                    if let error = prescriptions.error { Text("Receitas: " + error).foregroundStyle(.red) }
                    if let error = renewals.error { Text("Renovações: " + error).foregroundStyle(.red) }
                    if let error = names.error { Text("Identificação: " + error).foregroundStyle(.secondary) }
                    Section("Esperando você") {
                        ForEach(visibleRenewals) { renewal in
                            NavigationLink { RenewalReviewView(renewal: renewal) } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(renewal.pacienteNome).font(.headline)
                                    Text(renewal.medicamentosResumo).font(.subheadline)
                                    Text("Renovação · revisar").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        ForEach(visible.filter { $0.queueStage.needsAttention }) { item in row(item) }
                        if prescriptions.value != nil && renewals.value != nil && prescriptions.error == nil && renewals.error == nil &&
                            visibleRenewals.isEmpty && !visible.contains(where: { $0.queueStage.needsAttention }) {
                            Text("Nenhuma pendência neste recorte.").foregroundStyle(.secondary)
                        }
                    }
                    Section {
                        DisclosureGroup("Enviadas e histórico", isExpanded: $showHistory) {
                            ForEach(visible.filter { !$0.queueStage.needsAttention }) { item in row(item) }
                        }
                    }
                    NavigationLink { PatientsView(action: .prescription) } label: {
                        Label("Nova receita", systemImage: "plus")
                    }
                }
                .refreshable { await load() }
                .task(id: app.contextID) { await load() }
            } else { RestrictedState() }
        }.navigationTitle("Receitas")
    }
    private func row(_ item: Prescription) -> some View {
        NavigationLink { QueuedPrescriptionDetail(initial: item) } label: {
            VStack(alignment: .leading, spacing: 5) {
                Text(names.value?[item.pacienteId] ?? "Nome indisponível").font(.headline)
                Text(item.itens.map(\.medicamento).joined(separator: " · ")).font(.subheadline).lineLimit(2)
                Text(item.queueStage.label).font(.caption).foregroundStyle(.secondary)
                if let sent = item.enviadaEm.flatMap(ClinicClock.parseInstant) {
                    Text("Primeiro envio: \(sent.formatted(.dateTime.day().month().hour().minute()))").font(.caption)
                }
            }.frame(minHeight: 48, alignment: .leading)
        }.accessibilityIdentifier("prescription.queue.\(item.id)")
    }
    private func load() async {
        guard let user = app.user, user.canPrescribe else { return }
        let context = app.contextID
        let service = PrescriptionQueueService(api: app.api)
        async let a: Void = prescriptions.load(reset: true, app: app) { try await service.ownPrescriptions(user: user) }
        async let b: Void = renewals.load(reset: true, app: app) { try await service.renewals(user: user) }
        _ = await (a, b)
        guard context == app.contextID, let items = prescriptions.value else { names.clear(); return }
        let ids = Array(Set(items.map(\.pacienteId))).sorted()
        await names.load(reset: true, app: app) {
            var result: [String: String] = [:]
            for offset in stride(from: 0, to: ids.count, by: 100) {
                let batch = Array(ids[offset..<min(offset + 100, ids.count)])
                let page: PatientPage = try await app.api.get(["pacientes"], query: [.init(name: "ids", value: batch.joined(separator: ",")), .init(name: "page", value: "1"), .init(name: "perPage", value: "100")])
                guard page.itens.allSatisfy({ batch.contains($0.id) }) else { throw APIError.invalidResponse }
                for p in page.itens { result[p.id] = p.nome }
            }
            return result
        }
    }
}

struct QueuedPrescriptionDetail: View {
    let initial: Prescription
    @Environment(AppState.self) private var app
    @State private var patient = RemoteResource<Patient>()
    @State private var document = RemoteResource<Prescription>()
    @State private var outcome = WriteOutcome.ready
    @State private var dispatchError: String?
    @State private var sendConfirmation = false
    @State private var whatsapp = false
    @State private var email = false
    @State private var receipt: PrescriptionDispatchReceipt?
    private var channels: [String] { (whatsapp ? ["whatsapp"] : []) + (email ? ["email"] : []) }
    var body: some View {
        List {
            if let p = patient.value, let rx = document.value {
                Section {
                    Text(p.nome).font(.title2.weight(.semibold))
                    if let cpf = p.cpfMascarado { Text(cpf).foregroundStyle(.secondary) }
                    Text(rx.queueStage.label).font(.subheadline)
                    Text(ClinicalDocumentSnapshot(rx).signatureLabel).font(.caption).foregroundStyle(.secondary)
                }
                Section("Medicamentos") { Text(ClinicalDocumentSnapshot(rx).detail).textSelection(.enabled) }
                NavigationLink {
                    ClinicalDocumentDetailView(patient: p, kind: .prescription, documentID: rx.id)
                } label: { Label(rx.queueStage == .review ? "Revisar documento" : "Conferir documento e assinatura", systemImage: "doc.text") }
                if rx.canDispatch {
                    Section("Entrega") {
                        if let phone = p.telefone, !phone.isEmpty { Toggle("WhatsApp · " + phone, isOn: $whatsapp) }
                        if let address = p.email, !address.isEmpty { Toggle("E-mail · " + address, isOn: $email) }
                        if p.telefone?.isEmpty != false && p.email?.isEmpty != false { Text("Sem contato de entrega cadastrado.") }
                        if let sent = rx.enviadaEm.flatMap(ClinicClock.parseInstant) { LabeledContent("Primeiro envio", value: sent.formatted(.dateTime.day().month().hour().minute())) }
                        if let count = rx.enviosCount { LabeledContent("Despachos registrados", value: String(count)) }
                        Text("Despacho não confirma entrega ao paciente.").font(.footnote).foregroundStyle(.secondary)
                        if receipt != nil { Label("Despacho registrado pelo serviço", systemImage: "checkmark.circle").foregroundStyle(.green) }
                        if let dispatchError { Text(dispatchError).foregroundStyle(.red) }
                        if outcome == .uncertain { Text("Resultado não confirmado. Atualize antes de qualquer reenvio.").foregroundStyle(.orange) }
                        Button(rx.queueStage == .dispatched ? "Reenviar a mesma receita" : "Enviar receita") { sendConfirmation = true }
                            .disabled(channels.isEmpty || !outcome.canSubmit || document.isLoading || document.error != nil || patient.error != nil)
                    }
                }
            }
            if patient.isLoading || document.isLoading { ProgressView("Conferindo documento…") }
            if let error = patient.error ?? document.error { Text(error).foregroundStyle(.red) }
            Button("Atualizar situação") { Task { await reload(reconcile: true) } }.disabled(outcome == .sending)
        }
        .navigationTitle("Receita").inlineTitle()
        .task(id: app.contextID) { await reload() }
        .confirmationDialog("Enviar esta receita pelos contatos selecionados?", isPresented: $sendConfirmation, titleVisibility: .visible) {
            Button("Confirmar envio") { Task { await send() } }
            Button("Cancelar", role: .cancel) {}
        }
    }
    private func reload(reconcile: Bool = false) async {
        let context = app.contextID
        let before = document.value?.enviosCount
        await patient.load(reset: true, app: app) {
            let p: Patient = try await app.api.get(["pacientes", initial.pacienteId])
            guard p.id == initial.pacienteId else { throw APIError.invalidResponse }; return p
        }
        await document.load(reset: true, app: app) {
            let list: [Prescription] = try await app.api.get(["receitas"], query: [.init(name: "pacienteId", value: initial.pacienteId)])
            guard list.filter({ $0.id == initial.id }).count == 1, let rx = list.first(where: { $0.id == initial.id }),
                  rx.pacienteId == initial.pacienteId, rx.profissionalId == app.user?.id else { throw APIError.invalidResponse }
            return rx
        }
        guard app.contextID == context else { return }
        if reconcile, document.error == nil, patient.error == nil, let count = document.value?.enviosCount {
            // A fresh read resolves only a confirmed increment; unknown response
            // with unchanged count remains blocked against automatic retries.
            if outcome == .succeeded || (outcome == .uncertain && before.map({ count > $0 }) == true) {
                outcome = .ready; dispatchError = nil
            }
        }
    }
    private func send() async {
        guard outcome.canSubmit, let user = app.user, let rx = document.value, let p = patient.value else { return }
        let context = app.contextID
        outcome = .sending; dispatchError = nil; receipt = nil
        do {
            let result = try await PrescriptionQueueService(api: app.api).dispatch(rx, patient: p, channels: channels, user: user)
            guard app.contextID == context else { return }
            receipt = result; outcome = .succeeded
            whatsapp = false; email = false
            await reload()
        } catch {
            guard context == app.contextID else { return }
            outcome = WriteOutcome.afterFailure(error)
            dispatchError = message(for: error)
            await app.checkSession(after: error)
        }
    }
}

struct RenewalReviewView: View {
    let renewal: RenewalQueueItem
    @Environment(AppState.self) private var app
    @State private var patient = RemoteResource<Patient>()
    @State private var source = RemoteResource<Prescription>()
    @State private var allergies = RemoteResource<[Allergy]>()
    var body: some View {
        List {
            Section {
                Text(patient.value?.nome ?? renewal.pacienteNome).font(.title2.weight(.semibold))
                if let cpf = patient.value?.cpfMascarado { Text(cpf).foregroundStyle(.secondary) }
                Text("Pedido: " + renewal.solicitadoEm).font(.caption)
            }
            Section("Alergias registradas") {
                if allergies.isLoading { ProgressView() }
                if let error = allergies.error { Text(error).foregroundStyle(.red) }
                if let values = allergies.value {
                    if values.isEmpty { Text("Sem alergias registradas.") }
                    ForEach(Array(values.enumerated()), id: \.offset) { _, value in Label(value.substancia, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
                }
            }
            Section("Receita anterior") {
                if let rx = source.value { Text(ClinicalDocumentSnapshot(rx).detail) }
                else if let error = source.error { Text(error).foregroundStyle(.red) }
                else { ProgressView() }
                if let model = renewal.modeloRotulo { Text(model).font(.caption) }
            }
            if let p = patient.value {
                NavigationLink { PatientClinicalChartView(patient: p) } label: { Label("Conferir medicações e prontuário", systemImage: "heart.text.clipboard") }
                NavigationLink { PrescriptionForm(patient: p) } label: { Label("Preparar nova receita", systemImage: "doc.badge.plus") }
            }
            if renewal.bloqueio != nil { Label("Renovação bloqueada pelo serviço", systemImage: "lock").foregroundStyle(.red) }
            Text("Preparar nova receita não encerra o pedido. A aprovação atual cria e assina em uma única operação; exige homologação do contrato de revisão no servidor antes de habilitar aqui.").font(.footnote).foregroundStyle(.secondary)
            Button("Atualizar revisão") { Task { await load() } }
        }.navigationTitle("Revisar renovação").inlineTitle().task(id: app.contextID) { await load() }
    }
    private func load() async {
        async let a: Void = patient.load(reset: true, app: app) {
            let p: Patient = try await app.api.get(["pacientes", renewal.pacienteId])
            guard p.id == renewal.pacienteId else { throw APIError.invalidResponse }; return p
        }
        async let b: Void = source.load(reset: true, app: app) {
            let values: [Prescription] = try await app.api.get(["receitas"], query: [.init(name: "pacienteId", value: renewal.pacienteId)])
            guard values.filter({ $0.id == renewal.receitaOrigemId }).count == 1,
                  let value = values.first(where: { $0.id == renewal.receitaOrigemId }), value.pacienteId == renewal.pacienteId else { throw APIError.invalidResponse }
            return value
        }
        async let c: Void = allergies.load(reset: true, app: app) { try await app.api.get(["pacientes", renewal.pacienteId, "alergias"]) }
        _ = await (a, b, c)
    }
}
