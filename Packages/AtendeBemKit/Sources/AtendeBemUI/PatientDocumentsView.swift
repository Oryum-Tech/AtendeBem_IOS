import AtendeBemCore
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

struct PatientDocumentsView: View {
    let patient: Patient
    @Environment(AppState.self) private var app
    @State private var prescriptions = RemoteResource<[ClinicalDocumentSnapshot]>()
    @State private var certificates = RemoteResource<[ClinicalDocumentSnapshot]>()
    @State private var exams = RemoteResource<[ClinicalDocumentSnapshot]>()
    @State private var selectedKind: ClinicalDocumentKind?
    @State private var onlyMineToSign = false
    @State private var search = ""

    private var documents: [ClinicalDocumentSnapshot] {
        (prescriptions.value ?? []) + (certificates.value ?? []) + (exams.value ?? [])
    }
    private var visible: [ClinicalDocumentSnapshot] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return documents.filter { document in
            (selectedKind == nil || document.kind == selectedKind)
            && (!onlyMineToSign || app.user.map { document.canSign(user: $0) } == true)
            && (query.isEmpty || (document.title + " " + document.detail + " " + document.statusLabel).localizedStandardContains(query))
        }
    }
    private var incomplete: Bool { prescriptions.error != nil || certificates.error != nil || exams.error != nil }
    private var loading: Bool { prescriptions.isLoading || certificates.isLoading || exams.isLoading }
    var body: some View {
        List {
            Section {
                Text(patient.nome).font(.headline)
                Text(app.clinicName).font(.subheadline).foregroundStyle(.secondary)
            }
            Section {
                Picker("Tipo de documento", selection: $selectedKind) {
                    Text("Todos").tag(Optional<ClinicalDocumentKind>.none)
                    ForEach(ClinicalDocumentKind.allCases) { Text($0.title).tag(Optional($0)) }
                }
                Toggle("Meus rascunhos", isOn: $onlyMineToSign)
            } footer: { Text("Abra um documento para revisar seu conteúdo, consultar o PDF e conferir a assinatura.") }
            if app.user?.canPrescribe == true {
                Section { NavigationLink { ProfessionalCertificateView() } label: { Label("Meu certificado digital", systemImage: "signature") } }
            }
            if app.user.map(ExternalExamPolicy.canReceive) == true {
                Section {
                    NavigationLink { PatientExamsView(patient: patient) } label: {
                        Label("Exames e resultados recebidos", systemImage: "cross.vial")
                    }
                } footer: { Text("Receba exames externos, anexe laudos e abra resultados deste paciente.") }
            }
            if app.user?.canPrescribe == true { sourceStatus("Receitas", resource: prescriptions) }
            if app.user?.canIssueDocument == true { sourceStatus("Atestados e declarações", resource: certificates) }
            sourceStatus("Exames", resource: exams)
            Section {
                Text("\(visible.count) de \(documents.count) documentos carregados").font(.subheadline).foregroundStyle(.secondary)
                if incomplete { Label("A lista está parcial. Uma fonte não respondeu.", systemImage: "exclamationmark.circle").foregroundStyle(.orange) }
                if visible.isEmpty && !loading {
                    ContentUnavailableView("Nenhum documento neste recorte", systemImage: "doc.text.magnifyingglass", description: Text(incomplete ? "Tente atualizar as fontes indisponíveis." : "Altere os filtros ou crie um documento durante o atendimento."))
                }
                if selectedKind != nil || onlyMineToSign || !search.isEmpty {
                    Button("Limpar filtros") { selectedKind = nil; onlyMineToSign = false; search = "" }
                }
                ForEach(visible) { document in
                    NavigationLink {
                        if document.kind == .exam {
                            ExternalExamDetailView(patient: patient, examID: document.serverID)
                        } else {
                            ClinicalDocumentDetailView(patient: patient, kind: document.kind, documentID: document.serverID)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(document.title).font(.headline)
                            Text(document.statusLabel).font(.subheadline)
                            Text(document.signatureLabel).font(.caption).foregroundStyle(.secondary)
                            if let date = document.date { Text(date).font(.caption).foregroundStyle(.secondary) }
                        }.padding(.vertical, 4)
                    }
                }
            }
        }.clinicList().navigationTitle("Documentos do paciente").inlineTitle()
            .searchable(text: $search, prompt: "Buscar nos documentos")
            .task { await load() }.refreshable { await load() }
    }
    private func sourceStatus(_ title: String, resource: RemoteResource<[ClinicalDocumentSnapshot]>) -> some View {
        Section {
            ConnectionState(updatedAt: resource.updatedAt, error: resource.error, isLoading: resource.isLoading)
            if resource.error != nil { Button("Atualizar \(title.lowercased())") { Task { await load() } }.disabled(loading) }
        } header: { Text(title) }
    }
    private func load() async {
        guard let user = app.user else { return }
        async let a: Void = loadPrescriptions(user)
        async let b: Void = loadCertificates(user)
        async let c: Void = exams.load(app: app) { try await ClinicalDocuments.list(api: app.api, kind: .exam, patientID: patient.id) }
        _ = await (a, b, c)
    }
    private func loadPrescriptions(_ user: User) async {
        guard user.canPrescribe else { return }
        await prescriptions.load(app: app) { try await ClinicalDocuments.list(api: app.api, kind: .prescription, patientID: patient.id) }
    }
    private func loadCertificates(_ user: User) async {
        guard user.canIssueDocument else { return }
        await certificates.load(app: app) { try await ClinicalDocuments.list(api: app.api, kind: .certificate, patientID: patient.id) }
    }
}

