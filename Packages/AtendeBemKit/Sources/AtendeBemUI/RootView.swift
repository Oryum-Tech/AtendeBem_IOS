import SwiftUI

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
                case .ready: MainTabs().id(app.contextID)
                case .changePassword: PasswordChangeView()
                case .recoverableError(let detail):
                    VStack {
                        RetryState(title: "Não foi possível abrir sua clínica", detail: detail) {
                            Task { await app.loadContext() }
                        }
                        Button("Sair da conta", role: .destructive) { Task { await app.signOut() } }
                            .controlSize(.large).padding()
                    }
                }
            }
            .accessibilityHidden(scenePhase != .active)
            if scenePhase != .active {
                Rectangle().fill(.background).ignoresSafeArea()
                BrandLogoView().frame(width: 140, height: 40)
            }
        }
        .environment(app)
        .tint(Brand.accent)
        .task { await app.start() }
    }
}

private enum ClinicTab: String, CaseIterable {
    case today = "Hoje", agenda = "Agenda", prescriptions = "Receitas"
    var symbol: String {
        switch self { case .today: "house"; case .agenda: "calendar"; case .prescriptions: "doc.text" }
    }
}

struct MainTabs: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selection = ClinicTab.today
    @State private var preferences = WorkspacePreferences()
    @State private var showSearch = false
    private var available: [ClinicTab] {
        [.today] + (app.user?.canReadAgenda == true ? [.agenda] : []) + (app.user?.canPrescribe == true ? [.prescriptions] : [])
    }
    var body: some View {
        TabView(selection: $selection) {
            ForEach(available, id: \.self) { tab in
                NavigationStack {
                    destination(tab)
                    #if os(iOS)
                        .toolbar(.hidden, for: .tabBar)
                    #endif
                }
                .tabItem { Label(tab.rawValue, systemImage: tab.symbol) }.tag(tab)
            }
        }
        #if os(iOS)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                navigationPill(size: 52, selectedPadding: 18)
                navigationPill(size: 48, selectedPadding: 15)
            }
            .padding(.horizontal, 8).padding(.vertical, 4)

        }
        #else
        .toolbar { Button("Buscar", systemImage: "magnifyingglass") { showSearch = true } }
        #endif
        .sheet(isPresented: $showSearch) { NavigationStack { ClinicSearchView() } }
        .environment(preferences)
        .preferredColorScheme(preferences.appearance.colorScheme)
        .task(id: app.contextID) {
            guard let user = app.user else { return }
            preferences.configure(user: user, clinicID: app.activeClinicID)
            if !available.contains(selection) { selection = .today }
        }
        .onChange(of: available) { _, tabs in if !tabs.contains(selection) { selection = .today } }
    }
    #if os(iOS)
    private func navigationPill(size: CGFloat, selectedPadding: CGFloat) -> some View {
        HStack(spacing: 2) {
            ForEach(available, id: \.self) { tab in
                Button {
                    if reduceMotion { selection = tab }
                    else { withAnimation(.easeInOut(duration: 0.22)) { selection = tab } }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: tab.symbol).font(.system(size: 20)).frame(width: 22, height: 22)
                        if selection == tab { Text(tab.rawValue).font(.system(size: 14.5, weight: .semibold)).lineLimit(1) }
                    }
                    .padding(.horizontal, selection == tab ? selectedPadding : 0)
                    .frame(minWidth: size, minHeight: size)
                    .foregroundStyle(selection == tab ? Color.white : Color.primary)
                    .background {
                        if selection == tab { Capsule().fill(Color(red: 9/255, green: 101/255, blue: 80/255)) }
                    }
                }.buttonStyle(.plain).accessibilityLabel(tab.rawValue)
                    .accessibilityAddTraits(selection == tab ? [.isSelected] : [])
            }
            Button { showSearch = true } label: {
                Image(systemName: "magnifyingglass").font(.system(size: 20)).frame(width: size, height: size)
            }.buttonStyle(.plain).accessibilityLabel("Buscar no AtendeBem")
        }.padding(6).background(.regularMaterial, in: Capsule()).fixedSize(horizontal: true, vertical: false)
    }
    #endif

    @ViewBuilder private func destination(_ tab: ClinicTab) -> some View {
        switch tab { case .today: TodayView(); case .agenda: AgendaView(); case .prescriptions: PrescriptionQueueView() }
    }
}

private struct ClinicSearchView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        MoreView(searchMode: true).toolbar { Button("Fechar") { dismiss() } }
    }
}
