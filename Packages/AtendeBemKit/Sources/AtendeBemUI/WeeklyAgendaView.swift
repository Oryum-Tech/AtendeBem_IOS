import AtendeBemCore
import SwiftUI

/// Sections inside Agenda's existing List; no extra tab or horizontal miniature calendar.
struct WeeklyAgendaSections: View {
    let snapshot: WeeklyAgendaSnapshot
    let selectedDay: String
    let search: String
    let typeCatalog: AppointmentTypeCatalog?
    let openDay: (Date) -> Void
    @State private var expandedDays: Set<String> = []

    private var checkedDays: [WeeklyAgendaDay] {
        snapshot.days.filter { $0.appointments != nil }
    }

    var body: some View {
        Section {
            if let lastDay = checkedDays.last {
                VStack(alignment: .leading, spacing: 6) {
                    if snapshot.unavailableDayCount > 0 {
                        Label("Semana parcial · \(checkedDays.count) de \(snapshot.days.count) dias verificados",
                              systemImage: "exclamationmark.triangle").font(.headline)
                        Text("Último dia com dados · \(dateLabel(lastDay.date))")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Text("\(appointmentCount(snapshot.appointmentCount)) na semana").font(.headline)
                }
                .accessibilityElement(children: .combine)
            } else {
                Label("Semana indisponível", systemImage: "exclamationmark.triangle").font(.headline)
            }
            if snapshot.unavailableDayCount > 0 {
                Text("Os dias sem resposta ficam fora da contagem. Atualize a semana antes de considerar esses horários livres.")
                    .font(.subheadline)
            }
            if snapshot.namesUnavailable {
                Label("Alguns nomes não puderam ser atualizados.", systemImage: "person.crop.circle.badge.exclamationmark")
            }
        } footer: {
            Text("Segunda a domingo, em UTC−03:00. A duração soma os agendamentos sem descontar sobreposições. Confira a disponibilidade na visão diária.")
        }
        ForEach(snapshot.days) { day in
            Section {
                switch day.state {
                case .unavailable(let explanation):
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Dia indisponível", systemImage: "exclamationmark.triangle").font(.headline)
                        Text(explanation).font(.subheadline).foregroundStyle(.secondary)
                        UnavailableDayStripe().stroke(.secondary, lineWidth: 2)
                            .frame(height: 10).clipped().accessibilityHidden(true)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("agenda.week.unavailable.\(day.id)")
                case .available(let appointments):
                    daySummary(day, appointments: appointments)
                    let matches = filtered(appointments)
                    if appointments.isEmpty {
                        Text("Nenhum agendamento neste dia").foregroundStyle(.secondary)
                    } else if !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        if matches.isEmpty { Text("Nenhum resultado neste dia").foregroundStyle(.secondary) }
                        ForEach(matches) { appointment in appointmentLink(appointment) }
                    } else {
                        DisclosureGroup(isExpanded: Binding(get: { expandedDays.contains(day.id) }, set: { value in
                            if value { expandedDays.insert(day.id) } else { expandedDays.remove(day.id) }
                        })) {
                            ForEach(appointments) { appointment in appointmentLink(appointment) }
                        } label: {
                            Text("Ver \(appointmentCount(appointments.count))").frame(minHeight: 44)
                        }.accessibilityIdentifier("agenda.week.expand.\(day.id)")
                    }
                }
                Button { openDay(day.date) } label: { Label("Abrir este dia", systemImage: "calendar.day.timeline.left") }
                    .frame(minHeight: 44).buttonStyle(.borderless)
                    .accessibilityLabel("Abrir \(dateLabel(day.date)) na visão diária")
                    .accessibilityIdentifier("agenda.week.day.\(day.id)")
            } header: {
                Text(day.date, format: .dateTime.weekday(.wide).day().month(.wide))
                    .environment(\.timeZone, ClinicClock.timeZone)
            }
        }
        .onAppear { expandedDays.insert(selectedDay) }
    }

    private func dateLabel(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "pt_BR")
        formatter.timeZone = ClinicClock.timeZone
        formatter.dateStyle = .full
        return formatter.string(from: date)
    }

    private func appointmentCount(_ count: Int) -> String {
        count == 1 ? "1 agendamento" : "\(count) agendamentos"
    }

    private func daySummary(_ day: WeeklyAgendaDay, appointments: [Appointment]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(appointmentCount(appointments.count)).font(.headline)
            if let minutes = day.bookedMinutes, minutes > 0 {
                Text("\(minutes / 60) h \(minutes % 60) min de duração total").font(.subheadline).foregroundStyle(.secondary)
            }
            let cancelled = appointments.filter { ["cancelled", "no-show"].contains($0.status) }.count
            if cancelled > 0 { Text("\(cancelled) cancelados ou não compareceram").font(.subheadline).foregroundStyle(.secondary) }
            ProgressView(value: Double(appointments.count), total: Double(max(1, snapshot.days.compactMap { $0.appointments?.count }.max() ?? 1)))
                .accessibilityLabel("Volume de agendamentos do dia")
                .accessibilityValue(appointmentCount(appointments.count))
        }.accessibilityElement(children: .combine)
    }

    private func filtered(_ values: [Appointment]) -> [Appointment] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return values }
        return values.filter {
            ((snapshot.patientNames[$0.pacienteId] ?? "") + " " + $0.statusLabel + " " + ($0.motivo ?? "")).localizedStandardContains(term)
        }
    }

    private func appointmentLink(_ appointment: Appointment) -> some View {
        NavigationLink { AppointmentDetailView(id: appointment.id, patientName: snapshot.patientNames[appointment.pacienteId], expectedPatientID: appointment.pacienteId, expectedProfessionalID: appointment.profissionalId) } label: {
            let type = typeCatalog?.itens.first { $0.id == (appointment.canal == "teleconsulta" ? "telemedicina" : appointment.tipo) }
            AgendaAppointmentRow(appointment: appointment, patientName: snapshot.patientNames[appointment.pacienteId], typeColor: type.flatMap { Color(hex: $0.cor) }, typeLabel: type?.rotulo)
        }
    }
}

/// A missing day must also differ from an empty day without relying on color.
private struct UnavailableDayStripe: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for x in stride(from: rect.minX - rect.height, to: rect.maxX, by: 8) {
            path.move(to: CGPoint(x: x, y: rect.maxY))
            path.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
        }
        return path
    }
}