struct ClinicalDocumentDetailView: View {
    let patient: Patient
    let kind: ClinicalDocumentKind
    let documentID: String
    var existingReview: DocumentReview? = nil
    var newExam: ClinicalDocumentSnapshot? = nil
    var reviewedAllergies: [Allergy]? = nil
    @Environment(AppState.self) private var app
    @State private var review: DocumentReview?
    private struct DispatchChoice: Identifiable {
        let document: ClinicalDocumentSnapshot
        let contact: PrescriptionDeliveryReview
        let id, address: String
    }
    @State private var dispatchChoice: DispatchChoice?
    @State private var editingPatientAddress = false

    var body: some View {
        List {
            Section {
                if kind == .prescription {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(patient.nome + " · " + app.clinicName).font(.subheadline.bold()).foregroundStyle(Brand.muted)
                        Text("Receituário").font(.largeTitle.weight(.heavy)).tracking(-1).foregroundStyle(Brand.ink)
                    }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                } else {
                    Text(patient.nome).font(.headline)
                    Label(app.clinicName, systemImage: "building.2").foregroundStyle(.secondary)
                }
            }
            if let review {
                if let document = review.document {
                    if kind == .prescription, let reviewedAllergies {
                        Section("Alergias consultadas ao preparar") {
                            if reviewedAllergies.isEmpty { Text("Sem registros. Confirme com o paciente.") }
                            ForEach(Array(reviewedAllergies.enumerated()), id: \.offset) { _, item in
                                Text(item.substancia + " · " + item.severidade).bold()
                                Text(item.fonte?.trimmedOrNil ?? "Fonte não informada").font(.caption)
                                if item.anafilaxia == true { Text("Histórico de anafilaxia").foregroundStyle(.red) }
                            }
                        }
                    }
                    summary(document, review)
                    content(document, review)
                    if let reason = review.signingUnavailableReason {
                        Section {
                            Label("Assinatura indisponível", systemImage: "lock")
                            Text(reason).font(.footnote).foregroundStyle(.secondary)
                        }
                    } else if document.canSign(user: review.user), review.outcome != .uncertain {
                        confirmation(document, review)
                    }
                    if kind == .prescription && document.dispatchAllowed {
                        Section("Envio da receita assinada") {
                            if review.prescriptionDelivery == .succeeded {
                                Label("Na fila de envio · entrega sem confirmação", systemImage: "clock")
                            } else if review.prescriptionDelivery == .uncertain {
                                Text("Resultado desconhecido. Confira o histórico antes de repetir.")
                            } else if review.canDispatchPrescription, let contact = review.delivery {
                                let action = document.dispatchCount == 0 ? "Enviar" : "Reenviar"
                                if let email = contact.email {
                                    Button(action + " por e-mail") { dispatchChoice = DispatchChoice(document:document,contact:contact,id:"email",address:email) }
                                }
                                if let phone = contact.phone {
                                    Button(action + " por WhatsApp") { dispatchChoice = DispatchChoice(document:document,contact:contact,id:"whatsapp",address:phone) }
                                }
                            }
                        }
                        .alert(item: $dispatchChoice) { choice in
                            Alert(title: Text("Confirmar envio sem nova assinatura?"),
                                  message: Text(choice.contact.name + " · " + choice.address),
                                  primaryButton: .default(Text("Confirmar envio")) {
                                    Task {
                                        await review.dispatchPrescription(choice.document,to:choice.contact,channel:choice.id)
                                        await recoverSessionIfNeeded()
                                    }
                                  }, secondaryButton: .cancel(Text("Cancelar")))
                        }
                    }
                    if kind == .exam {
                        if let newExam {
                            examDelivery(newExam, review)
                        }
                        if app.user.map(ExternalExamPolicy.canReceive) == true {
                            Section {
                                NavigationLink { ExternalExamDetailView(patient: patient, examID: documentID) } label: {
                                    Label("Consultar e anexar resultados", systemImage: "paperclip")
                                }
                            }
                        }
                    }
                }
                Section {
                    ConnectionState(updatedAt: review.updatedAt, error: review.error, isLoading: review.busy)
                    if review.outcome == .uncertain {
                        Text("Assinatura sem confirmação. Consulte a situação antes de qualquer outra ação.").foregroundStyle(.orange)
                    }
                    Button(review.outcome == .uncertain ? "Consultar assinatura" : "Atualizar documento") {
                        Task { await review.load(); await recoverSessionIfNeeded() }
                    }.disabled(review.busy)
                } footer: {
                    Text("A atualização só consulta o documento. Não repete a assinatura ou o envio.")
                }
                if kind == .prescription, let error = review.error, error.localizedCaseInsensitiveContains("endereço completo") {
                    Section {
                        if error.localizedCaseInsensitiveContains("endereço completo do paciente") {
                            Button { editingPatientAddress = true } label: { Label("Preencher endereço do paciente", systemImage: "house") }
                                .disabled(app.user?.canEditPatient != true)
                        }
                        if error.localizedCaseInsensitiveContains("endereço completo do prescritor") {
                            NavigationLink { ClinicSettingsView() } label: { Label("Preencher endereço da clínica", systemImage: "building.2") }
                        }
                    } header: { Text("Completar dados exigidos pela farmácia") } footer: {
                        Text("Depois de salvar, toque em Atualizar documento e assine de novo.")
                    }
                }
            } else { ProgressView("Abrindo documento…") }
        }
        .clinicList()
        .navigationTitle(review?.canSign == true ? "Revisar e assinar" : "Documento")
        .inlineTitle().tint(Brand.accent)
        .navigationBarBackButtonHidden(review?.busy == true)
        .interactiveDismissDisabled(review?.busy == true)
        .task {
            guard review == nil, let user = app.user else { return }
            let scope = app.contextID
            let context = await app.api.requestContextID()
            guard scope == app.contextID, !Task.isCancelled else { return }
            let model = existingReview ?? DocumentReview(api: app.api, context: context, kind: kind,
                documentID: documentID, patientID: patient.id, user: user, isContextCurrent: { app.contextID == scope })
            review = model
            await model.load()
            await recoverSessionIfNeeded()
        }
        .onChange(of: app.contextID) { _, _ in review?.invalidate() }
        .sheet(isPresented: $editingPatientAddress) {
            NavigationStack { PatientAddressEditor(patientID: patient.id) }
        }
    }

    private func summary(_ document: ClinicalDocumentSnapshot, _ review: DocumentReview) -> some View {
        Section {
            LabeledContent("Documento", value: document.statusLabel)
            Label(document.signatureLabel, systemImage: "signature").font(.subheadline)
            if kind == .exam, newExam != nil {
                switch review.examDelivery {
                case .ready: Text("Envio separado da emissão").foregroundStyle(.secondary)
                case .sending: ProgressView("Solicitando envio…")
                case .succeeded: Label("Envio na fila. Entrega ainda sem confirmação.", systemImage: "paperplane").foregroundStyle(Brand.accent)
                case .uncertain: Label("Envio sem confirmação. Confira com a recepção antes de repetir.", systemImage: "exclamationmark.triangle")
                }
            } else if kind == .certificate || (kind == .prescription && document.signature != nil) {
                Label(kind == .prescription ? document.dispatchLabel : "Entrega ao paciente sem confirmação nesta tela", systemImage: "paperplane").font(.subheadline)
            }
            DisclosureGroup("Dados do documento") {
                LabeledContent("Identificador", value: documentID).textSelection(.enabled)
                if let date = document.date { LabeledContent("Data informada", value: date) }
                if let signature = document.signature, signature.padrao == "ICP-Brasil" {
                    LabeledContent("Verificação", value: signature.codigoVerificacao).textSelection(.enabled)
                }
            }
        } header: { Text(document.title) }
    }

    private func content(_ document: ClinicalDocumentSnapshot, _ review: DocumentReview) -> some View {
        Section {
            Text(review.reviewDetail.isEmpty ? "Conteúdo em texto indisponível. Confira o PDF." : review.reviewDetail)
                .textSelection(.enabled)
            if kind == .prescription && document.status == "rascunho" {
                Text("O PDF fica disponível após a assinatura.").font(.footnote).foregroundStyle(.secondary)
            } else if document.canOpenPDF {
                NavigationLink { DocumentPDFView(path: [kind.rawValue, documentID, "pdf"], title: document.title) } label: {
                    Label("Abrir PDF", systemImage: "doc.richtext")
                }
            } else if kind == .exam {
                Text("Este exame não tem PDF de requisição. Consulte os arquivos dos resultados.").font(.footnote)
            }
        } header: { Text(review.hasCompletePrescriptionPayload ? "Receita preparada agora" : "Conteúdo") }
        footer: {
            if kind != .prescription {
                Text("Confira também o PDF, se disponível. Ele pode incluir mais informações que este resumo.")
            } else if !review.hasCompletePrescriptionPayload {
                Text("O histórico pode omitir orientações e justificativas de alergia.")
            }
        }
    }

    private func confirmation(_ document: ClinicalDocumentSnapshot, _ review: DocumentReview) -> some View {
        let delivery = review.delivery
        let sends = kind == .prescription && delivery?.hasDestination == true
        return Section {
            if let delivery {
                Text(delivery.name).font(.headline)
                if let phone = delivery.phone { LabeledContent("WhatsApp", value: phone) }
                if let email = delivery.email { LabeledContent("E-mail", value: email) }
                if !delivery.hasDestination { Text("Sem contato cadastrado. Ao assinar, você poderá obter o PDF.") }
            }
            Text(sends
                ? "Confira o paciente, o conteúdo e os contatos. Ao confirmar, você autoriza a assinatura com seu certificado e solicita o envio pelos canais cadastrados."
                : "Confira o paciente e o conteúdo. Ao confirmar, você autoriza a assinatura com seu certificado.")
                .font(.subheadline)
            Button {
                Task {
                    guard review.document == document, review.delivery == delivery, review.canSign else { return }
                    await review.sign()
                    await recoverSessionIfNeeded()
                }
            } label: {
                Text(sends ? "Confirmar assinatura e envio" : "Confirmar assinatura")
                    .font(.headline).multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(red: 0, green: 0.39, blue: 0.26)).foregroundStyle(.white)
            .disabled(!review.canSign || review.reviewDetail.isEmpty)
            .accessibilityIdentifier("document.confirmSignature")
        } header: { Text("Confirmação do profissional") }
        footer: { Text("Vamos conferir os dados novamente antes de assinar. Se mudarem, revise a nova versão.") }
    }

    @ViewBuilder private func examDelivery(_ issued: ClinicalDocumentSnapshot, _ review: DocumentReview) -> some View {
        let contact = PrescriptionDeliveryReview(patient)
        if review.canSendExam(issued: issued, contact: contact) {
            Section {
                if let phone = contact.phone {
                    Button("Enviar por WhatsApp para " + phone) { requestDelivery(["whatsapp"], issued, contact, review) }
                }
                if let email = contact.email {
                    Button("Enviar por e-mail para " + email) { requestDelivery(["email"], issued, contact, review) }
                }
                if contact.phone != nil && contact.email != nil {
                    Button("Enviar pelos dois canais") { requestDelivery(["whatsapp", "email"], issued, contact, review) }
                }
            } header: { Text("Enviar pedido assinado") }
            footer: { Text("Confira o destino. Ao tocar, você solicita o envio deste pedido uma única vez.") }
        } else if !contact.hasDestination {
            Section { Text("Nenhum contato cadastrado para o envio. Você pode abrir o PDF do pedido.") }
        }
    }

    private func requestDelivery(_ channels: [String], _ issued: ClinicalDocumentSnapshot,
                                 _ contact: PrescriptionDeliveryReview, _ review: DocumentReview) {
        Task {
            await review.sendExam(issued: issued, contact: contact, channels: channels)
            await recoverSessionIfNeeded()
        }
    }
    private func recoverSessionIfNeeded() async {
        if !(await app.api.hasSession()) { await app.checkSession(after: APIError.sessionExpired) }
    }
}

