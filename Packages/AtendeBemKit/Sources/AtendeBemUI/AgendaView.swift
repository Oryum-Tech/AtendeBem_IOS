import AtendeBemCore
import SwiftUI

struct AgendaView: View {
    private enum DisplayMode: String, CaseIterable, Identifiable {
        case day = "Dia", list = "Lista", week = "Semana"
        var id: String { rawValue }
    }
    @Environment(AppState.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var day = Date.now
    @State private var currentDate = Date.now
    @State private var isVisible = false
    @State private var showCreate = false
    @State private var displayMode = DisplayMode.list
    @State private var search = ""
    @State private var resource = RemoteResource<AgendaSnapshot>()
    @State private var typeCatalog = RemoteResource<AppointmentTypeCatalog>()
    @State private var weeklyResource = RemoteResource<WeeklyAgendaSnapshot>()
    @State private var dailyContext: UUID?
    @State private var loadedDayKey: String?
    @State private var weeklyContext: UUID?
    @State private var catalogContext: UUID?
    private var dayKey: String { ClinicClock.day(day) }
    private var week: AgendaWeek { AgendaWeek(containing: day) }
    private var isWeekly: Bool { displayMode == .week }
    private var active: Bool { scenePhase == .active }
    private var isCurrentDay: Bool { dayKey == ClinicClock.day(currentDate) }
    private var visibleDay: AgendaSnapshot? { dailyContext == app.contextID && loadedDayKey == dayKey ? resource.value : nil }
    private var visibleWeek: WeeklyAgendaSnapshot? {
        guard weeklyContext == app.contextID, weeklyResource.value?.week.id == week.id else { return nil }
        return weeklyResource.value
    }
    private var visibleCatalog: AppointmentTypeCatalog? { catalogContext == app.contextID ? typeCatalog.value : nil }
    private var searchTerm: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var choosingDay = false

    private var modePicker: some View {
        Picker("Visualização", selection: $displayMode) {
            ForEach(DisplayMode.allCases) { mode in Text(mode.rawValue).tag(mode) }
        }.accessibilityIdentifier("agenda.displayMode")
    }

    var body: some View {
        Group {
            if app.user?.canReadAgenda == true {
                List {
                    Section {
                        Button { choosingDay = true } label: {
                            AgendaDateLabel(date: day)
                        }.buttonStyle(.plain)
                            .accessibilityIdentifier("agenda.day")
                            .accessibilityHint("Escolher outra data")
                        if typeSize.isAccessibilitySize {
                            modePicker.pickerStyle(.menu)
                        } else {
                            modePicker.pickerStyle(.segmented)
                        }
                        HStack(spacing: 12) {
                            Button { moveDay(isWeekly ? -7 : -1) } label: {
                                Image(systemName: "chevron.left").frame(minWidth: 44, minHeight: 44)
                            }
                            .accessibilityLabel(isWeekly ? "Semana anterior" : "Dia anterior").accessibilityIdentifier("agenda.previous")
                            Button { day = .now } label: {
                                Text("Hoje").fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 44)
                                    .background(isCurrentDay ? Brand.soft : Color.clear, in: Capsule())
                            }.accessibilityIdentifier("agenda.today").accessibilityAddTraits(isCurrentDay ? .isSelected : [])
                            Button { moveDay(isWeekly ? 7 : 1) } label: {
                                Image(systemName: "chevron.right").frame(minWidth: 44, minHeight: 44)
                            }
                            .accessibilityLabel(isWeekly ? "Próxima semana" : "Próximo dia").accessibilityIdentifier("agenda.next")
                        }.buttonStyle(.borderless)
                    }
                    if isWeekly {
                        Section {
                            ConnectionState(updatedAt: visibleWeek == nil ? nil : weeklyResource.updatedAt,
                                            error: weeklyContext == app.contextID ? weeklyResource.error : nil,
                                            isLoading: weeklyResource.isLoading)
                            Button("Atualizar semana") { Task { await refreshWeek(force: true) } }
                                .disabled(weeklyResource.isLoading).accessibilityIdentifier("agenda.week.refresh")
                        }
                        if let snapshot = visibleWeek {
                            WeeklyAgendaSections(snapshot: snapshot, selectedDay: dayKey, search: search, typeCatalog: visibleCatalog) { date in
                                day = date
                                displayMode = .day
                            }
                        }
                    } else {
                        if resource.isLoading || (dailyContext == app.contextID && loadedDayKey == dayKey && resource.error != nil) {
                            Section {
                                ConnectionState(updatedAt: visibleDay == nil ? nil : resource.updatedAt,
                                                error: dailyContext == app.contextID && loadedDayKey == dayKey ? resource.error : nil,
                                                isLoading: resource.isLoading)
                                if resource.error != nil { Button("Tentar novamente") { Task { await refreshDay() } } }
                            }
                        }
                        if let snapshot = visibleDay { dailySections(snapshot) }
                    }
                    Section {
                        NavigationLink { OperationalQueueView(day: dayKey) } label: {
                            Label("Sala de espera e atendimentos", systemImage: "person.2")
                        }
                        NavigationLink { AgendaScheduleView() } label: {
                            Label("Meus dias de atendimento", systemImage: "calendar.badge.clock")
                        }.accessibilityIdentifier("agenda.schedule")
                    }
                }
                .searchable(text: $search, prompt: isWeekly ? "Buscar nesta semana" : "Buscar neste dia")
                .refreshable { await refresh() }
                .task(id: "\(active)-\(isVisible)") { await keepClockCurrent() }
                .task(id: "\(app.contextID)-\(dayKey)-\(active)-\(isVisible)-\(isWeekly)-\(isCurrentDay)") {
                    guard active, isVisible, !isWeekly else { return }
                    let context = app.contextID
                    let requestedDay = dayKey
                    await refreshDay()
                    while !Task.isCancelled, app.contextID == context, !isWeekly,
                          let interval = AgendaRefreshPolicy.pollingInterval(day: requestedDay, now: .now,
                              isVisible: isVisible, isActive: active) {
                        do { try await Task.sleep(for: .seconds(interval)) } catch { return }
                        guard !Task.isCancelled, app.contextID == context, dayKey == requestedDay, !isWeekly,
                              AgendaRefreshPolicy.pollingInterval(day: requestedDay, now: .now,
                                  isVisible: isVisible, isActive: active) != nil else { return }
                        await refreshDay()
                    }
                }
                .task(id: "\(app.contextID)-\(week.id)-\(active)-\(isVisible)-\(isWeekly)") {
                    guard active, isVisible, isWeekly else { return }
                    await refreshWeek()
                }
                .task(id: "\(app.contextID)-\(active)-\(isVisible)") {
                    guard active, isVisible else { return }
                    let reset = catalogContext != app.contextID
                    catalogContext = app.contextID
                    await typeCatalog.load(reset: reset, app: app) {
                        try await app.api.get(["agenda", "tipos-atendimento"], query: [.init(name: "escopo", value: "todos")])
                    }
                }
            } else { RestrictedState() }
        }.clinicList().navigationTitle("Agenda").inlineTitle()
        .onAppear { currentDate = .now; isVisible = true }
        .onDisappear { isVisible = false }
        .toolbar {
            if app.user?.canConfirmAppointment == true {
                Button { showCreate = true } label: { Label("Novo agendamento", systemImage: "plus") }.accessibilityIdentifier("agenda.create")
            }
        }
        .sheet(isPresented: $choosingDay) {
            NavigationStack {
                ScrollView {
                    DatePicker("Data da agenda", selection: $day, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .environment(\.locale, Locale(identifier: "pt_BR"))
                        .environment(\.timeZone, ClinicClock.timeZone)
                        .accessibilityIdentifier("agenda.calendar")
                }.navigationTitle("Escolher data").inlineTitle()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Concluir") { choosingDay = false }
                        }
                    }
            }
        }
        .sheet(isPresented: $showCreate) {
            NavigationStack {
                AppointmentForm(initialDate: day) {
                    weeklyResource.clear()
                    Task { await refresh() }
                }
            }
        }
    }
    @ViewBuilder private func dailySections(_ snapshot: AgendaSnapshot) -> some View {
        let missingNames = snapshot.namesUnavailable || snapshot.appointments.contains { snapshot.patientNames[$0.pacienteId] == nil }
        if missingNames {
            Section {
                Label("Alguns nomes não puderam ser atualizados.", systemImage: "person.crop.circle.badge.exclamationmark")
                if !searchTerm.isEmpty {
                    Button("Ver todos os horários do dia") { search = "" }
                }
            }
        }
        let appointments = filtered(snapshot)
        if displayMode == .day && searchTerm.isEmpty && !appointments.isEmpty {
            ForEach(AgendaPresentation.hours(for: appointments), id: \.self) { hour in
                let inHour = appointments.filter { AgendaPresentation.hour(of: $0) == hour }
                Section(String(format: "%02d:00", hour)) {
                    if inHour.isEmpty { Text("Sem agendamentos").font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 8) }
                    ForEach(inHour) { appointment in appointmentLink(appointment, snapshot: snapshot) }
                }.accessibilityIdentifier("agenda.hour.\(hour)")
            }
            let withoutDate = appointments.filter { $0.startDate == nil }
            if !withoutDate.isEmpty { Section("Horário indisponível") { ForEach(withoutDate) { appointmentLink($0, snapshot: snapshot) } } }
        } else if searchTerm.isEmpty && !appointments.isEmpty {
            ForEach(0..<4, id: \.self) { index in
                let items = appointments.filter { item in
                    guard let hour = AgendaPresentation.hour(of: item) else { return index == 3 }
                    return index == (hour < 12 ? 0 : hour < 18 ? 1 : 2)
                }
                if !items.isEmpty {
                    Section(["Manhã", "Tarde", "Noite", "Horário indisponível"][index]) {
                        ForEach(items) { appointmentLink($0, snapshot: snapshot) }
                    }.textCase(nil)
                }
            }
        } else {
            Section(appointments.count == 1 ? "1 agendamento" : "\(appointments.count) agendamentos") {
                if appointments.isEmpty {
                    ContentUnavailableView(searchTerm.isEmpty ? "Sem agendamentos" : "Nenhum resultado",
                                           systemImage: "calendar",
                                           description: Text(searchTerm.isEmpty ? "Nenhum horário retornado para este dia." : "Tente outro nome ou situação."))
                    if !searchTerm.isEmpty && !missingNames { Button("Limpar busca") { search = "" } }
                }
                ForEach(appointments) { appointmentLink($0, snapshot: snapshot) }
            }.accessibilityIdentifier("agenda.compactList")
        }
    }
    private func filtered(_ snapshot: AgendaSnapshot) -> [Appointment] {
        let term = searchTerm
        let ordered = snapshot.appointments.sorted {
            let left = $0.startDate ?? Date.distantFuture
            let right = $1.startDate ?? Date.distantFuture
            return left == right ? $0.id < $1.id : left < right
        }
        guard !term.isEmpty else { return ordered }
        return ordered.filter {
            ((snapshot.patientNames[$0.pacienteId] ?? "") + " " + $0.statusLabel + " " + ($0.motivo ?? "")).localizedStandardContains(term)
        }
    }
    private func appointmentLink(_ appointment: Appointment, snapshot: AgendaSnapshot) -> some View {
        NavigationLink { AppointmentDetailView(id: appointment.id, patientName: snapshot.patientNames[appointment.pacienteId], expectedPatientID: appointment.pacienteId, expectedProfessionalID: appointment.profissionalId) } label: {
            let type = visibleCatalog?.itens.first { $0.id == (appointment.canal == "teleconsulta" ? "telemedicina" : appointment.tipo) }
            VStack(alignment: .leading, spacing: 6) {
                if let start = appointment.startDate, appointment.duracaoMin > 0,
                   ["pending","scheduled","confirmed","in_progress","in-progress"].contains(appointment.status) {
                    TimelineView(.periodic(from: .now, by: 60)) { clock in
                        if start <= clock.date && clock.date < start.addingTimeInterval(Double(appointment.duracaoMin) * 60) {
                            Label("Horário atual", systemImage: "clock").font(.caption.bold()).foregroundStyle(Brand.secondary)
                        }
                    }
                }
                AgendaAppointmentRow(appointment: appointment, patientName: snapshot.patientNames[appointment.pacienteId], typeColor: type.flatMap { Color(hex: $0.cor) }, typeLabel: type?.rotulo)
            }
        }.accessibilityIdentifier("agenda.appointment")
            .accessibilityHint("Abre os detalhes deste horário sem alterar o atendimento.")
    }
    private func moveDay(_ offset: Int) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = ClinicClock.timeZone
        day = calendar.date(byAdding: .day, value: offset, to: day) ?? day
    }
    private func refresh() async {
        if isWeekly { await refreshWeek(force: true) }
        else { await refreshDay() }
    }
    private func refreshDay() async {
        guard !Task.isCancelled, active, isVisible, app.phase == .ready, app.user?.canReadAgenda == true else { return }
        let key = dayKey
        let reset = dailyContext != app.contextID || loadedDayKey != key
        dailyContext = app.contextID
        loadedDayKey = key
        await resource.load(reset: reset, app: app) { try await ClinicalService(api: app.api).agenda(day: key) }
    }
    private func refreshWeek(force: Bool = false) async {
        guard !Task.isCancelled, active, isVisible, app.phase == .ready, app.user?.canReadAgenda == true else { return }
        let requested = week
        let reset = weeklyContext != app.contextID || weeklyResource.value?.week.id != requested.id
        // Switching display modes or selecting another date in the same week reuses the snapshot.
        // Foreground return refreshes only a snapshot older than five minutes; there is no weekly polling.
        if !force, !reset, let updated = weeklyResource.updatedAt, Date.now.timeIntervalSince(updated) < 300 { return }
        weeklyContext = app.contextID
        await weeklyResource.load(reset: reset, app: app) { try await WeeklyAgendaService(api: app.api).load(week: requested) }
    }

    private func keepClockCurrent() async {
        while !Task.isCancelled, active, isVisible {
            let now = Date.now
            currentDate = now
            guard let interval = AgendaRefreshPolicy.secondsUntilNextClinicDay(now: now,
                isVisible: isVisible, isActive: active) else { return }
            do { try await Task.sleep(for: .seconds(interval)) } catch { return }
        }
    }
}

