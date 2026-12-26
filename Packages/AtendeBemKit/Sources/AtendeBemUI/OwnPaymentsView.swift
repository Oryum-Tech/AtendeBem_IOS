import AtendeBemCore
import SwiftUI

struct OwnPaymentsView: View {
    @Environment(AppState.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var preset = ReportingPeriod.Preset.month
    @State private var period = ReportingPeriod.preset(.month)
    var body: some View {
        Group {
            if app.user?.canReadOwnPayments == true {
                OwnPaymentsContent(period: period, preset: $preset) { period = .preset($0) }
                    .id("\(app.contextID)-\(period.id)-\(app.user?.papeis.sorted().joined(separator: ",") ?? "")")
            } else { RestrictedState() }
        }.navigationTitle("Meus pagamentos").inlineTitle()
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { period = .preset(preset) }
        }
    }
}

private struct OwnPaymentsContent: View {
    let period: ReportingPeriod
    @Binding var preset: ReportingPeriod.Preset
    let selectPeriod: (ReportingPeriod.Preset) -> Void
    @Environment(AppState.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var resource = RemoteResource<OwnPaymentsSnapshot>()

    var body: some View {
        List {
            Section {
                LabeledContent("Clínica", value: app.clinicName)
                Picker("Período", selection: $preset) {
                    ForEach(ReportingPeriod.Preset.allCases) { value in Text(value.title).tag(value) }
                }.onChange(of: preset) { _, next in selectPeriod(next) }
                Text(LARIFinancialPeriod.label(period)).font(.footnote).foregroundStyle(.secondary)
                ConnectionState(updatedAt: resource.updatedAt, error: resource.error, isLoading: resource.isLoading)
                if resource.value != nil && resource.error != nil {
                    Label("Os valores abaixo são da última consulta. Não foi possível conferir alterações.",
                          systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
                }
                Button(resource.error == nil ? "Atualizar pagamentos" : "Tentar novamente") { Task { await load() } }
                    .disabled(resource.isLoading).accessibilityIdentifier("ownPayments.reload")
            }
            if let value = resource.value {
                coverage(value)
                if value.coverage == .partial || value.coverage == .recorded {
                    Section {
                        money("Pago pela clínica", value.repasses.pago)
                        money("Repasse pendente registrado", value.repasses.pendente)
                    } header: { Text("Repasses a você") } footer: {
                        Text("Valores registrados pela clínica para sua conta no período. Repasse pendente não é calculado a partir do faturamento dos atendimentos.")
                    }
                    Section("Registros de repasse") {
                        if value.repasses.itens.isEmpty {
                            Text("Nenhum repasse registrado para sua conta neste período.").foregroundStyle(.secondary)
                        }
                        ForEach(value.repasses.itens) { item in
                            VStack(alignment: .leading, spacing: 6) {
                                money(item.descricao ?? "Repasse da clínica", item.valor)
                                Text("Competência: \(item.data) · \(item.statusTitle)").font(.subheadline).foregroundStyle(.secondary)
                                if let paid = item.liquidadoEm { Text("Pagamento registrado em \(paid)").font(.caption) }
                            }.accessibilityElement(children: .combine)
                        }
                    }
                }
                Section {
                    LabeledContent("Renovações confirmadas", value: value.renovacoes.quantidade.formatted())
                    money("PIX confirmado por você", value.renovacoes.valor)
                } header: { Text("Renovações de receita") } footer: {
                    Text("Pagamentos diretos confirmados pelo profissional e sem estorno. São apresentados separadamente dos repasses da clínica.")
                }
            }
        }
        .refreshable { await load() }
        .task(id: scenePhase == .active) {
            guard scenePhase == .active else { return }
            await load()
        }
    }

    @ViewBuilder private func coverage(_ value: OwnPaymentsSnapshot) -> some View {
        Section {
            switch value.coverage {
            case .notMeasured:
                Label("Ainda não há histórico vinculado ao profissional para medir os repasses.", systemImage: "clock.badge.questionmark")
                Text("Isso não significa que não houve pagamentos.").foregroundStyle(.secondary)
            case .predatesTracking:
                Label("O período é anterior ao início do histórico vinculado ao profissional.", systemImage: "clock.badge.questionmark")
                Text("Os repasses desse período não podem ser apresentados como zero.").foregroundStyle(.secondary)
            case .partial:
                Label("Histórico parcial", systemImage: "exclamationmark.circle")
                Text("O período inclui datas anteriores ao início do histórico vinculado. Os totais abaixo incluem somente os registros vinculados.")
            case .recorded:
                Text("Repasses registrados para sua conta no período selecionado.")
            }
            if let since = value.medidoDesde { LabeledContent("Vínculos registrados desde", value: since) }
        } header: { Text("Alcance do histórico") }
    }

    private func money(_ title: String, _ amount: Decimal) -> some View {
        LabeledContent(title, value: LARIFinancialReport.money(amount))
    }
    private func load() async {
        guard app.phase == .ready, let user = app.user, user.canReadOwnPayments, !resource.isLoading else { return }
        await resource.load(app: app) { try await OwnPaymentsService(api: app.api).read(period: period, user: user) }
    }
}
