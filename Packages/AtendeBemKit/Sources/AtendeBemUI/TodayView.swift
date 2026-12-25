import AtendeBemCore
import SwiftUI

struct TodayView: View {
    private enum PresentedForm: String, Identifiable {
        case appointment, patient
        var id: String { rawValue }
    }

    @Environment(AppState.self) private var app
    @Environment(WorkspacePreferences.self) private var preferences
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedAction: ClinicalShortcut?
    @State private var presentedForm: PresentedForm?
    @State private var agenda = RemoteResource<AgendaSnapshot>()
    @State private var agendaContext: UUID?
    @State private var loadedDay: String?
    @State private var currentDate = Date.now
    @State private var isVisible = false
    @State private var showsAllContinuations = false
    @State private var showClinics = false
    @State private var showPreferences = false

    private var day: String { ClinicClock.day(currentDate) }
    private var canReadAgenda: Bool { app.user?.canReadAgenda == true }
    private var showsAgenda: Bool { canReadAgenda && preferences.homeWidgets.contains(.todayAgenda) }
    private var agendaMatchesContext: Bool {
        agendaContext == app.contextID && loadedDay == day && day == ClinicClock.day(.now)
    }
    private var visibleAgenda: AgendaSnapshot? { agendaMatchesContext && canReadAgenda ? agenda.value : nil }
    private var overview: TodayOverview? {
        guard let snapshot = visibleAgenda, let loadedDay else { return nil }
        return TodayOverview(appointments: snapshot.appointments, loadedDay: loadedDay, now: currentDate)
    }
    private var visibleActions: [ClinicalShortcut] {
        preferences.quickActions.filter { $0.isAllowed(for: app.user) }
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    HomeContextHeader(name: app.user?.nome, clinicName: app.clinicName, date: currentDate)
                    Text(showsAgenda && overview?.nextAppointment != nil ? "Próximo atendimento" : "Hoje")
                        .font(.largeTitle.weight(.heavy)).tracking(-1).foregroundStyle(Brand.ink)
                }.listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            }
            if showsAgenda { nextAppointment }
            if showsAgenda, app.user?.canConfirmAppointment == true,
               let snapshot = visibleAgenda, let overview, !overview.pendingAppointments.isEmpty {
                Section("Precisa de você") {
                    ForEach(overview.pendingAppointments) { pending in
                        NavigationLink { appointmentDetail(pending, snapshot: snapshot) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(snapshot.patientNames[pending.pacienteId] ?? "Nome indisponível").font(.headline)
                                Text("Agendamento pendente · " + (pending.startDate.map { ClinicClock.time($0) } ?? "Horário indisponível"))
                                    .font(.subheadline).foregroundStyle(Brand.muted)
                            }.padding(.vertical, 8).accessibilityElement(children: .combine)
                        }.accessibilityIdentifier("home.pending")
                    }
                }.textCase(nil)
            }
            consultationContinuations
            if preferences.homeWidgets.contains(.clinicalShortcuts), !visibleActions.isEmpty {
                Section("Ações frequentes") {
                    HomeActionGrid(actions: visibleActions, selectedAction: $selectedAction)
                }
            }
            if canReadAgenda && (showsAgenda || preferences.homeWidgets.contains(.waitingQueue)) { agendaActions }
            if app.user?.containsAnyRole(["recepcao"]) == true { receptionActions }
            if app.user?.canUseLARI == true && !(preferences.homeWidgets.contains(.clinicalShortcuts) && visibleActions.contains(.lari)) {
                Section {
                    NavigationLink { LARIChatView() } label: {
                        HomeLARILabel(financialOnly: app.user?.canReadFinancialReports == true && app.user?.canReadClinicalData != true)
                    }.accessibilityIdentifier("home.lariAssistant")
                }
            }
            if app.user?.canReadFinancialReports == true { managementActions }
            if !canReadAgenda && app.user?.canReadClinicalData != true && app.user?.canReadFinancialReports != true {
                Section {
                    Text("As áreas disponíveis respeitam seu perfil nesta clínica.").foregroundStyle(.secondary)
                    NavigationLink("Ver minha conta") { AccountView() }
                }
            }
        }
        .clinicList()
        .navigationTitle("Hoje").inlineTitle()
        #if os(iOS)
        .listSectionSpacing(18)
        #endif
        .navigationDestination(item: $selectedAction) { action in
            if action == .lari { LARIChatView() }
            else { PatientsView(action: action) }
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 9) { ClinicMark(width: 32).accessibilityHidden(true); Text("AtendeBem").font(.headline.weight(.heavy)).foregroundStyle(Brand.ink) }
            }
            ToolbarItemGroup(placement: .automatic) {
                NavigationLink { MoreView() } label: { Label("Buscar uma função", systemImage: "magnifyingglass") }
                NavigationLink { AccountView() } label: { Label("Minha conta", systemImage: "person.crop.circle") }
                Menu {
                    if app.clinics.count > 1 {
                        Button { showClinics = true } label: { Label("Trocar clínica", systemImage: "building.2") }
                    }
                    Button { showPreferences = true } label: { Label("Personalizar início", systemImage: "slider.horizontal.3") }
                } label: { Label("Opções", systemImage: "ellipsis") }
            }
        }
        .navigationDestination(isPresented: $showClinics) { ClinicsView() }
        .navigationDestination(isPresented: $showPreferences) { WorkspaceCustomizationView() }
        .sheet(item: $presentedForm) { form in
            NavigationStack {
                switch form {
                case .appointment: AppointmentForm { Task { await refresh() } }
                case .patient: PatientForm { Task { await refresh() } }
                }
            }
        }
        .refreshable { await refresh() }
        .onAppear { currentDate = .now; isVisible = true }
        .onDisappear { isVisible = false }
        .task(id: "\(scenePhase)-\(isVisible)") { await keepClockCurrent() }
        .task(id: "\(app.contextID)-\(day)-\(scenePhase)-\(isVisible)-\(showsAgenda)") {
            guard scenePhase == .active, isVisible, showsAgenda else { return }
            let context = app.contextID
            let requestedDay = day
            await refresh()
            while !Task.isCancelled, app.contextID == context, showsAgenda,
                  let interval = AgendaRefreshPolicy.pollingInterval(day: requestedDay, now: .now,
                      isVisible: isVisible, isActive: scenePhase == .active) {
                do { try await Task.sleep(for: .seconds(interval)) } catch { return }
                guard !Task.isCancelled, app.contextID == context, day == requestedDay, showsAgenda,
                      AgendaRefreshPolicy.pollingInterval(day: requestedDay, now: .now,
                          isVisible: isVisible, isActive: scenePhase == .active) != nil else { return }
                await refresh()
            }
        }
        .onChange(of: app.contextID) { _, _ in
            selectedAction = nil; presentedForm = nil
            showsAllContinuations = false
            agenda.clear(); agendaContext = nil; loadedDay = nil
        }
    }

    @ViewBuilder private var consultationContinuations: some View {
        if app.user?.canReadClinicalData == true && !app.consultations.continuations.isEmpty {
            Section {
                if let session = app.consultations.continuations.first {
                    continuation(session)
                }
                if app.consultations.continuations.count > 1 {
                    DisclosureGroup(isExpanded: $showsAllContinuations) {
                        ForEach(Array(app.consultations.continuations.dropFirst())) { session in
                            continuation(session)
                        }
                    } label: {
                        Text("Ver outras consultas para retomar (\(app.consultations.continuations.count - 1))")
                            .font(.subheadline)
                    }
                    .accessibilityIdentifier("home.otherContinuations")
                }
            } header: { Text("Continue de onde parou") } footer: {
                Text("Retomar abre as anotações desta sessão. Salve as alterações antes de fechar o app, sair da conta ou trocar de clínica.")
            }
        }
    }

    private func continuation(_ session: ConsultationSessionStore.Entry) -> some View {
        NavigationLink { ContinueConsultationView(sessionID: session.id) } label: {
            HomeContinuationLabel(session: session)
        }
        .disabled(session.workflow.isBusy)
        .accessibilityHint("Abre as anotações desta consulta sem enviar ou confirmar uma evolução.")
        .accessibilityIdentifier("consultation.resume.\(session.id)")
    }

    @ViewBuilder private var nextAppointment: some View {
        Section {
            if let snapshot = visibleAgenda, let overview {
                if let appointment = overview.nextAppointment {
                    NavigationLink {
                        appointmentDetail(appointment, snapshot: snapshot)
                    } label: {
                        HomeAppointmentFocus(appointment: appointment, patientName: snapshot.patientNames[appointment.pacienteId])
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden)
                    .accessibilityIdentifier("home.nextAppointment")
                    if let confirmation = AppointmentConfirmationState.resolve(appointment) {
                        Label(confirmation.label, systemImage: "calendar.badge.clock")
                            .font(.subheadline).foregroundStyle(Brand.muted)
                    }
                    if app.user?.canReadPatients == true {
                        NavigationLink { PatientDetailView(id: appointment.pacienteId) } label: {
                            Label("Conferir ficha do paciente", systemImage: "person.text.rectangle")
                        }
                        .accessibilityHint("Abre a ficha de \(snapshot.patientNames[appointment.pacienteId] ?? "quem está neste agendamento") para conferir os dados disponíveis ao seu perfil.")
                        .accessibilityIdentifier("home.nextPatient")
                    }
                } else {
                    HomeAgendaEmptyState(hasAppointments: !snapshot.appointments.isEmpty,
                                         hasUnusableAppointments: overview.hasUnusableAppointments)
                }
                if snapshot.namesUnavailable || snapshot.appointments.contains(where: { snapshot.patientNames[$0.pacienteId] == nil }) {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Identificação parcialmente disponível", systemImage: "person.crop.circle.badge.exclamationmark")
                            .font(.subheadline.weight(.medium))
                        Text("Alguns nomes não foram carregados. Abra o agendamento para conferir o paciente ou tente atualizar.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if agenda.error == nil {
                        Button("Atualizar identificação dos pacientes") { Task { await refresh() } }
                            .disabled(agenda.isLoading)
                            .accessibilityIdentifier("home.retryPatientNames")
                    }
                }
                if overview.hasUnusableAppointments {
                    Text("Alguns registros não puderam ser incluídos nesta prévia. Confira a agenda completa.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            ConnectionState(updatedAt: visibleAgenda == nil ? nil : agenda.updatedAt,
                            error: agendaMatchesContext ? agenda.error : nil, isLoading: agenda.isLoading)
            if agendaMatchesContext && agenda.error != nil {
                Button("Atualizar agenda") { Task { await refresh() } }
                    .disabled(agenda.isLoading)
            }
        }
    }

    private var agendaActions: some View {
        Section("Agenda e fila") {
            if showsAgenda && app.user?.canConfirmAppointment == true && app.user?.containsAnyRole(["recepcao"]) != true {
                Button { presentedForm = .appointment } label: { Label("Agendar atendimento", systemImage: "calendar.badge.plus") }
                    .accessibilityIdentifier("home.createAppointment")
            }
            NavigationLink { OperationalQueueView(day: day) } label: {
                Label("Ver quem já chegou", systemImage: "person.2")
            }
            .accessibilityHint("Abre a sala de espera com a ordem informada pela clínica.")
            .accessibilityIdentifier("home.waitingRoom")
            if !preferences.destinations.contains(.agenda) {
                NavigationLink { AgendaView() } label: { Label("Ver agenda completa", systemImage: "calendar") }
                    .accessibilityIdentifier("home.fullAgenda")
            }
        }
    }

    private var receptionActions: some View {
        Section("Recepção") {
            if app.user?.canConfirmAppointment == true {
                Button { presentedForm = .appointment } label: { Label("Agendar atendimento", systemImage: "calendar.badge.plus") }
                    .accessibilityIdentifier("home.createAppointment")
            }
            if app.user?.canCreatePatient == true {
                Button { presentedForm = .patient } label: { Label("Cadastrar paciente", systemImage: "person.badge.plus") }
            }
        }
    }

    private var managementActions: some View {
        Section("Gestão da clínica") {
            NavigationLink { FinancialDashboardView() } label: { Label("Financeiro", systemImage: "chart.line.uptrend.xyaxis") }
            if app.user?.canReadReports == true {
                NavigationLink { ReportsView() } label: { Label("Relatórios", systemImage: "chart.bar.xaxis") }
            }
        }
    }

    private func appointmentDetail(_ appointment: Appointment, snapshot: AgendaSnapshot) -> some View {
        AppointmentDetailView(id: appointment.id, patientName: snapshot.patientNames[appointment.pacienteId],
                              expectedPatientID: appointment.pacienteId, expectedProfessionalID: appointment.profissionalId)
    }

    private func refresh() async {
        guard !Task.isCancelled, scenePhase == .active, isVisible, app.phase == .ready, canReadAgenda else { return }
        guard showsAgenda else { return }
        let today = ClinicClock.day(.now)
        let reset = agendaContext != app.contextID || loadedDay != today
        agendaContext = app.contextID
        loadedDay = today
        await agenda.load(reset: reset, app: app) { try await ClinicalService(api: app.api).agenda(day: today) }
    }

    private func keepClockCurrent() async {
        while !Task.isCancelled, scenePhase == .active, isVisible {
            let now = Date.now
            currentDate = now
            guard let untilMidnight = AgendaRefreshPolicy.secondsUntilNextClinicDay(now: now,
                isVisible: isVisible, isActive: scenePhase == .active) else { return }
            do { try await Task.sleep(for: .seconds(min(15, untilMidnight))) } catch { return }
        }
    }
}
