import AtendeBemCore
import SwiftUI

struct AgendaScheduleView: View {
    @Environment(AppState.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var resource = RemoteResource<AgendaSchedulePreferences>()
    @State private var loadedContext: UUID?
    private var current: AgendaSchedulePreferences? {
        loadedContext == app.contextID && app.user?.canReadAgenda == true ? resource.value : nil
    }

    var body: some View {
        Group {
            if app.user?.canReadAgenda == true {
                List {
                    Section {
                        LabeledContent("Clínica", value: app.clinicName)
                        LabeledContent("Profissional", value: app.user?.nome ?? "Minha conta")
                        ConnectionState(updatedAt: resource.updatedAt,
                                        error: loadedContext == app.contextID ? resource.error : nil,
                                        isLoading: resource.isLoading)
                        if current != nil && resource.error != nil {
                            Label("Não foi possível conferir alterações. Os dias abaixo são da última consulta.",
                                  systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
                        }
                    }
                    if let current {
                        Section {
                            ForEach(current.workingDays) { day in Text(day.title) }
                        } header: { Text("Dias de atendimento") } footer: {
                            Text("Esta jornada pertence à sua conta na clínica selecionada. Agendamentos podem existir fora desses dias.")
                        }
                        Section {
                            LabeledContent("Duração padrão", value: "\(current.defaultDurationMinutes) minutos")
                            switch current.configurationStatus {
                            case .configured:
                                Label("Jornada salva", systemImage: "checkmark.circle")
                            case .configurationUnconfirmed:
                                Text("O serviço não possui confirmação de que esta jornada foi salva.").foregroundStyle(.secondary)
                            case .unknown:
                                Text("O serviço não informou se esta jornada já foi salva.").foregroundStyle(.secondary)
                            }
                        } footer: {
                            Text("A duração pode variar conforme o tipo de atendimento. Confira os horários ao criar cada agendamento.")
                        }
                    }
                    Section {
                        Button(resource.error == nil ? "Conferir dias de atendimento" : "Tentar novamente") {
                            Task { await load() }
                        }.disabled(resource.isLoading).accessibilityIdentifier("agenda.schedule.reload")
                    }
                }.refreshable { await load() }
            } else { RestrictedState() }
        }
        .navigationTitle("Meus dias de atendimento").inlineTitle()
        .task(id: "\(app.contextID)-\(app.user?.canReadAgenda == true)-\(scenePhase == .active)") {
            if loadedContext != app.contextID || app.user?.canReadAgenda != true {
                resource.clear(); loadedContext = app.contextID
            }
            guard scenePhase == .active else { return }
            await load()
        }
    }

    private func load() async {
        guard app.phase == .ready, app.user?.canReadAgenda == true,
              loadedContext == app.contextID, !resource.isLoading else { return }
        await resource.load(app: app) { try await app.api.get(["agenda", "preferencias"]) }
    }
}
