import AtendeBemCore
import SwiftUI

struct ClinicalActionsLoader: View {
    let patientID: String
    let appointment: Appointment?
    @Environment(AppState.self) private var app
    @State private var resource = RemoteResource<Patient>()

    var body: some View {
        Group {
            if let patient = resource.value {
                ClinicalActionsView(patient: patient, appointment: appointment)
            } else if let error = resource.error {
                RetryState(title: "Não foi possível abrir o atendimento", detail: error) {
                    Task { await load() }
                }
            } else {
                ProgressView("Abrindo atendimento…")
            }
        }
        .task { await load() }
    }

    private func load() async {
        await resource.load(app: app) { try await app.api.get(["pacientes", patientID]) }
    }
}

struct ClinicalActionsView: View {
    let patient: Patient
    let appointment: Appointment?
    @Environment(AppState.self) private var app

    var body: some View {
        List {
            Section("Atendimento") {
                NavigationLink {
                    ConsultationView(patient: patient, appointment: appointment)
                } label: {
                    Label("Realizar consulta", systemImage: "stethoscope")
                }
                if let appointment, appointment.canal == "teleconsulta" {
                    NavigationLink {
                        TeleconsultationView(appointment: appointment, patientName: patient.nome)
                    } label: {
                        Label("Entrar na teleconsulta", systemImage: "video")
                    }
                }
            }
            Section {
                NavigationLink { PatientDocumentsView(patient: patient) } label: { Label("Documentos do paciente", systemImage: "doc.on.doc") }
            }
            Section("Emitir documento") {
                if app.user?.canPrescribe == true {
                    NavigationLink { PrescriptionForm(patient: patient) } label: { Label("Receita", systemImage: "pills") }
                }
                if app.user?.canIssueDocument == true {
                    NavigationLink { MedicalDocumentForm(patient: patient) } label: { Label("Atestado ou declaração", systemImage: "doc.text") }
                }
                if app.user?.canRequestExam == true {
                    NavigationLink {
                        ExamRequestForm(patient: patient)
                    } label: {
                        Label("Solicitação de exames", systemImage: "cross.vial")
                    }
                }
            }
        }
        .navigationTitle("Atendimento")
        .inlineTitle()
    }
}

struct PrescriptionForm: View {
    let patient: Patient
    @Environment(AppState.self) private var app
    @State private var templateSheet: ClinicalTemplateSheet?
    @State private var itemToEdit: PrescriptionEditSelection?
    @State private var type = "comum"
    @State private var allergies = RemoteResource<[Allergy]>()
    @State private var items: [PrescriptionItem] = []
    @State private var medicine = ""
    @State private var catalogMatch: MedicineMatch?
    @State private var concentration = ""
    @State private var pharmaceuticalForm = ""
    @State private var dosage = ""
    @State private var quantity = ""
    @State private var guidance = ""
    @State private var allergyJustification = ""
    @State private var isSaving = false
    @State private var error: String?
    @State private var createdDocument: ClinicalDocumentSnapshot?
    @State private var createdReview: DocumentReview?
    @State private var outcome = WriteOutcome.ready