struct DocumentPDFView: View {
    let path: [String]
    let title: String
    @Environment(AppState.self) private var app
    @State private var resource = RemoteResource<Data>()
    @State private var sharingEnabled = false
    var body: some View {
        Group {
            if let data = resource.value { NativePDF(data: data).id(resource.updatedAt) }
            else if let error = resource.error {
                RetryState(title: "Não foi possível abrir o PDF", detail: error) { Task { await load() } }
            } else { ProgressView("Carregando documento…") }
        }.navigationTitle(title).inlineTitle().task { await load() }
            .toolbar {
                if let data = resource.value {
                    if sharingEnabled {
                        ShareLink(item: SharedClinicalPDF(data: data), preview: SharePreview("Documento clínico")) {
                            Label("Compartilhar PDF", systemImage: "square.and.arrow.up")
                        }
                    } else {
                        Button { sharingEnabled = true } label: { Label("Opções do PDF", systemImage: "square.and.arrow.up") }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if sharingEnabled {
                    Text("Este PDF contém informações de saúde. Confira o destinatário e compartilhe somente com autorização. A cópia enviada ficará fora do AtendeBem.")
                        .font(.footnote).padding().frame(maxWidth: .infinity).background(.regularMaterial)
                }
            }
    }
    private func load() async {
        await resource.load(app: app) {
            let data = try await app.api.pdf(path)
            guard let document = PDFDocument(data: data), document.pageCount > 0 else { throw APIError.invalidResponse }
            return data
        }
    }
}

private struct SharedClinicalPDF: Transferable {
    let data: Data
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .pdf) { $0.data }
            .suggestedFileName("documento-atendebem.pdf")
    }
}