struct AppointmentDetailView: View {
    let id: String
    let patientName: String?
    let expectedPatientID: String
    let expectedProfessionalID: String
    @Environment(AppState.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var resource = RemoteResource<Appointment>()
    @State private var selectedAction: AppointmentAction?
    @State private var selectedAppointment: Appointment?
    @State private var showConfirmation = false
    @State private var showReschedule = false
    @State private var saving = false
    @State private var saveError: String?
    @State private var savedMessage: String?
    @State private var detailContext: UUID?
    @State private var showRequestConfirmation = false
    private var visibleAppointment: Appointment? { detailContext == app.contextID ? resource.value : nil }

    var body: some View {
        List {
            if resource.isLoading || resource.error != nil {
                Section { ConnectionState(updatedAt: resource.updatedAt, error: resource.error, isLoading: resource.isLoading) }
            }
            if let appointment = visibleAppointment, app.user?.canReadAgenda == true {
                Section(patientName ?? "Agendamento") {
                    if let date = appointment.startDate {
                        Text(date, format: .dateTime.day().month().year()).environment(\.timeZone, ClinicClock.timeZone)
                    }
                    LabeledContent("Horário", value: appointment.startDate.map(ClinicClock.time) ?? "Indisponível")
                    LabeledContent("Duração", value: "\(appointment.duracaoMin) minutos")
                    LabeledContent("Situação", value: appointment.statusLabel)
                    LabeledContent("Canal", value: appointment.canal == "teleconsulta" ? "Teleconsulta" : "Presencial")
                    if let reason = appointment.motivo, !reason.isEmpty { Text(reason) }
                    if app.user?.canReadPatients == true {
                        NavigationLink("Abrir paciente") { PatientDetailView(id: appointment.pacienteId) }
                    }
                    if app.user?.canReadClinicalData == true {
                        NavigationLink {
                            ClinicalActionsLoader(patientID: appointment.pacienteId, appointment: appointment)
                        } label: { Label("Abrir atendimento e documentos", systemImage: "stethoscope") }
                    }
                }
                confirmationSection(appointment)
                if let user = app.user {
                    Section {
                        ForEach(AppointmentAction.allCases.filter { $0.allowed(for: appointment, user: user) }) { action in
                            Button(action == .confirm ? "Registrar confirmação" : action.title, role: action == .cancel ? .destructive : nil) {
                                selectedAppointment = appointment; selectedAction = action; showConfirmation = true
                            }.disabled(saving).frame(minHeight: 44)
                        }
                        if user.canConfirmAppointment && ["scheduled", "pending", "confirmed"].contains(appointment.status) {
                            Button("Reagendar") { showReschedule = true }.disabled(saving)
                        }
                    } header: { Text("Atualizar situação") } footer: {
                        Text("Registrar chegada coloca o paciente na fila. Iniciar e concluir atualizam o atendimento para toda a equipe.")
                    }
                }
            }
            if let savedMessage { Section { Label(savedMessage, systemImage: "checkmark.circle") } }
            if let saveError { Section { Text(saveError).foregroundStyle(.red) } }
            if saving { ProgressView("Atualizando…") }
            if resource.error != nil { Button("Tentar novamente") { Task { await refresh() } } }
        }.navigationTitle("Agendamento").inlineTitle()
            .refreshable { if !saving { await refresh() } }
            .task(id: "\(app.contextID)-\(scenePhase)") {
                guard scenePhase == .active else { return }
                await refresh()
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(30)) } catch { return }
                    if !saving { await refresh() }
                }
            }
            .sheet(isPresented: $showReschedule) {
                if let appointment = visibleAppointment {
                    NavigationStack { AppointmentForm(appointment: appointment) { Task { await refresh() } } }
                }
            }
            .sheet(isPresented: $showRequestConfirmation) {
                if let appointment = visibleAppointment {
                    let context = app.contextID
                    NavigationStack {
                        RequestAppointmentConfirmationView(initial: appointment, patientName: patientName, presentationContext: context) { updated in
                            guard app.contextID == context else { return }
                            resource.value = updated; resource.updatedAt = .now
                        }
                    }
                }
            }
            .onChange(of: app.contextID) { _, _ in
                resource.clear(); savedMessage = nil; saveError = nil; showConfirmation = false
                showReschedule = false; showRequestConfirmation = false; selectedAppointment = nil
            }
            .confirmationDialog(selectedAction == .confirm ? "Registrar confirmação" : selectedAction?.title ?? "Atualizar agendamento", isPresented: $showConfirmation, titleVisibility: .visible) {
                if let action = selectedAction {
                    Button(action == .confirm ? "Registrar confirmação" : action.title, role: action == .cancel ? .destructive : nil) { Task { await perform(action) } }
                }
                Button("Voltar", role: .cancel) {}
            } message: {
                if selectedAction == .checkIn {
                    Text("Registrar a chegada de \(patientName ?? "este paciente") coloca o nome na fila da clínica. O atendimento ainda não será iniciado.")
                } else {
                    Text(selectedAction == .complete
                     ? "Salve as anotações antes de concluir. Concluir o atendimento não salva nem assina o prontuário."
                     : selectedAction == .confirm
                        ? "Registre somente se o paciente já confirmou que comparecerá. Para perguntar ao paciente, use Pedir confirmação."
                        : "A alteração será registrada na clínica e ficará disponível também na versão web.")
                }
            }
    }
    private func confirmationSection(_ appointment: Appointment) -> some View {
        let requested = appointment.confirmacaoPedidaEm != nil
        let pending = ["scheduled", "pending"].contains(appointment.status)
        return Section("Confirmação e presença") {
            if let date = appointment.confirmacaoPedidaEm.flatMap(ClinicClock.parseInstant) {
                LabeledContent("Pedido registrado") {
                    Text(date, format: .dateTime.day().month().hour().minute()).environment(\.timeZone, ClinicClock.timeZone)
                }
            }
            if requested {
                // The agenda records requests and replies, but has no delivery receipt.
                LabeledContent("Entrega da mensagem", value: "Não informada")
            }
            if let state = AppointmentConfirmationState.resolve(appointment) {
                Text(state.label(channel: appointment.confirmadoCanal))
                    .foregroundStyle(state == .patient ? Brand.accent : Color.primary)
                if state == .patient {
                    Text("A confirmação informa a intenção de comparecer. A chegada é registrada separadamente.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            if let date = appointment.confirmadoEm.flatMap(ClinicClock.parseInstant) {
                LabeledContent("Confirmação registrada") {
                    Text(date, format: .dateTime.day().month().hour().minute()).environment(\.timeZone, ClinicClock.timeZone)
                }
            }
            if let date = appointment.chegadaEm.flatMap(ClinicClock.parseInstant) {
                LabeledContent("Chegada") { Text(ClinicClock.time(date)) }
            } else if pending || appointment.status == "confirmed" {
                LabeledContent("Chegada", value: appointment.chegadaEm == nil ? "Sem registro" : "Horário indisponível")
            }
            if appointment.liberacaoExcepcional == true {
                Label("Início liberado sem confirmação de presença", systemImage: "exclamationmark.circle")
            }
            if requested && pending {
                Button("Conferir pedido") { Task { await refresh() } }
                    .disabled(saving || resource.isLoading)
                    .accessibilityHint("Atualiza este agendamento sem pedir outra mensagem.")
                    .accessibilityIdentifier("agenda.checkConfirmation")
            }
            if let user = app.user, AppointmentConfirmationState.canRequest(appointment, user: user) {
                Button(requested ? "Pedir nova confirmação ao paciente" : "Pedir confirmação ao paciente") {
                    showRequestConfirmation = true
                }.disabled(saving || resource.isLoading)
            }
        }
    }

    private func refresh() async {
        guard app.user?.canReadAgenda == true else { resource.clear(); return }
        let reset = detailContext != app.contextID
        detailContext = app.contextID
        await resource.load(reset: reset, app: app) {
            let result: Appointment = try await app.api.get(["agendamentos", id])
            guard result.id == id, result.pacienteId == expectedPatientID,
                  result.profissionalId == expectedProfessionalID else {
                resource.value = nil; resource.updatedAt = nil
                throw APIError.invalidResponse
            }
            return result
        }
    }
    private func perform(_ action: AppointmentAction) async {
        guard !saving, let user = app.user, let expected = selectedAppointment else { return }
        let context = app.contextID
        saving = true; saveError = nil; savedMessage = nil
        defer { saving = false }
        do {
            let updated = try await AppointmentService(api: app.api).perform(action, id: id, user: user, expectedAppointment: expected)
            guard app.contextID == context else { return }
            resource.value = updated; resource.updatedAt = .now
            savedMessage = "Situação atualizada: \(updated.statusLabel)."
        } catch {
            guard app.contextID == context else { return }
            if error as? APIError == .invalidResponse { resource.value = nil; resource.updatedAt = nil }
            saveError = message(for: error)
            await app.checkSession(after: error)
            await refresh()
        }
    }
}


/// A single, tappable date row. Native list insets keep its leading edge clear of the corner mask.
struct AgendaDateLabel: View {
    let date: Date
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(AgendaDatePresentation.title(for: date))
                .font(.headline).foregroundStyle(Brand.ink)
                .lineLimit(nil).multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "calendar").foregroundStyle(Brand.accent).accessibilityHidden(true)
        }.padding(.vertical, 8).frame(minHeight: 44)
            .contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
}
