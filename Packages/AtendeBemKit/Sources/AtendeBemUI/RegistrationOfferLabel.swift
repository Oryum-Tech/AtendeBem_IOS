import AtendeBemCore
import SwiftUI

/// Marketing follows the public catalog, just like the registration form.
struct RegistrationOfferLabel: View {
    @Environment(AppState.self) private var app
    @State private var offer: RegistrationPlan?

    var body: some View {
        Text(offer.map { "Há planos com \($0.trialDias) dias grátis, sem cartão. Confira as condições ao escolher seu plano." }
             ?? "Conheça os recursos e as condições de cadastro.")
            .task {
                do {
                    let plans = try await app.registration.plans()
                    guard !Task.isCancelled else { return }
                    offer = plans.first { NativeClinicalPlans.supportsRegistration(planID: $0.id) && $0.trialDias >= 14 && $0.semCartao }
                } catch { offer = nil }
            }
    }
}
