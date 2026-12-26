import AtendeBemCore
import SwiftUI

struct LoginView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var entered: Bool
    @AppStorage("io.atendebem.usedEmail") private var usedEmail = false
    init(clinicAccess: Bool = false) { _entered = State(initialValue: clinicAccess) }
    @State private var useEmail = false
    @State private var email = ""
    @State private var password = ""
    @State private var code = ""
    @State private var ticket: String?
    @State private var isWorking = false
    @State private var error: String?
    @State private var sheet: LoginSheet?
    @FocusState private var focus: Field?

    private enum Field: Hashable { case email, password, code }
    private enum LoginSheet: String, Identifiable { case reset; var id: String { rawValue } }
    private var maskedAccount: String {
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = address.first, let separator = address.lastIndex(of: "@"),
              separator > address.startIndex else { return "Sua conta" }
        return "\(first)•••\(address[separator...])"
    }

    private var isValid: Bool {
        if ticket != nil { return code.utf8.count == 6 && code.utf8.allSatisfy { (48...57).contains($0) } }
        return email.contains("@") && !password.isEmpty
    }

    var body: some View {
        NavigationStack {
            Group {
                if entered {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            ClinicMark(width: 88).padding(.bottom, 20)
                            Text(ticket == nil ? "Boas-vindas de volta" : "Confirme seu acesso")
                                .font(.largeTitle.weight(.heavy)).tracking(-1)
                            if ticket == nil {
                                if !useEmail {
                                    Button {
                                        withAnimation { useEmail = true }
                                        focus = .email
                                    } label: {
                                        ViewThatFits(in: .horizontal) {
                                            HStack { emailMethod; Spacer(); lastUsed }
                                            VStack(alignment: .leading, spacing: 4) { emailMethod; lastUsed }
                                        }.padding(.horizontal, 20).padding(.vertical, 8)
                                            .frame(maxWidth: .infinity, minHeight: 60)
                                            .foregroundStyle(Brand.background)
                                            .background(Brand.ink, in: RoundedRectangle(cornerRadius: 18))
                                    }.buttonStyle(.plain).accessibilityIdentifier("login.useEmail")
                                } else {
                                    signInForm
                                }
                                NavigationLink { RegistrationView() } label: {
                                    Text("Criar conta da clínica").fontWeight(.semibold)
                                }.frame(minHeight: 44).disabled(isWorking)
                                    .accessibilityIdentifier("login.discoverAtendeBem")
                                if !useEmail { DeletionReceiptAccessButton() }
                                NavigationLink("Privacidade e suporte") { PrivacySupportView() }.frame(minHeight: 44)
                                Button("Voltar") {
                                    focus = nil
                                    password = ""; error = nil; useEmail = false; entered = false
                                }.frame(minHeight: 44).disabled(isWorking)
                            } else { signInForm }
                        }.frame(maxWidth: 440, alignment: .leading).padding(22)
                            .frame(maxWidth: .infinity)
                    }.background(Brand.background)
                } else {
                    ClinicWelcome { withAnimation { entered = true } }
                }
            }
            .inlineTitle()
            .onChange(of: scenePhase) { _, phase in
                if phase == .active, ticket != nil, !isWorking { focus = .code }
            }
            .sheet(item: $sheet) { _ in PasswordResetView(email: email) }
        }
        .tint(Brand.accent)
    }

    private var emailMethod: some View {
        Label("Continuar com e-mail", systemImage: "envelope").font(.headline).fixedSize(horizontal: false, vertical: true)
    }
    @ViewBuilder private var lastUsed: some View {
        if usedEmail {
            Text("Último usado").font(.caption.bold()).foregroundStyle(Brand.ink)
                .padding(.horizontal, 9).padding(.vertical, 5).background(Brand.soft, in: Capsule())
        }
    }

    private var signInForm: some View {
        VStack(alignment: .leading, spacing: 14) {
            if ticket != nil {
                Label("Etapa 2 de 2 · \(maskedAccount)", systemImage: "lock.shield")
                    .font(.subheadline.bold()).foregroundStyle(Brand.muted)
                Section {
                    TextField("Código de 6 dígitos", text: $code).otpInput().focused($focus, equals: .code)
                        .accessibilityIdentifier("login.mfa")
                } header: { Text("Verificação em duas etapas") } footer: { Text("Use o código do seu aplicativo autenticador.") }
            } else {
                Group {
                    FormField(title: "E-mail") {
                        TextField("E-mail", text: $email).emailInput().focused($focus, equals: .email)
                            .submitLabel(.next).onSubmit { focus = .password }
                            .accessibilityIdentifier("login.email")
                    }
                    FormField(title: "Senha") {
                        SecureField("Senha", text: $password).textContentType(.password).focused($focus, equals: .password)
                            .submitLabel(.go).onSubmit { if isValid && !isWorking { Task { await submit() } } }
                            .accessibilityIdentifier("login.password")
                    }
                }
            }
            Section {
                if let error { Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.red) }
                Button { Task { await submit() } } label: {
                    HStack {
                        Spacer()
                        if isWorking { ProgressView() }
                        Text(ticket == nil ? "Entrar" : "Verificar e entrar").fontWeight(.semibold)
                        Spacer()
                    }.frame(minHeight: 44)
                }.buttonStyle(.borderedProminent).disabled(!isValid || isWorking)
                    .accessibilityIdentifier("login.submit")
                if ticket == nil {
                    Button("Esqueci minha senha") { sheet = .reset }.frame(minHeight: 44)
                    DeletionReceiptAccessButton()
                } else {
                    Button("Usar outra conta") { ticket = nil; code = ""; error = nil; focus = .email }
                        .frame(minHeight: 44).disabled(isWorking)
                }
            }
        }.textFieldStyle(.roundedBorder).controlSize(.large)
    }

    private func submit() async {
        guard !isWorking else { return }
        isWorking = true
        error = nil
        defer { isWorking = false }
        do {
            if let ticket {
                try await app.verifyMFA(ticket: ticket, code: code)
                usedEmail = true
                code = ""
            } else {
                ticket = try await app.login(email: email.trimmingCharacters(in: .whitespacesAndNewlines), password: password)
                password = ""
                if ticket != nil { focus = .code } else { usedEmail = true }
            }
        } catch {
            if error as? APIError == .http(401) {
                self.error = ticket == nil ? "Confira seu e-mail e sua senha." : "Código inválido ou expirado. Tente novamente."
            } else { self.error = message(for: error) }
        }
    }
}