    @State private var account: String?
    @State private var saveNotice: String?
    @State private var recovery: LocalPrescription?
    @FocusState private var editing: Bool
    private var currentAccount: String? {
        guard app.phase == .ready, let user = app.user, user.canPrescribe, let clinic = app.activeClinicID else { return nil }
        return LocalPrescription.account(app.environment.rawValue, clinic, user.id, patient.id)
    }
    private var local: LocalPrescription {
        LocalPrescription(type:type, items:items, medicine:medicine, dosage:dosage, quantity:quantity, guidance:guidance,
                          concentration:concentration, form:pharmaceuticalForm)
    }
    private var itemFingerprint: Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try? encoder.encode(items)
    }
    private func persist() {
        guard let account, account == currentAccount, recovery == nil, outcome.canSubmit, createdDocument == nil else { return }
        do {
            try local.store(account)
            saveNotice = local.empty ? nil : "Salvo às " + Date.now.formatted(date: .omitted, time: .shortened) + " neste aparelho · 24 h"
        } catch { saveNotice = "Não foi possível salvar neste aparelho." }
    }
    private var preparedItems: [PrescriptionItem]? {
        ClinicalDocumentInput.prescription(items, medicine: medicine, dosage: dosage, quantity: quantity,
                                           concentration: concentration, form: pharmaceuticalForm,
                                           category: catalogMatch?.categoriaRegulatoria)
    }

    static func concentrationOnly(_ text: String) -> Bool {
        text.trimmingCharacters(in:.whitespacesAndNewlines).range(of: #"(?i)^\d+(?:[.,]\d+)?\s*(?:mg|mcg|µg|g|ml|ui|%)(?:\s*/\s*(?:\d+\s*)?(?:ml|g))?$"#, options:.regularExpression) != nil
    }
    static func hasUnit(_ amount: String?) -> Bool {
        guard let amount = amount?.trimmedOrNil else { return true }
        return amount.contains(where: { $0.isLetter })
    }

    private var canPrepare: Bool {
        app.phase == .ready && app.user?.canPrescribe == true && outcome.canSubmit && !isSaving &&
        preparedItems?.allSatisfy({ Self.hasUnit($0.quantidade) && !Self.concentrationOnly($0.posologia) }) == true && allergies.value != nil && allergies.error == nil && !allergies.isLoading &&
        (allergyJustification.trimmedOrNil.map { $0.count >= 10 } ?? true)
    }

    var body: some View {
        if let createdDocument, let createdReview {
            ClinicalDocumentDetailView(patient: patient, kind: createdDocument.kind,
                documentID: createdDocument.serverID, existingReview: createdReview, reviewedAllergies: allergies.value)
        } else {
            form
        }
    }

    private static let medicineAnchor = "rx.medicine"
    @State private var scroller: ScrollViewProxy?

    private var form: some View {
        ScrollViewReader { proxy in formBody.onAppear { scroller = proxy } }
    }

    private var formBody: some View {
        Form {
            Section("Paciente") { LARIPatientIdentity(patient: patient) }
            if let saveNotice { Text(saveNotice).font(.footnote) }
            if allergies.value == nil && allergies.error == nil && !allergies.isLoading {
                Text("Alergias ainda não consultadas")
            }
            if allergies.value?.isEmpty == true && allergies.error == nil && !allergies.isLoading {
                Label("Prontuário sem registros de alergia. Confirme com o paciente.", systemImage: "info.circle")
            }
            if allergies.isLoading { ProgressView("Conferindo alergias…") }
            if let error = allergies.error { Text(error).foregroundStyle(.red); Button("Atualizar alergias") { Task { await loadAllergies() } } }
            if !(allergies.value ?? []).isEmpty {
                Section("Alergias · prontuário") {
                    ForEach(Array((allergies.value ?? []).enumerated()), id: \.offset) { _, allergy in
                        Label(allergy.substancia, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                        Text(allergy.severidade + " · " + (allergy.fonte?.trimmedOrNil ?? "Fonte não informada")).font(.caption)
                        if allergy.anafilaxia == true { Text("Histórico de anafilaxia").bold().foregroundStyle(.red) }
                        ClinicalTimestamp(label: "Registrada em", value: allergy.criadoEm)
                    }
                    TextField("Justificativa clínica, se aplicável", text: $allergyJustification, axis: .vertical)
                    if let justification = allergyJustification.trimmedOrNil, justification.count < 10 {
                        Text("A justificativa precisa de pelo menos 10 caracteres.").font(.footnote)
                    }
                }
            }
            Section {
                Button("Escolher modelo de receita") { templateSheet = .choose }.disabled(!outcome.canSubmit)
                NavigationLink("Ajustar letra das receitas") { PrescriptionSettingsView() }
            }
            Section("Receita") {
                Picker("Tipo", selection: $type) {
                    Text("Comum").tag("comum")
                    Text("Controle especial").tag("controle_especial")
                    Text("Antimicrobiano").tag("antimicrobiano")
                }
                MedicineLookup(medicine: $medicine, onNeedsVisibility: {
                    // Espera o teclado subir e leva o campo ao topo, com as sugestões abaixo.
                    Task { try? await Task.sleep(for: .milliseconds(350)); withAnimation { scroller?.scrollTo(Self.medicineAnchor, anchor: .top) } }
                }) { match in
                    catalogMatch = match
                    concentration = match.concentracao ?? ""
                    pharmaceuticalForm = match.formaFarmaceutica ?? ""
                }
                .id(Self.medicineAnchor)
                .onChange(of: medicine) { _, novo in
                    // Trocou o produto depois de escolher no catálogo: a categoria
                    // regulatória era daquele produto e não vale para o novo texto.
                    if let match = catalogMatch, match.nomeProduto != novo { catalogMatch = nil }
                }
                TextField("Concentração (ex.: 90 mg)", text: $concentration)
                TextField("Forma farmacêutica (ex.: comprimido)", text: $pharmaceuticalForm)
                TextField("Posologia: como usar (ex.: 1 comprimido ao dia por 7 dias)", text: $dosage, axis: .vertical)
                if Self.concentrationOnly(dosage) {
                    // O médico digitou a dose ("90 mg") em Posologia. Em vez de só barrar,
                    // oferece levar o valor para Concentração, onde a farmácia confere.
                    VStack(alignment: .leading, spacing: 6) {
                        Text("“\(dosage.trimmingCharacters(in: .whitespacesAndNewlines))” é a concentração. Em Posologia, escreva como usar.")
                            .font(.footnote).foregroundStyle(.orange)
                        if concentration.trimmedOrNil == nil {
                            Button("Mover para Concentração") {
                                concentration = dosage.trimmingCharacters(in: .whitespacesAndNewlines); dosage = ""
                            }.buttonStyle(.borderless)
                        }
                    }
                } else if items.contains(where: { Self.concentrationOnly($0.posologia) }) {
                    Text("Um item tem só a concentração em Posologia. Toque em Editar item e escreva como usar.")
                        .font(.footnote).foregroundStyle(.orange)
                }
                TextField("Quantidade e unidade de dispensação", text: $quantity)
                if !Self.hasUnit(quantity) || items.contains(where: { !Self.hasUnit($0.quantidade) }) {
                    Text("Inclua a unidade na quantidade de cada medicamento.").foregroundStyle(.red)
                }
                TextField("Orientações gerais", text: $guidance, axis: .vertical)
            }
            Section("Itens da receita") {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    VStack(alignment: .leading) {
                        PrescriptionItemSummary(item: item)
                        HStack {
                            Button("Editar item") { itemToEdit = PrescriptionEditSelection(index: index, item: item) }
                            Spacer()
                            Button("Remover item", role: .destructive) { items.remove(at: index) }
                        }.buttonStyle(.borderless).disabled(!outcome.canSubmit)

                    }
                }
                Button("Adicionar outro medicamento") {
                    guard let medicine = medicine.trimmedOrNil, let dosage = dosage.trimmedOrNil else { return }
                    items.append(PrescriptionItem(medicamento: medicine, posologia: dosage, quantidade: quantity.nilIfBlank,
                                                  concentracao: concentration.trimmedOrNil, formaFarmaceutica: pharmaceuticalForm.trimmedOrNil,
                                                  categoriaRegulatoria: catalogMatch?.categoriaRegulatoria))
                    self.medicine = ""; self.dosage = ""; quantity = ""
                    concentration = ""; pharmaceuticalForm = ""; catalogMatch = nil
                }.disabled(medicine.trimmedOrNil == nil || dosage.trimmedOrNil == nil || !outcome.canSubmit)
            }
            if !items.isEmpty {
                Section { Button("Salvar itens como modelo") { templateSheet = .save }.disabled(!outcome.canSubmit || items.count > 50 || medicine.trimmedOrNil != nil || dosage.trimmedOrNil != nil || quantity.trimmedOrNil != nil) }
            }
            submissionSection
        }
        .scrollDismissesKeyboard(.interactively)
        .focused($editing)
        #if os(iOS)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Concluir") { editing = false }
            }
        }
        #endif
        .onAppear {
            guard account == nil, let scope = currentAccount else { return }
            do { recovery = try LocalPrescription.read(scope); account = scope }
            catch { saveNotice = "Rascunho local indisponível." }
        }
        .onChange(of: [medicine, concentration, pharmaceuticalForm, dosage, quantity, guidance, type]) { _, _ in persist() }
        .onChange(of: itemFingerprint) { _, _ in persist() }
        .alert("Retomar receita de \(patient.nome)?", isPresented: Binding(get: { recovery != nil }, set: { _ in })) {
            Button("Retomar") {
                guard account == currentAccount, let draft = recovery else { recovery = nil; return }
                type = draft.type; items = draft.items; medicine = draft.medicine
                dosage = draft.dosage; quantity = draft.quantity; guidance = draft.guidance
                concentration = draft.concentration ?? ""; pharmaceuticalForm = draft.form ?? ""
                recovery = nil
            }
            Button("Descartar", role: .destructive) { recovery = nil; persist() }
        } message: { Text("Confira as alergias e revise os medicamentos novamente.") }
        .disabled(isSaving)
        .navigationBarBackButtonHidden(isSaving)
        .navigationTitle("Nova receita")
        .inlineTitle()
        .interactiveDismissDisabled(isSaving)
        .task { await loadAllergies() }
        .sheet(item: $templateSheet) { sheet in
            NavigationStack {
                switch sheet {
                case .choose:
                    ClinicalTemplatesView(applyingType: .prescription) { model in
                        guard outcome.canSubmit else { return }
                        items.append(contentsOf: model.medicamentos)
                        guidance = [guidance.trimmedOrNil, model.orientacoes].compactMap { $0 }.joined(separator: "\n")
                    }
                case .save: SaveClinicalTemplateView(type: .prescription, medicines: items, guidance: guidance.trimmedOrNil)
                }
            }
        }
        .sheet(item: $itemToEdit) { selection in
            NavigationStack {
                PrescriptionItemEditor(item: selection.item) { edited in
                    guard outcome.canSubmit, items.indices.contains(selection.index) else { return }
                    items[selection.index] = edited
                }
            }
        }
    }

    private var submissionSection: some View {
        Section {
            WriteStatus(outcome: outcome, error: error)
            if outcome == .uncertain {
                NavigationLink("Conferir documentos do paciente") { PatientDocumentsView(patient: patient) }
            } else if !isSaving {
                if preparedItems == nil {
                    Text(items.isEmpty ? "Preencha o medicamento e a posologia." : "Complete o medicamento e a posologia ou limpe os campos do último item.")
                        .font(.footnote)
                }
                Button {
                    let scope = app.contextID
                    Task { await submit(in: scope) }
                } label: {
                    Text("Revisar receita").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                }
                .clinicalIssueAction("clinical.prescription.review")
                .disabled(!canPrepare)
            }
        } footer: {
            if outcome.canSubmit {
                Text("O último medicamento entra na revisão. O rascunho é salvo sem assinar ou enviar.")
            }
        }
    }

    private func loadAllergies() async {
        await allergies.load(app: app) { try await app.api.get(["pacientes", patient.id, "alergias"]) }
    }

    private func submit(in context: UUID) async {
        guard app.contextID == context, canPrepare, let user = app.user, let preparedItems else { return }
        let professionalID = user.id
        let api = app.api
        let body = CreatePrescription(
            pacienteId: patient.id,
            profissionalId: professionalID,
            tipo: type,
            itens: preparedItems,
            orientacoes: guidance.nilIfBlank,
            justificativaAlergia: allergyJustification.nilIfBlank,
            id: UUID().uuidString
        )
        isSaving = true
        error = nil
        defer { isSaving = false }
        let apiContext = await api.requestContextID()
        guard context == app.contextID, app.api === api, app.phase == .ready,
              app.user?.id == professionalID, app.user?.canPrescribe == true else { return }
        if let account {
            do { try LocalPrescription.remove(account) }
            catch { self.error = "Não foi possível encerrar o rascunho local. Tente novamente."; return }
        }
        outcome = .sending
        do {
            let result: Prescription = try await api.post(["receitas"], body: body, expectedContext: apiContext)
            guard context == app.contextID, app.api === api, app.phase == .ready,
                  app.user?.id == professionalID, app.user?.canPrescribe == true else { return }
            let document = ClinicalDocumentSnapshot(result)
            try document.validate(patientID: patient.id, authorID: professionalID)
            let evidence = try PrescriptionDraftEvidence(request: body, response: result)
            createdReview = DocumentReview(
                api: api, context: apiContext, kind: .prescription, documentID: result.id,
                patientID: patient.id, user: user,
                isContextCurrent: {
                    app.contextID == context && app.api === api && app.phase == .ready &&
                    app.user?.id == professionalID && app.user?.canPrescribe == true
                },
                prescriptionEvidence: evidence
            )
            createdDocument = document
            outcome = .succeeded
        } catch {
            guard context == app.contextID, api === app.api else { return }
            outcome = WriteOutcome.afterFailure(error)
            if outcome.canSubmit { persist() }
            self.error = message(for: error)
            await app.checkSession(after: error)
        }
    }
}

