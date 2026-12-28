import AtendeBemCore
import SwiftUI

struct HomeContextHeader: View {
    let name: String?
    let clinicName: String
    let date: Date

    var body: some View {
        var clock = Calendar(identifier: .gregorian)
        clock.timeZone = ClinicClock.timeZone
        let hour = clock.component(.hour, from: date)
        let greeting = hour < 12 ? "Bom dia" : hour < 18 ? "Boa tarde" : "Boa noite"
        let first = name?.split(separator: " ").first.map { ", " + String($0) } ?? ""
        return Text("\(greeting)\(first) · \(clinicName)")
            .font(.subheadline.weight(.semibold)).foregroundStyle(Brand.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct HomeContinuationLabel: View {
    let session: ConsultationSessionStore.Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label("Retomar consulta de \(session.patientName)", systemImage: "doc.badge.clock")
                .font(.headline).foregroundStyle(Brand.accent)
            Text(session.status).font(.subheadline.weight(.medium))
            Text("Última abertura em \(session.openedAt, format: .dateTime.day().month()), às \(ClinicClock.time(session.openedAt))")
                .environment(\.timeZone, ClinicClock.timeZone)
                .font(.caption).monospacedDigit().foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

struct HomeAppointmentFocus: View {
    let appointment: Appointment
    let patientName: String?
    var body: some View {
        ClinicTicket(time: appointment.startDate.map { ClinicClock.time($0).replacingOccurrences(of: ":", with: "h") } ?? "—",
                     name: patientName ?? "Nome indisponível", status: appointment.statusLabel,
                     action: appointment.status == "pending" ? "Conferir pendência" : "Ver atendimento",
                     detail: [appointment.canal == "teleconsulta" ? "Teleconsulta" : nil,
                              appointment.duracaoMin > 0 ? "\(appointment.duracaoMin) min" : nil]
                        .compactMap { $0 }.joined(separator: " · "))
    }
}

struct ClinicTicket: View {
    let time: String
    let name: String
    let status: String
    let action: String
    let detail: String
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 14) { schedule }
                VStack(alignment: .leading) { schedule }
            }
            Text(name).font(.title.weight(.heavy)).tracking(-0.8).padding(.top, 16)
            if !detail.isEmpty { Text(detail).font(.subheadline.weight(.medium)).foregroundStyle(Brand.muted).padding(.top,4) }
            Rectangle().stroke(style: StrokeStyle(lineWidth: 1, dash: [5,4])).frame(height: 1)
                .foregroundStyle(.white.opacity(0.25)).padding(.horizontal, -26)
                .overlay {
                    HStack {
                        Circle().fill(Brand.background).frame(width: 24, height: 24)
                        Spacer()
                        Circle().fill(Brand.background).frame(width: 24, height: 24)
                    }.padding(.horizontal, -38)
                }.padding(.vertical, 22)
            Text(action).font(.headline.bold()).multilineTextAlignment(.center).padding(.horizontal, 6).foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 50).background(Color(red: 16/255, green: 24/255, blue: 40/255), in: Capsule())
        }.padding(26).frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(Brand.ink).background(Brand.soft, in: RoundedRectangle(cornerRadius: 24)).clipped()
            .fixedSize(horizontal: false, vertical: true).accessibilityElement(children: .combine)
    }
    @ViewBuilder private var schedule: some View {
        Text(time).font(.system(size: 44, weight: .heavy)).fixedSize().tracking(-1.3).monospacedDigit()
        Text(status).font(.subheadline.bold()).foregroundStyle(Brand.accent)
    }
}

struct HomeLARILabel: View {
    let financialOnly: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Peça ajuda à LARI", systemImage: "sparkles")
                .font(.headline).foregroundStyle(Brand.accent)
            Text(financialOnly ? "Consulte o financeiro por período e prepare um relatório."
                 : "Abra as tarefas e a assistência disponíveis para o seu trabalho.")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

/// Buttons remain independent inside the List row. A single destination owner in
/// TodayView prevents the old regression where every shortcut opened the same task.
struct HomeActionGrid: View {
    let actions: [ClinicalShortcut]
    @Binding var selectedAction: ClinicalShortcut?
    @Environment(\.dynamicTypeSize) private var typeSize

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), alignment: .leading), count: typeSize >= .xxxLarge ? 1 : 2)
    }

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
            ForEach(actions) { action in
                Button { selectedAction = action } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: action.symbol)
                            .font(.title3).foregroundStyle(Brand.accent)
                            .frame(width: 24).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(title(for: action)).font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text(action == .lari ? "Ver tarefas e conversar" : "Escolher paciente")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, minHeight: 80, alignment: .leading)
                    .background(Brand.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                    .contentShape(RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(title(for: action))
                .accessibilityHint(action == .lari
                    ? "Abre a assistente e as tarefas permitidas para seu perfil."
                    : "Escolha o paciente para \(action.patientPrompt).")
                .accessibilityIdentifier("home.\(action.rawValue)")
            }
        }
        .padding(.vertical, 4)
    }

    private func title(for action: ClinicalShortcut) -> String {
        switch action {
        case .prescription: "Prescrever"
        case .exams: "Solicitar exames"
        case .consultation: "Abrir consulta"
        case .lari: "Pedir à LARI"
        }
    }
}

struct HomeAgendaEmptyState: View {
    let hasAppointments: Bool
    let hasUnusableAppointments: Bool

    private var title: String {
        if hasUnusableAppointments { return "Próximo horário indisponível" }
        return hasAppointments ? "Sem próximo horário nesta prévia" : "Nenhum agendamento retornado"
    }

    private var detail: String {
        if hasUnusableAppointments {
            return "Alguns dados recebidos não puderam ser conferidos. Abra a agenda completa antes de concluir que não há outros horários."
        }
        return hasAppointments
            ? "Os horários retornados não incluem outro agendamento futuro ativo. Confira quem já chegou na sala de espera."
            : "A consulta de hoje não retornou horários no recorte do seu perfil. Você pode abrir a agenda completa ou conferir a sala de espera."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: "calendar")
                .font(.headline)
            Text(detail)
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("home.noUpcomingAppointment")
    }
}