struct PasswordResetView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State var email: String
    @State private var isWorking = false
    @State private var error: String?
    @State private var sent = false

    var body: some View {
        NavigationStack {
            Form {
                if sent {
                    Section {
                        Label("Confira seu e-mail", systemImage: "envelope")
                        Text("Se este e-mail estiver cadastrado, você receberá um link para redefinir sua senha.")
                        Button("Concluir") { dismiss() }.frame(minHeight: 44)
                    }
                } else {
                    Section {
                        FormField(title: "E-mail") { TextField("E-mail", text: $email).emailInput() }
                    }
                    Section {
                        if let error { Text(error).foregroundStyle(.red) }
                        Button("Enviar link") { Task { await send() } }
                            .disabled(!email.contains("@") || isWorking).frame(minHeight: 44)
                        if isWorking { ProgressView("Enviando…") }
                    }
                }
            }.formStyle(.grouped).navigationTitle("Recuperar acesso").inlineTitle()
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } } }
        }
    }

    private func send() async {
        guard !isWorking else { return }
        isWorking = true
        error = nil
        defer { isWorking = false }
        do {
            try await app.requestPasswordReset(email: email.trimmingCharacters(in: .whitespacesAndNewlines))
            sent = true
        } catch { self.error = message(for: error) }
    }
}

struct PasswordChangeView: View {
    @Environment(AppState.self) private var app
    @State private var current = ""
    @State private var new = ""
    @State private var confirmation = ""
    @State private var isWorking = false
    @State private var error: String?

    private var isValid: Bool {
        !current.isEmpty && new.count >= 12 && new != current && new == confirmation &&
        new.range(of: "[A-Za-z]", options: .regularExpression) != nil &&
        new.range(of: "[0-9]", options: .regularExpression) != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section { Text("Defina uma nova senha para continuar com segurança.") }
                Section {
                    FormField(title: "Senha atual") { SecureField("Senha atual", text: $current).textContentType(.password) }
                    FormField(title: "Nova senha") { SecureField("Nova senha", text: $new).textContentType(.newPassword) }
                    FormField(title: "Confirme a nova senha") { SecureField("Confirme a nova senha", text: $confirmation).textContentType(.newPassword) }
                } footer: { Text("Use pelo menos 12 caracteres, incluindo uma letra e um número.") }
                Section {
                    if let error { Text(error).foregroundStyle(.red) }
                    Button("Salvar nova senha") { Task { await save() } }
                        .disabled(!isValid || isWorking).frame(minHeight: 44)
                    if isWorking { ProgressView("Salvando…") }
                }
                Section {
                    NavigationLink("Excluir minha conta") { AccountDeletionView() }
                        .disabled(isWorking)
                        .accessibilityIdentifier("passwordChange.accountDeletion")
                    NavigationLink("Privacidade e suporte") { PrivacySupportView() }
                        .disabled(isWorking)
                } footer: {
                    Text("Você pode excluir sua conta usando sua credencial atual, sem definir uma nova senha.")
                }
                Button("Sair", role: .destructive) { Task { await app.signOut() } }.disabled(isWorking)
            }.formStyle(.grouped).navigationTitle("Atualizar senha")
        }
    }

    private func save() async {
        guard !isWorking else { return }
        isWorking = true
        error = nil
        defer { isWorking = false }
        do {
            _ = try await app.api.changePassword(current: current, new: new)
            current = ""; new = ""; confirmation = ""
            await app.loadContext()
        } catch { self.error = message(for: error); await app.checkSession(after: error) }
    }
}