struct MedicalDocumentForm: View {
    let patient: Patient
    @Environment(AppState.self) private var app
    @State private var type = "atestado"
    @State private var title = ""
    @State private var days = 1
    @State private var cid = ""
    @State private var details = ""
    @State private var cidAuthorized = false
    @State private var confirmation: ClinicalIssueDraft?
    @State private var refreshedPatient: Patient?
    private var currentPatient: Patient { refreshedPatient ?? patient }
    @State private var isSaving = false
    @State private var error: String?
    @State private var createdDocument: ClinicalDocumentSnapshot?
    @State private var outcome = WriteOutcome.ready

    private var preparedDocument: CreateMedicalDocument? {
        guard let user = app.user, user.canIssueDocument else { return nil }
        return ClinicalDocumentInput.certificate(
            patientID: currentPatient.id, professionalID: user.id, type: type, title: title,
            days: days, cid: cid, cidAuthorized: cidAuthorized, details: details
        )
    }

    var body: some View {
        if let createdDocument {
            ClinicalDocumentDetailView(patient: currentPatient, kind: createdDocument.kind,
                documentID: createdDocument.serverID)
        } else {
            form
        }
    }

    private var form: some View {
        Form {
            Section("Paciente") { LARIPatientIdentity(patient: currentPatient) }
            Section("Documento") {
                Picker("Tipo", selection: $type) {
                    Text("Atestado").tag("atestado")
                    Text("Declaração").tag("declaracao")
                    Text("Comparecimento").tag("comparecimento")
                    Text("Documento livre").tag("documento")
                }
                if type == "documento" { TextField("Título", text: $title) }
                if type == "atestado" {
                    Stepper(days == 1 ? "Afastamento de 1 dia" : "Afastamento de \(days) dias", value: $days, in: 1...365)
                    Toggle("Paciente autorizou incluir o CID neste documento", isOn: $cidAuthorized)
                    if cidAuthorized {
                        TextField("CID (opcional)", text: $cid).clinicalCodeInput()
                    }
                }
                TextField("Descrição", text: $details, axis: .vertical).lineLimit(4...10)
            }
            Section {
                WriteStatus(outcome: outcome, error: error)
                if outcome == .uncertain {
                    NavigationLink("Conferir documentos do paciente") { PatientDocumentsView(patient: currentPatient) }
                } else if !isSaving {
                    if type == "documento", title.trimmedOrNil == nil {
                        Text("Informe o título do documento.").font(.footnote)
                    } else if details.trimmedOrNil == nil {
                        Text("Preencha a descrição para revisar o documento.").font(.footnote)
                    } else if preparedDocument == nil, app.user?.canIssueDocument == true {
                        Text("Use até 120 caracteres no título e 8.000 na descrição.").font(.footnote)
                    }
                    Button {
                        guard let preparedDocument, outcome.canSubmit, !isSaving else { return }
                        confirmation = ClinicalIssueDraft(context: app.contextID, authorID: preparedDocument.profissionalId,
                            patient: currentPatient, request: .certificate(preparedDocument))
                    } label: {
                        Text("Revisar documento").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .clinicalIssueAction("clinical.certificate.review")
                    .disabled(preparedDocument == nil || !outcome.canSubmit || app.phase != .ready)
                } else if outcome != .sending {
                    ProgressView("Conferindo o paciente…")
                }
            }
        }
        .navigationTitle("Novo documento")
        .inlineTitle()
        .disabled(isSaving)
        .navigationBarBackButtonHidden(isSaving)
        .interactiveDismissDisabled(isSaving)
        .onChange(of: type) { _, _ in cidAuthorized = false; cid = "" }
        .onChange(of: cidAuthorized) { _, allowed in if !allowed { cid = "" } }
        .sheet(item: $confirmation) { draft in
            ClinicalIssueReview(draft: draft) {
                guard confirmation?.id == draft.id else { return }
                confirmation = nil
                Task { await submit(draft) }
            }
        }
    }

    private func submit(_ draft: ClinicalIssueDraft) async {
        guard case .certificate(let body) = draft.request, draft.isCurrent(in: app),
              outcome.canSubmit, !isSaving else { return }
        let api = app.api
        isSaving = true
        error = nil
        defer { isSaving = false }
        let apiContext = await api.requestContextID()
        guard draft.isCurrent(in: app), api === app.api else { return }
        do {
            let fresh: Patient = try await api.get(["pacientes", draft.patient.id])
            guard draft.isCurrent(in: app), api === app.api else { return }
            guard fresh.id == draft.patient.id else { throw APIError.invalidResponse }
            guard PrescriptionDeliveryReview(fresh) == PrescriptionDeliveryReview(draft.patient) else {
                refreshedPatient = fresh
                cidAuthorized = false
                error = "O cadastro mudou. Confira o paciente e os contatos antes de emitir."
                return
            }
            outcome = .sending
            let result: MedicalDocument = try await api.post(["atestados"], body: body, expectedContext: apiContext)
            guard draft.isCurrent(in: app), api === app.api else { return }
            let document = ClinicalDocumentSnapshot(result)
            try document.validate(patientID: draft.patient.id, authorID: draft.authorID)
            createdDocument = document
            outcome = .succeeded
        } catch {
            guard draft.isCurrent(in: app), api === app.api else { return }
            if outcome == .sending { outcome = WriteOutcome.afterFailure(error) }
            self.error = message(for: error)
            await app.checkSession(after: error)
        }
    }
}

struct ExamRequestForm: View {
    let patient: Patient
    @Environment(AppState.self) private var app
    @State private var refreshedPatient: Patient?
    private var currentPatient: Patient { refreshedPatient ?? patient }
    @State private var type = "laboratorial"
    @State private var exam = ""
    @State private var tuss = ""
    @State private var items: [ExamItem] = []
    @State private var indication = ""
    @State private var confirmation: ClinicalIssueDraft?
    @State private var isSaving = false
    @State private var error: String?
    @State private var createdDocument: ClinicalDocumentSnapshot?
    @State private var outcome = WriteOutcome.ready
    @State private var templateSheet: ClinicalTemplateSheet?
    private var preparedItems: [ExamItem]? {
        ClinicalDocumentInput.exams(items, exam: exam, tuss: tuss)
    }

