import SwiftUI
#if os(iOS)
import UIKit
#endif

public struct AtendeBemRootView: View {
    @State private var app = AppState()
    @Environment(\.scenePhase) private var scenePhase

    public init() {}

    public var body: some View {
        ZStack {
            Group {
                switch app.phase {
                case .loading: ProgressView("Abrindo sua clínica…")
                case .signedOut: LoginView()
                case .installationUnavailable(let detail):
                    NavigationStack {
                        VStack(spacing: 16) {
                            RetryState(title: "Não foi possível verificar a instalação", detail: detail) {
                                Task { await app.start() }
                            }
                            NavigationLink("Privacidade e suporte") { PrivacySupportView() }
                            DeletionReceiptAccessButton()
                        }.padding()
                    }
                case .ready: MainTabs().id(app.contextID)
                case .accountOnly, .subscriptionRequired:
                    NavigationStack { AccountAccessView() }
                case .changePassword: PasswordChangeView()
                case .recoverableError(let detail):
                    NavigationStack {
                        VStack {
                            RetryState(title: "Não foi possível abrir sua clínica", detail: detail) {
                                Task { await app.loadContext() }
                            }
                            if app.user != nil {
                                NavigationLink("Excluir minha conta") { AccountDeletionView() }
                                    .padding()
                            }
                            DeletionReceiptAccessButton().padding()
                            Button("Sair da conta", role: .destructive) { Task { await app.signOut() } }
                                .controlSize(.large).padding()
                        }
                    }
                }
            }
            .accessibilityHidden(app.shouldHideContent(in: scenePhase))
            if app.shouldHideContent(in: scenePhase) {
                Rectangle().fill(.background).ignoresSafeArea()
                BrandLogoView().frame(width: 140, height: 40)
            }
        }
        .environment(app)
        .tint(Brand.accent)
        .alert("Assinatura confirmada", isPresented: Binding(
            get: { app.purchaseConfirmation != nil },
            set: { if !$0 { app.purchaseConfirmation = nil } }
        )) {
            Button("OK") { app.purchaseConfirmation = nil }
        } message: {
            Text(app.purchaseConfirmation ?? "")
        }
        .task { await app.start() }
        .task(id: ObjectIdentifier(app.subscriptions)) { await app.subscriptions.observe(app: app) }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await app.subscriptions.reconcileUnfinished(app: app)
        }
        .onChange(of: app.phase) { _, _ in
            if app.phase == .ready || app.phase == .subscriptionRequired {
                Task { await app.subscriptions.reconcileUnfinished(app: app) }
            }
        }
        .sheet(item: $app.deletionReceipt, onDismiss: { app.deletionReceiptDetail = nil }) { saved in
            NavigationStack { AccountDeletionReceiptView(saved: saved, notice: app.deletionReceiptDetail).id(saved.id) }
        }
    }
}

private struct AccountAccessView: View {
    @Environment(AppState.self) private var app
    var body: some View {
        List {
            Section {
                Text(app.phase == .accountOnly ? "Sua conta" : "Acesso da clínica").font(.title2.bold())
                Text(app.phase == .accountOnly ? "Sua conta está disponível. Selecione uma clínica vinculada para continuar." : "Confira a assinatura da clínica para continuar usando os recursos profissionais.")
            }
            ForEach(app.clinics) { clinic in
                Button(clinic.nome) { Task { await app.switchClinic(clinic) } }
                    .disabled(clinic.id == app.activeClinicID)
            }
            if app.activeClinicID != nil {
                NavigationLink("Ver planos e restaurar compras") { AppleSubscriptionView() }
            }
            NavigationLink("Excluir minha conta") { AccountDeletionView() }
            NavigationLink("Privacidade e suporte") { PrivacySupportView() }
            Button("Atualizar acesso") { Task { await app.loadContext() } }
            Button("Sair da conta", role: .destructive) { Task { await app.signOut() } }
        }.navigationTitle("AtendeBem")
    }
}

struct MainTabs: View {
    @Environment(AppState.self) private var app
    @State private var keyboardVisible = false
    @State private var selection = WorkspaceDestination.today
    @State private var preferences = WorkspacePreferences()

    var body: some View {
        tabs
            #if os(iOS)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !keyboardVisible { ClinicDock(destinations: preferences.destinations, selection: $selection) }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboardVisible = true }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardVisible = false }
            #else
            .adaptiveAppTabs()
            #endif
            .environment(preferences)
            .preferredColorScheme(preferences.appearance.colorScheme)
            .task(id: app.contextID) {
                guard let user = app.user else { return }
                preferences.configure(user: user, clinicID: app.activeClinicID, environment: app.environment)
                if !preferences.destinations.contains(selection) { selection = preferences.destinations.first ?? .today }
            }
            .onChange(of: preferences.destinations) { _, destinations in
                if !destinations.contains(selection) { selection = destinations.first ?? .today }
            }
    }

    private var tabs: some View {
        TabView(selection: $selection) {
            ForEach(preferences.destinations) { destination in
                NavigationStack { destinationView(destination) }
                    #if os(iOS)
                    .toolbar(.hidden, for: .tabBar)
                    #endif
                    .tabItem { Label(destination.title, systemImage: destination.symbol) }
                    .tag(destination)
            }
        }
    }

    @ViewBuilder
    private func destinationView(_ destination: WorkspaceDestination) -> some View {
        switch destination {
        case .today: TodayView()
        case .agenda: AgendaView()
        case .patients: PatientsView()
        case .prescriptions:
            if app.user?.canPrescribe == true && app.user?.canReadPatients == true {
                PatientsView(prescriptionInbox: true)
            } else { RestrictedState() }
        case .lari: LARIChatView()
        case .finance: FinancialDashboardView()
        case .more: MoreView()
        }
    }
}

private extension View {
    @ViewBuilder
    func adaptiveAppTabs() -> some View {
        if #available(iOS 18.0, macOS 15.0, *) {
            self.tabViewStyle(.sidebarAdaptable)
        } else {
            self
        }
    }
}

struct ClinicDock: View {
    let destinations: [WorkspaceDestination]
    @Binding var selection: WorkspaceDestination
    @Namespace private var highlight
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var size
    var body: some View {
        ViewThatFits(in: .horizontal) {
            buttons(showLabel: !size.isAccessibilitySize)
            buttons(showLabel: false)
        }.padding(6)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().stroke(Brand.line.opacity(0.85)))
            .shadow(color: Brand.navy.opacity(0.18), radius: 16, y: 8)
            .padding(.horizontal, 12).padding(.vertical, 10)
    }
    private func buttons(showLabel: Bool) -> some View {
        HStack(spacing: 2) {
            ForEach(destinations) { item in
                let active = selection == item
                Button {
                    withAnimation(reduced ? nil : .spring(duration: 0.42, bounce: 0.12)) { selection = item }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 21, weight: .semibold))
                        if active && showLabel && item != .more {
                            Text(item.title).font(.subheadline.bold()).fixedSize()
                        }
                    }.padding(.horizontal, active && showLabel && item != .more ? 18 : 0)
                        .frame(minWidth: 52, minHeight: 52)
                        .foregroundStyle(active ? Color.white : Brand.muted)
                        .background {
                            if active { Capsule().fill(Brand.primary).matchedGeometryEffect(id: "selected", in: highlight) }
                        }.contentShape(Capsule())
                }.buttonStyle(.plain).accessibilityLabel(item.title)
                    .accessibilityAddTraits(active ? .isSelected : [])
                    .accessibilityIdentifier("workspace.\(item.rawValue)")
            }
        }.fixedSize()
    }
}