// PDF bytes remain in memory; opening a document does not export it to Files or iCloud.
#if os(iOS)
struct NativePDF: UIViewRepresentable {
    let data: Data
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView(); view.autoScales = true; view.document = PDFDocument(data: data); return view
    }
    func updateUIView(_ view: PDFView, context: Context) {}
}
#elseif os(macOS)
struct NativePDF: NSViewRepresentable {
    let data: Data
    func makeNSView(context: Context) -> PDFView {
        let view = PDFView(); view.autoScales = true; view.document = PDFDocument(data: data); return view
    }
    func updateNSView(_ view: PDFView, context: Context) {}
}
#endif


/// The clinical API scopes document access to one explicitly chosen patient.
private struct PrescriptionInboxData: Sendable {
    let patient: Patient
    let documents: [ClinicalDocumentSnapshot]
}

struct PatientPrescriptionInbox: View {
    let patientID: String
    @Environment(AppState.self) private var app
    @State private var inbox = RemoteResource<PrescriptionInboxData>()

    var body: some View {
        Group {
            if let user = app.user, user.canReadClinicalData && user.canReadPatients && user.canPrescribe {
                List {
                    if inbox.isLoading || inbox.error != nil {
                        Section {
                            ConnectionState(updatedAt: inbox.updatedAt, error: inbox.error, isLoading: inbox.isLoading)
                            if inbox.error != nil {
                                Button("Atualizar receitas") { Task { await load() } }.disabled(inbox.isLoading)
                            }
                        }
                    }
                    if let data = inbox.value, data.patient.id == patientID {
                        let pending = data.documents.filter { $0.canSign(user: user) }
                        let other = data.documents.filter { !$0.canSign(user: user) }
                        Section {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(data.patient.nome).font(.subheadline.bold()).foregroundStyle(Brand.muted)
                                Text("Receitas").font(.largeTitle.weight(.heavy)).tracking(-1).foregroundStyle(Brand.ink)
                            }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                        }
                        Section("Esperando você") {
                            if pending.isEmpty {
                                Text("Nenhum rascunho seu para revisar.").foregroundStyle(Brand.muted)
                            }
                            ForEach(pending) { row($0, patient: data.patient, pending: true) }
                        }.textCase(nil)
                        if !other.isEmpty {
                            Section("Histórico") {
                                ForEach(other) { row($0, patient: data.patient, pending: false) }
                            }.textCase(nil)
                        }
                        Section {
                            NavigationLink { PrescriptionForm(patient: data.patient) } label: {
                                Label("Nova receita", systemImage: "plus").font(.headline)
                                    .frame(maxWidth: .infinity, minHeight: 56)
                                    .foregroundStyle(.white).background(Brand.secondary, in: RoundedRectangle(cornerRadius: 18))
                            }.accessibilityIdentifier("rx.new")
                        }
                    }
                }.clinicList().refreshable { await load() }
                    .task(id: app.contextID) { await load() }
            } else { RestrictedState() }
        }.navigationTitle("Receitas").inlineTitle()
    }

    private func row(_ document: ClinicalDocumentSnapshot, patient: Patient, pending: Bool) -> some View {
        NavigationLink {
            ClinicalDocumentDetailView(patient: patient, kind: .prescription, documentID: document.serverID)
        } label: {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { description(document); Spacer(); status(document, pending) }
                VStack(alignment: .leading, spacing: 10) { description(document); status(document, pending) }
            }.padding(.vertical, 9)
        }.accessibilityIdentifier(pending ? "rx.review" : "rx.history")
    }

    private func description(_ document: ClinicalDocumentSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(document.title).font(.headline).foregroundStyle(Brand.ink)
            Text(document.signatureLabel).font(.footnote)
            if document.signature != nil {
                Text(document.dispatchLabel).font(.caption).foregroundStyle(Brand.muted)
            }
            if let date = document.date, let instant = ClinicClock.parseInstant(date) {
                Text(instant, format: .dateTime.day().month().year().hour().minute())
                    .environment(\.timeZone, ClinicClock.timeZone).font(.footnote).foregroundStyle(Brand.muted)
            }
        }
    }

    private func status(_ document: ClinicalDocumentSnapshot, _ pending: Bool) -> some View {
        Text(pending ? "Revisar" : document.statusLabel)
            .font(.footnote.bold()).padding(.horizontal, pending ? 20 : 10).frame(minHeight: pending ? 44 : 30)
            .foregroundStyle(pending ? Color.white : Brand.ink)
            .background(pending ? Brand.secondary : Brand.soft, in: Capsule())
    }

    private func load() async {
        guard let user = app.user, user.canReadPatients && user.canReadClinicalData && user.canPrescribe else {
            inbox.clear(); return
        }
        let context = app.contextID
        await inbox.load(reset: true, app: app) {
            let patient: Patient = try await app.api.get(["pacientes", patientID])
            try Task.checkCancellation()
            guard context == app.contextID, app.user?.id == user.id, app.user?.canPrescribe == true,
                  patient.id == patientID, !patient.nome.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw APIError.invalidResponse }
            let items = try await ClinicalDocuments.list(api: app.api, kind: .prescription, patientID: patientID)
            return PrescriptionInboxData(patient: patient, documents: items)
        }
    }
}

/// Abre o cadastro completo do paciente para editar (inclusive o endereço) a partir
/// de um documento. A lista de documentos traz só o resumo do paciente; sem o
/// cadastro completo o formulário não teria o endereço já salvo para conferir.
struct PatientAddressEditor: View {
    let patientID: String
    @Environment(AppState.self) private var app
    @State private var resource = RemoteResource<Patient>()
    var body: some View {
        Group {
            if let patient = resource.value { PatientForm(patient: patient) {} }
            else if let error = resource.error {
                RetryState(title: "Não foi possível abrir o cadastro", detail: error) { Task { await load() } }
            } else { ProgressView("Abrindo cadastro…") }
        }.task { await load() }
    }
    private func load() async {
        await resource.load(app: app) { try await app.api.get(["pacientes", patientID]) }
    }
}