    var body: some View {
        if let createdDocument {
            ClinicalDocumentDetailView(patient: currentPatient, kind: createdDocument.kind,
                documentID: createdDocument.serverID, newExam: createdDocument)
        } else {
            form
        }
    }

    private var form: some View {
        Form {
            Section("Paciente") { LARIPatientIdentity(patient: currentPatient) }
            if app.user?.canPrescribe == true {
                Section { Button("Escolher modelo de exames") { templateSheet = .choose }.disabled(!outcome.canSubmit) }
            }
            Section("Solicitação") {
                Picker("Tipo", selection: $type) {
                    Text("Laboratorial").tag("laboratorial"); Text("Imagem").tag("imagem"); Text("Outro").tag("outro")
                }
                TextField("Indicação clínica", text: $indication, axis: .vertical).lineLimit(3...8)
            }.disabled(!outcome.canSubmit)
            Section("Exames do pedido") {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.descricao).font(.headline)
                        if let code = item.tuss { Text("TUSS: \(code)").font(.caption).foregroundStyle(.secondary) }
                        Button("Remover exame", role: .destructive) { items.remove(at: index) }.disabled(!outcome.canSubmit)
                    }
                }
                TextField("Nome do exame", text: $exam)
                TextField("Código TUSS (opcional)", text: $tuss)
                Button("Adicionar outro exame") {
                    guard let name = exam.trimmedOrNil else { return }
                    items.append(ExamItem(tuss: tuss.trimmedOrNil, descricao: name)); exam = ""; tuss = ""
                }.disabled(exam.trimmedOrNil == nil || !outcome.canSubmit)
            }.disabled(!outcome.canSubmit)
            if !items.isEmpty && app.user?.canPrescribe == true {
                Section { Button("Salvar exames como modelo") { templateSheet = .save }.disabled(!outcome.canSubmit || items.count > 50 || exam.trimmedOrNil != nil || tuss.trimmedOrNil != nil) }
            }
            Section {
                WriteStatus(outcome: outcome, error: error)
                if outcome == .uncertain {
                    NavigationLink("Conferir documentos do paciente") { PatientDocumentsView(patient: currentPatient) }
                } else if !isSaving {
                    if exam.trimmedOrNil == nil, tuss.trimmedOrNil != nil {
                        Text("Informe o exame correspondente ao código TUSS.").font(.footnote)
                    } else if preparedItems == nil {
                        Text("Informe o nome do exame.").font(.footnote)
                    }
                    Button {
                        guard let doctor = app.user, doctor.canRequestExam, let preparedItems,
                              !isSaving, outcome.canSubmit else { return }
                        let body = CreateExamRequest(pacienteId: currentPatient.id, pacienteNome: currentPatient.nome,
                            tipo: type, itens: preparedItems, indicacaoClinica: indication.trimmedOrNil,
                            medicoNome: doctor.nome, medicoCrm: nil)
                        confirmation = ClinicalIssueDraft(context: app.contextID, authorID: doctor.id,
                            patient: currentPatient, request: .exam(body))
                    } label: {
                        Text("Revisar pedido").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .clinicalIssueAction("clinical.exam.review")
                    .disabled(preparedItems == nil || !outcome.canSubmit || app.user?.canRequestExam != true || app.phase != .ready)
                } else if outcome != .sending {
                    ProgressView("Conferindo o paciente…")
                }
            } footer: {
                if outcome.canSubmit { Text("O último exame entra na revisão. A solicitação só será emitida quando você confirmar.") }
            }
        }.disabled(isSaving).navigationTitle("Solicitar exames").inlineTitle().interactiveDismissDisabled(isSaving)
        .navigationBarBackButtonHidden(isSaving)
        .sheet(item: $confirmation) { draft in
            ClinicalIssueReview(draft: draft) {
                guard confirmation?.id == draft.id else { return }
                confirmation = nil
                Task { await submit(draft) }
            }
        }
        .sheet(item: $templateSheet) { sheet in
            NavigationStack {
                switch sheet {
                case .choose:
                    ClinicalTemplatesView(applyingType: .exams) { model in
                        guard outcome.canSubmit else { return }
                        items.append(contentsOf: model.exames.map { ExamItem(tuss: $0.tuss, descricao: $0.descricao) })
                        indication = [indication.trimmedOrNil, model.examIndication.trimmedOrNil].compactMap { $0 }.joined(separator: "\n")
                    }
                case .save: SaveClinicalTemplateView(type: .exams, exams: items.map { TemplateExam(descricao: $0.descricao, tuss: $0.tuss) }, guidance: indication.trimmedOrNil)
                }
            }
        }
    }
    private func submit(_ draft: ClinicalIssueDraft) async {
        guard case .exam(let body) = draft.request, draft.isCurrent(in: app),
              outcome.canSubmit, !isSaving else { return }
        let api = app.api
        isSaving = true
        error = nil
        defer { isSaving = false }
        let apiContext = await api.requestContextID()
        guard draft.isCurrent(in: app), api === app.api else { return }
        do {
            let fresh: Patient = try await api.get(["pacientes", draft.patient.id])
            guard draft.isCurrent(in: app), api === app.api else { return }
            guard fresh.id == draft.patient.id else { throw APIError.invalidResponse }
            guard PrescriptionDeliveryReview(fresh) == PrescriptionDeliveryReview(draft.patient) else {
                refreshedPatient = fresh
                error = "O cadastro mudou. Confira o paciente antes de emitir."
                return
            }
            outcome = .sending
            let result: ExamRequest = try await api.post(["exames"], body: body, expectedContext: apiContext)
            guard draft.isCurrent(in: app), api === app.api else { return }
            createdDocument = try ClinicalDocumentInput.verifiedExam(result, request: body, authorID: draft.authorID)
            outcome = .succeeded
        } catch {
            guard draft.isCurrent(in: app), api === app.api else { return }
            if outcome == .sending { outcome = WriteOutcome.afterFailure(error) }
            self.error = message(for: error)
            await app.checkSession(after: error)
        }
    }
}

