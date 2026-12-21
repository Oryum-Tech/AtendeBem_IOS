import AtendeBemCore
import SwiftUI

struct TodayView: View {
    @Environment(AppState.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var agenda = RemoteResource<AgendaSnapshot>()
    @State private var agendaContext: UUID?
    @State private var loadedDay: String?
    @State private var currentDate = Date.now
    @State private var queue = RemoteResource<OperationalQueueSnapshot>()
    @State private var queueDay: String?
    @State private var rx = RemoteResource<[Prescription]>()
    @State private var renewals = RemoteResource<[RenewalQueueItem]>()

    private var day: String { ClinicClock.day(currentDate) }
    private var canReadAgenda: Bool { app.user?.canReadAgenda == true }
    private var showsAgenda: Bool { canReadAgenda }
    private var agendaMatchesContext: Bool {
        agendaContext == app.contextID && loadedDay == day && day == ClinicClock.day(.now)
    }
    private var visibleAgenda: AgendaSnapshot? { agendaMatchesContext && canReadAgenda ? agenda.value : nil }
    private var overview: TodayOverview? {
        guard let snapshot = visibleAgenda, let loadedDay else { return nil }
        return TodayOverview(appointments: snapshot.appointments, loadedDay: loadedDay, now: currentDate)
    }
    var body: some View {
        List {
            HomeContextHeader(name: app.user?.nome, clinicName: app.clinicName, date: currentDate)
            if showsAgenda { nextAppointment }
            pendingSection
        }
        .navigationTitle("Hoje")
        .toolbar {
            if app.clinics.count > 1 {
                NavigationLink { ClinicsView() } label: { Label("Trocar clínica", systemImage: "building.2") }
            }
        }
        .refreshable { await refresh(); await refreshPending() }
        .task(id: scenePhase) { await keepClockCurrent() }
        .task(id: "\(app.contextID)-\(day)-\(scenePhase)") {
            guard scenePhase == .active else { return }
            await refresh()
            await refreshPending()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
                await refresh()
                await refreshPending()
            }
        }
        .onChange(of: app.contextID) { _, _ in
            queue.clear(); rx.clear(); renewals.clear()
            agenda.clear(); agendaContext = nil; loadedDay = nil
        }
    }

    @ViewBuilder private var nextAppointment: some View {
        Section("Próximo atendimento") {
            if let snapshot = visibleAgenda, let overview {
                if let appointment = overview.nextAppointment {
                    NavigationLink { appointmentDetail(appointment, snapshot: snapshot) } label: {
                        HomeAppointmentFocus(appointment: appointment, patientName: snapshot.patientNames[appointment.pacienteId])
                    }.accessibilityIdentifier("home.nextAppointment")
                    if let user = app.user, AppointmentConfirmationState.canRequest(appointment, user: user) {
                        NavigationLink {
                            RequestAppointmentConfirmationView(initial: appointment, patientName: snapshot.patientNames[appointment.pacienteId], presentationContext: app.contextID, updated: { _ in Task { await refresh() } })
                        } label: { Label("Avisar paciente", systemImage: "paperplane") }
                    }
                } else {
                    HomeAgendaEmptyState(hasAppointments: !snapshot.appointments.isEmpty, hasUnusableAppointments: overview.hasUnusableAppointments)
                }
            }
            if let error = agenda.error { Text(error).font(.footnote).foregroundStyle(.secondary) }
            if visibleAgenda == nil && agenda.isLoading { ProgressView("Atualizando…") }
        }
    }

    @ViewBuilder private var pendingSection: some View {
        let continuation = app.user?.canReadClinicalData == true ? app.consultations.continuations.first : nil
        let waiting = queue.error == nil && queueDay == day ? (queue.value?.queue.totalAguardando ?? 0) + (queue.value?.queue.emAtendimento.count ?? 0) : 0
        let rxCount = rx.error == nil ? (rx.value?.filter { $0.queueStage.needsAttention }.count ?? 0) : 0
        let renewalCount = renewals.error == nil ? (renewals.value?.count ?? 0) : 0
        Section("Atenção") {
            if let continuation {
                NavigationLink { ContinueConsultationView(sessionID: continuation.id) } label: {
                    HomeContinuationLabel(patientName: continuation.patientName, status: continuation.status)
                }.disabled(continuation.workflow.isBusy)
            }
            if waiting > 0 || (canReadAgenda && queue.error != nil) {
                NavigationLink { OperationalQueueView(day: day) } label: { LabeledContent("Sala de espera e atendimentos", value: queue.error != nil ? "Atualizar" : String(waiting)) }
            }
            if app.user?.canPrescribe == true && (rxCount + renewalCount > 0 || rx.error != nil || renewals.error != nil) {
                NavigationLink { PrescriptionQueueView() } label: {
                    LabeledContent("Receitas e renovações", value: rx.error != nil || renewals.error != nil ? "Atualizar" : String(rxCount + renewalCount))
                }
            }
            if continuation == nil && waiting == 0 && queue.error == nil && rxCount + renewalCount == 0 && rx.error == nil && renewals.error == nil {
                if (canReadAgenda && (queue.value == nil || queue.error != nil)) || (app.user?.canPrescribe == true && (rx.value == nil || renewals.value == nil)) {
                    Text("Pendências ainda não verificadas").foregroundStyle(.secondary)
                } else { Text("Sem pendências neste recorte").foregroundStyle(.secondary) }
            }
        }
    }

    private func refreshPending() async {
        guard let user = app.user else { return }
        if user.canReadAgenda {
            let requestedDay = day
            let reset = queueDay != requestedDay
            queueDay = requestedDay
            await queue.load(reset: reset, app: app) {
                let context = await app.api.requestContextID()
                return try await OperationalQueueService(api: app.api).load(day: requestedDay, user: user, professionalID: nil, context: context)
            }
        }
        if user.canPrescribe {
            let service = PrescriptionQueueService(api: app.api)
            await rx.load(app: app) { try await service.ownPrescriptions(user: user) }
            await renewals.load(app: app) { try await service.renewals(user: user) }
        }
    }

    private func appointmentDetail(_ appointment: Appointment, snapshot: AgendaSnapshot) -> some View {
        AppointmentDetailView(id: appointment.id, patientName: snapshot.patientNames[appointment.pacienteId],
                              expectedPatientID: appointment.pacienteId, expectedProfessionalID: appointment.profissionalId)
    }

    private func refresh() async {
        guard canReadAgenda else { return }
        guard showsAgenda else { return }
        let today = ClinicClock.day(.now)
        let reset = agendaContext != app.contextID || loadedDay != today
        agendaContext = app.contextID
        loadedDay = today
        await agenda.load(reset: reset, app: app) { try await ClinicalService(api: app.api).agenda(day: today) }
    }

    private func keepClockCurrent() async {
        guard scenePhase == .active else { return }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = ClinicClock.timeZone
        while !Task.isCancelled {
            let now = Date.now
            currentDate = now
            // Wake at midnight even when the 30-second tick straddles clinic days.
            let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
            let interval = min(30, max(0.1, midnight?.timeIntervalSince(now) ?? 30))
            do { try await Task.sleep(for: .seconds(interval)) } catch { return }
        }
    }
}
