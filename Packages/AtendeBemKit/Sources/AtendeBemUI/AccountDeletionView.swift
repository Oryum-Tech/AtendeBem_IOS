import SwiftUI
import AtendeBemCore

struct AccountDeletionView: View {
    @Environment(AppState.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var password = ""
    @State private var mfa = ""
    @State private var working = false
    @State private var confirmation = false
    @State private var deliveryAttempted = false
    @State private var authenticatedStatus: AccountDeletionReceipt?
    @State private var error: String?
    @State private var intention = UUID()
    @State private var challenge: AccountDeletionChallenge?
    @State private var isVisible = false
    @State private var appleAuthorization = AppleDeletionAuthorization()

    var body: some View {
        Form {
            Section {
                Label("Excluir minha conta", systemImage: "person.crop.circle.badge.minus").font(.headline)
                Text("Esta ação exclui sua conta de acesso ao AtendeBem e os dados pessoais abrangidos pelo processo, em todas as clínicas.")
                Text("Os prontuários e documentos com guarda obrigatória permanecem sob responsabilidade das clínicas. A exclusão da sua conta não apaga o histórico clínico dos pacientes.")
            }
            if let user = app.user {
                Section("Conta que será excluída") { LabeledContent("E-mail", value: user.email) }
            }
            Section {
                Text("Excluir a conta não cancela uma assinatura Apple. Confira suas assinaturas antes de continuar para evitar futuras cobranças.")
                Link("Gerenciar assinaturas Apple", destination: URL(string: "https://apps.apple.com/account/subscriptions")!)
            }
            Section {
                if let challenge {
                    if challenge.requerApple {
                        Label("Confirme com sua conta Apple", systemImage: "apple.logo")
                        Text("Sua conta está vinculada à Apple. Ao confirmar a exclusão, a Apple verificará sua identidade para revogar esse acesso.")
                    } else {
                        SecureField("Senha atual", text: $password).textContentType(.password)
                            .accessibilityIdentifier("account.deletion.password")
                    }
                    if challenge.mfaHabilitado {
                        TextField("Código do autenticador", text: $mfa).otpInput()
                            .accessibilityIdentifier("account.deletion.mfa")
                    }
                } else if working {
                    ProgressView("Verificando os requisitos da conta")
                } else {
                    Button("Verificar requisitos da conta") { Task { await prepareChallenge() } }
                }
            } header: {
                Text("Confirme sua identidade")
            } footer: {
                Text("A confirmação é usada somente para este pedido. Nenhuma senha ou credencial Apple fica salva neste aparelho.")
            }
            if let error {
                Section { Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.red) }
            }
            if let authenticatedStatus {
                Section("Estado informado pelo serviço") {
                    Text(authenticatedStatus.mensagem)
                    LabeledContent("Protocolo existente", value: authenticatedStatus.id.uuidString).textSelection(.enabled)
                    Text("Esta consulta pertence à sessão atual. Ela não cria nem substitui um protocolo privado neste aparelho.").font(.footnote)
                }
            }
            Section("Protocolos neste aparelho") { DeletionReceiptAccessButton() }
            Section {
                Button(role: .destructive) { confirmation = true } label: {
                    HStack {
                        Text(challenge?.requerApple == true ? "Confirmar com Apple e excluir" : "Excluir minha conta")
                        if working { ProgressView() }
                    }.frame(minHeight: 44)
                }
                .disabled(!canSubmit)
                .accessibilityIdentifier("account.deletion.confirm")
            } footer: {
                Text("Você receberá um protocolo privado para acompanhar o resultado neste aparelho. O pedido recebido e a exclusão concluída são etapas diferentes.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Excluir minha conta").inlineTitle()
        .accessibilityIdentifier("account.deletion")
        .confirmationDialog("Excluir sua conta em todas as clínicas?", isPresented: $confirmation, titleVisibility: .visible) {
            Button("Confirmar exclusão da conta", role: .destructive) { Task { await submit() } }
            Button("Voltar", role: .cancel) {}
        } message: {
            Text("Após o início da exclusão, seu acesso será revogado. Assinaturas Apple devem ser gerenciadas separadamente.")
        }
        .task { isVisible = true; await prepareChallenge() }
        .onChange(of: scenePhase) { _, value in if value != .active { clearCredentials() } }
        .onChange(of: app.contextID) { _, _ in clearCredentials(); challenge = nil; authenticatedStatus = nil; appleAuthorization.cancel() }
        .onDisappear { isVisible = false; clearCredentials(); appleAuthorization.cancel() }
    }

    private var canSubmit: Bool {
        guard let challenge, !working, !deliveryAttempted, app.user != nil else { return false }
        return (challenge.requerApple || !password.isEmpty)
            && (!challenge.mfaHabilitado || mfa.range(of: #"^[0-9]{6}$"#, options: .regularExpression) != nil)
    }

    @MainActor private func prepareChallenge() async {
        guard !working, app.user != nil else { return }
        let uiContext = app.contextID
        working = true
        error = nil
        defer { working = false }
        do {
            let context = await app.api.requestContextID()
            let value = try await app.api.deletionChallenge(purpose: .request, intention: intention, expectedContext: context)
            guard isVisible, app.contextID == uiContext else { return }
            challenge = value
        } catch {
            guard isVisible, app.contextID == uiContext else { return }
            challenge = nil
            self.error = message(for: error)
        }
    }

    @MainActor private func submit() async {
        guard canSubmit, let challenge, let ownerID = app.user?.id else { return }
        let uiContext = app.contextID
        let suppliedPassword = password
        let suppliedMFA = mfa.isEmpty ? nil : mfa
        working = true
        error = nil
        clearCredentials()
        defer { working = false }
        do {
            try challenge.validate()
            let context = await app.api.requestContextID()
            let proof: AccountDeletionProof
            if challenge.requerApple {
                let credential = try await app.withAppleSystemAuthorization {
                    try await appleAuthorization.authorize(nonce: challenge.nonceApple)
                }
                guard isVisible, app.contextID == uiContext else { throw CancellationError() }
                proof = try await app.api.deletionAppleProof(challengeID: challenge.desafioId,
                    identityToken: credential.identityToken, authorizationCode: credential.authorizationCode,
                    mfaCode: suppliedMFA, purpose: .request, intention: intention, expectedContext: context)
            } else {
                proof = try await app.api.deletionPasswordProof(challengeID: challenge.desafioId, password: suppliedPassword,
                    mfaCode: suppliedMFA, purpose: .request, intention: intention, expectedContext: context)
            }
            guard isVisible, app.contextID == uiContext else { throw CancellationError() }
            let delivery = try await deliverAccountDeletion(api: app.api, store: app.deletionReceiptStorage,
                ownerID: ownerID, intention: intention, proof: proof, expectedContext: context)
            guard app.contextID == uiContext, app.user?.id == ownerID else { return }
            deliveryAttempted = true
            authenticatedStatus = delivery.outcome == .conflict ? delivery.status : nil
            self.error = delivery.detail
            switch delivery.outcome {
            case .accepted:
                await app.signOut()
                app.deletionReceiptDetail = delivery.detail
                app.deletionReceipt = delivery.saved
            case .uncertain, .conflict:
                // An uncertain response or a conflict never discards the session
                // or replaces an older protocol with prepared B.
                app.deletionReceiptDetail = delivery.detail
                app.deletionReceipt = delivery.saved
            case .rejected:
                self.challenge = nil
                intention = UUID()
                deliveryAttempted = false
            }
        } catch is CancellationError {
            // Leaving the screen must not submit a deletion after Apple returns.
        } catch let failure as AppleDeletionAuthorization.Failure {
            guard isVisible, app.contextID == uiContext else { return }
            self.error = failure.localizedDescription
        } catch {
            guard isVisible, app.contextID == uiContext else { return }
            self.challenge = nil
            self.error = message(for: error) + " Não foi possível preparar um acompanhamento seguro. Nenhum pedido de exclusão foi enviado por esta ação."
        }
    }
    private func clearCredentials() { password = ""; mfa = "" }
}

struct AccountDeletionReceiptView: View {
    let saved: AccountDeletionReceiptStorage.Saved
    let notice: String?
    private let api: APIClient
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var receipt: AccountDeletionReceipt?
    @State private var error: String?
    @State private var loading = false
    @State private var removalConfirmation = false
    @State private var removing = false

    init(saved: AccountDeletionReceiptStorage.Saved, notice: String? = nil) {
        self.saved = saved
        self.notice = notice
        self.api = APIClient(environment: saved.environment)
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("Ambiente deste protocolo", value: saved.environment == .sandbox ? "Teste (Sandbox)" : "Produção")
                if saved.environment == .sandbox {
                    Text("O resultado deste protocolo se refere apenas à conta do ambiente de teste.").font(.footnote)
                }
                Label(title, systemImage: receipt?.estado == .completed ? "checkmark.circle" : "person.crop.circle.badge.clock")
                    .font(.headline)
                LabeledContent("Protocolo", value: saved.receiptID.uuidString).textSelection(.enabled)
                if let notice { Text(notice) }
                if let receipt {
                    Text(receipt.mensagem)
                    ForEach(receipt.retencoes, id: \.self) { Text($0).font(.footnote) }
                } else {
                    Text("Este protocolo foi guardado antes do envio. Somente uma resposta do serviço confirma se o pedido foi recebido ou concluído.")
                    if saved.outcome == .conflict || saved.outcome == .rejected {
                        Text("O serviço não aceitou um novo pedido com este protocolo. Os demais protocolos deste aparelho continuam disponíveis no acompanhamento.")
                    }
                }
            }
            if let error { Section { Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.red) } }
            Section {
                Button { Task { await refresh() } } label: {
                    HStack { Text("Atualizar acompanhamento"); if loading { ProgressView() } }.frame(minHeight: 44)
                }.disabled(loading || removing)
            } footer: {
                Text("O protocolo privado fica protegido neste aparelho. Não envie senhas ou dados de pacientes para acompanhar o pedido.")
            }
            Section {
                Button("Remover protocolo deste aparelho", role: .destructive) { removalConfirmation = true }
                    .disabled(loading || removing).frame(minHeight: 44)
                    .accessibilityIdentifier("account.deletion.receipt.removeLocal")
            } footer: {
                Text("A remoção local não cancela o pedido nem altera sua conta no serviço. Os outros protocolos deste aparelho permanecem guardados.")
            }
        }
        .confirmationDialog("Remover este protocolo apenas deste aparelho?", isPresented: $removalConfirmation, titleVisibility: .visible) {
            Button("Remover acompanhamento local", role: .destructive) { removeFromDevice() }
            Button("Manter protocolo", role: .cancel) {}
        } message: {
            Text("Você perderá o acompanhamento privado deste protocolo neste aparelho. Esta ação não cancela o pedido de exclusão e não apaga sua conta nem dados no serviço. Os outros protocolos serão mantidos.")
        }
        .navigationTitle("Exclusão da conta").inlineTitle()
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fechar") { dismiss() } } }
        .accessibilityIdentifier("account.deletion.receipt")
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await refresh()
            var attempts = 0
            while !Task.isCancelled && !finished && error == nil && attempts < 12 {
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                attempts += 1
                await refresh()
            }
        }
    }
    private var finished: Bool { receipt?.estado == .completed || receipt?.estado == .cancelled || receipt?.estado == .partialFailure || receipt?.estado == .verificationRequired }
    private var title: String {
        switch receipt?.estado {
        case .completed: "Exclusão concluída"
        case .cancelled: "Pedido cancelado"
        case .processing: "Exclusão em processamento"
        case .partialFailure: "Exclusão ainda não concluída"
        case .verificationRequired: "Confirmação adicional necessária"
        case .received: "Pedido recebido"
        case nil: "Acompanhar exclusão"
        }
    }
    @MainActor private func removeFromDevice() {
        guard !removing, !loading else { return }
        removing = true
        defer { removing = false }
        do {
            try AccountDeletionReceiptStorage(environment: saved.environment).removeFromDevice(saved)
            dismiss()
        } catch {
            self.error = "Não foi possível confirmar a remoção local deste protocolo. Atualize o acompanhamento antes de tentar novamente. Os pedidos e os dados do serviço não foram alterados."
        }
    }
    @MainActor private func refresh() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            let current = try await api.accountDeletionReceipt(saved)
            guard !Task.isCancelled else { return }
            if let receipt, current.versao < receipt.versao { return }
            receipt = current
            error = nil
        } catch is CancellationError {} catch {
            self.error = "O serviço ainda não confirmou o resultado deste protocolo. Isso não significa que o pedido foi recusado ou concluído. Mantenha o acompanhamento e tente atualizar mais tarde."
        }
    }
}