private enum ClinicalTemplateSheet: String, Identifiable {
    case choose, save
    var id: String { rawValue }
}
private struct PrescriptionEditSelection: Identifiable {
    let index: Int
    let item: PrescriptionItem
    var id: Int { index }
}
private struct PrescriptionItemEditor: View {
    let onSave: (PrescriptionItem) -> Void
    let concentration: String?
    let pharmaceuticalForm: String?
    let regulatoryCategory: String?
    @Environment(\.dismiss) private var dismiss
    @State private var medicine: String
    @State private var dosage: String
    @State private var quantity: String
    @State private var dose: String
    @State private var frequency: String
    @State private var duration: String
    @State private var instructions: String
    @State private var continuous: Bool
    init(item: PrescriptionItem, onSave: @escaping (PrescriptionItem) -> Void) {
        self.onSave = onSave
        concentration = item.concentracao; pharmaceuticalForm = item.formaFarmaceutica; regulatoryCategory = item.categoriaRegulatoria
        _medicine = State(initialValue: item.medicamento); _dosage = State(initialValue: item.posologia)
        _quantity = State(initialValue: item.quantidade ?? ""); _dose = State(initialValue: item.dose ?? "")
        _frequency = State(initialValue: item.frequencia ?? ""); _duration = State(initialValue: item.duracao ?? "")
        _instructions = State(initialValue: item.instrucoes ?? ""); _continuous = State(initialValue: item.usoContinuo ?? false)
    }
    var body: some View {
        Form {
            Section("Prescrição") {
                TextField("Medicamento", text: $medicine, axis: .vertical)
                    .disabled(concentration != nil || pharmaceuticalForm != nil || regulatoryCategory != nil)
                if concentration != nil || pharmaceuticalForm != nil || regulatoryCategory != nil {
                    Text("Este item preserva a apresentação e a categoria do catálogo. Para trocar o produto, remova o item e selecione outro medicamento.").font(.footnote).foregroundStyle(.secondary)
                }
                TextField("Posologia", text: $dosage, axis: .vertical)
                TextField("Quantidade", text: $quantity)
                Toggle("Uso contínuo", isOn: $continuous)
            }
            Section("Detalhes opcionais") {
                TextField("Dose", text: $dose); TextField("Frequência", text: $frequency)
                TextField("Duração", text: $duration); TextField("Instruções", text: $instructions, axis: .vertical)
            }
            Section { Button("Aplicar alterações ao item") {
                guard let medicine = medicine.trimmedOrNil, let dosage = dosage.trimmedOrNil else { return }
                onSave(PrescriptionItem(medicamento: medicine, posologia: dosage, quantidade: quantity.trimmedOrNil, usoContinuo: continuous, dose: dose.trimmedOrNil, frequencia: frequency.trimmedOrNil, duracao: duration.trimmedOrNil, instrucoes: instructions.trimmedOrNil, concentracao: concentration, formaFarmaceutica: pharmaceuticalForm, categoriaRegulatoria: regulatoryCategory))
                dismiss()
            }.disabled(medicine.trimmedOrNil == nil || dosage.trimmedOrNil == nil) }
        }.clinicList().navigationTitle("Revisar medicamento").inlineTitle().toolbar { Button("Cancelar") { dismiss() } }
    }
}

