import SwiftUI
import AtendeBemCore

struct PatientCPFRow: View {
    let patientID: String
    let maskedCPF: String?
    @Environment(AppState.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var disclosure: PatientCPFDisclosure?
    @State private var disclosureScope: Scope?

    private struct Scope: Equatable {
        let patientID: String
        let context: UUID
        let userID: String?
        let roles: [String]
        let ready: Bool
        let active: Bool
    }

    private var scope: Scope {
        Scope(patientID: patientID, context: app.contextID, userID: app.user?.id,
              roles: app.user?.papeis.sorted() ?? [], ready: app.phase == .ready, active: scenePhase == .active)
    }

    private var visibleDisclosure: PatientCPFDisclosure? {
        guard scenePhase == .active, disclosureScope == scope, scope.ready,
              app.user?.canRevealPatientCPF == true else { return nil }
        return disclosure
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let value = visibleDisclosure?.formattedCPF {
                LabeledContent("CPF", value: value)
                    .privacySensitive()
                    .accessibilityIdentifier("patient.cpf.value")
            } else {
                LabeledContent("CPF", value: maskedCPF ?? "Protegido")
            }
            if let state = visibleDisclosure {
                if state.cpf != nil {
                    Button("Ocultar CPF", systemImage: "eye.slash") { state.hide() }
                        .accessibilityIdentifier("patient.cpf.hide")
                } else {
                    Button {
                        guard let user = app.user else { return }
                        Task { await state.reveal(user: user) }
                    } label: {
                        HStack {
                            Label("Mostrar CPF", systemImage: "eye")
                            if state.isLoading { ProgressView().accessibilityLabel("Consultando CPF") }
                        }
                    }
                    .disabled(state.isLoading)
                    .accessibilityIdentifier("patient.cpf.reveal")
                }
                if state.isUnavailable {
                    Text("CPF indisponível para consulta. Confira o cadastro ou tente novamente.")
                        .font(.footnote).foregroundStyle(.secondary)
                        .accessibilityIdentifier("patient.cpf.unavailable")
                }
                if let error = state.failure {
                    Text(message(for: error)).font(.footnote).foregroundStyle(.secondary)
                        .accessibilityIdentifier("patient.cpf.failure")
                }
            }
        }
        .buttonStyle(.borderless)
        .task(id: scope) {
            clear()
            let requested = scope
            guard requested.ready, requested.active, app.user?.canRevealPatientCPF == true else { return }
            let requestContext = await app.api.requestContextID()
            guard !Task.isCancelled, requested == scope else { return }
            disclosure = PatientCPFDisclosure(api: app.api, patientID: patientID, context: requestContext) {
                app.contextID == requested.context && app.user?.id == requested.userID &&
                app.user?.papeis.sorted() == requested.roles && app.phase == .ready
            }
            disclosureScope = requested
        }
        .onChange(of: scope) { _, _ in clear() }
        .onDisappear { clear() }
    }

    private func clear() {
        disclosure?.invalidate()
        disclosure = nil
        disclosureScope = nil
    }
}