struct TeleconsultationView: View {
    let appointment: Appointment
    let patientName: String
    @Environment(AppState.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var room: TelemedicineRoom?
    @State private var roomContext: UUID?
    @State private var preparationID: UUID?
    @State private var isLoading = false
    @State private var error: String?

    var body: some View {
        List {
            Section {
                LabeledContent("Paciente", value: patientName)
                LabeledContent("Criptografia", value: room?.criptografia ?? "A confirmar pelo serviço")
                LabeledContent("Sala", value: room?.status ?? "Ainda não preparada")
            }
            Section {
                if let error { Text(error).foregroundStyle(.red) }
                if TeleconsultationHandoff.isAvailable(in: app.environment) {
                    Button {
                        Task { await prepare() }
                    } label: {
                        if isLoading { ProgressView() } else { Label("Preparar sala segura", systemImage: "video.badge.plus") }
                    }
                    .disabled(isLoading || app.phase != .ready)
                    if handoffURL != nil {
                        Button {
                            guard let url = handoffURL, app.phase == .ready else {
                                clearRoom()
                                error = "Esta sala não está mais disponível. Prepare a sala novamente."
                                return
                            }
                            openURL(url)
                        } label: {
                            Label("Abrir videochamada", systemImage: "arrow.up.right.square")
                        }
                    }
                } else {
                    Label("Videochamada indisponível no ambiente de demonstração", systemImage: "video.slash")
                    Text("Seu agendamento continua salvo na Agenda.").foregroundStyle(.secondary)
                }
            } footer: {
                if TeleconsultationHandoff.isAvailable(in: app.environment) {
                    Text("A videochamada abre no ambiente seguro do AtendeBem. Pode ser necessário entrar novamente na sua conta.")
                }
            }
        }
        .navigationTitle("Teleconsulta")
        .inlineTitle()
        .onChange(of: app.contextID) { _, _ in
            clearRoom()
            preparationID = nil
            isLoading = false
        }
    }

    private var handoffURL: URL? {
        guard let room else { return nil }
        return TeleconsultationHandoff.url(for: room, appointmentID: appointment.id,
            environment: app.environment, preparedContextID: roomContext, currentContextID: app.contextID)
    }

    private func clearRoom() {
        room = nil
        roomContext = nil
    }

    private func prepare() async {
        guard !isLoading else { return }
        clearRoom()
        error = nil
        guard TeleconsultationHandoff.isAvailable(in: app.environment), app.phase == .ready else {
            error = "A videochamada não está disponível nesta sessão. Seu agendamento continua salvo."
            return
        }
        isLoading = true
        let operation = UUID()
        preparationID = operation
        let context = app.contextID
        let client = app.api
        defer {
            if preparationID == operation { isLoading = false; preparationID = nil }
        }
        do {
            let apiContext = await client.requestContextID()
            guard app.contextID == context, app.api === client, preparationID == operation else { return }
            let prepared: TelemedicineRoom = try await client.post(["salas"],
                body: ["agendamentoId": appointment.id], expectedContext: apiContext)
            guard app.contextID == context, app.api === client, app.phase == .ready,
                  preparationID == operation else { return }
            guard TeleconsultationHandoff.url(for: prepared, appointmentID: appointment.id,
                environment: app.environment, preparedContextID: context, currentContextID: app.contextID) != nil else {
                error = "A sala retornada pelo serviço está indisponível. Tente preparar novamente."
                return
            }
            room = prepared
            roomContext = context
        } catch {
            guard app.contextID == context, app.api === client, preparationID == operation else { return }
            self.error = message(for: error)
            await app.checkSession(after: error)
        }
    }
}

private extension String {
    var nilIfBlank: String? {
        let value = trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}
