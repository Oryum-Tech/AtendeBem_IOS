import Testing
@testable import AtendeBemCore

@Test func academicAndUnknownPlansCannotBeSoldByTheClinicalApp() {
    for (plan, product) in [("pln_residencia", "io.atendebem.residencia.monthly"),
                            ("pln_residente", "io.atendebem.residente.monthly"),
                            ("pln_future", "io.atendebem.future.monthly")] {
        #expect(!NativeClinicalPlans.supportsRegistration(planID: plan))
        #expect(!NativeClinicalPlans.supportsSale(planID: plan, productID: product))
    }
    #expect(!NativeClinicalPlans.registrationProfessions.contains(.residente))
    // Preserve decoding/login of existing academic accounts; never promote a role.
    #expect(RegistrationProfession(rawValue: "residente") == .residente)
    #expect(!NativeClinicalPlans.supportsSale(planID: "pln_clinica", productID: "io.atendebem.residente.monthly"))
    #expect(!NativeClinicalPlans.supportsSale(planID: "pln_clinica", productID: "io.atendebem.future.monthly"))
}

@Test func clinicalPlansRetainTheirExactMonthlyProductAssociations() {
    for (plan, product) in ["pln_consultorio": "medico", "pln_clinica": "clinica",
                            "pln_fisio": "fisioterapia", "pln_odonto": "odontologia",
                            "pln_psico": "psicologia", "pln_fono": "fonoaudiologia", "pln_nutri": "nutricao"] {
        #expect(NativeClinicalPlans.supportsRegistration(planID: plan))
        #expect(NativeClinicalPlans.supportsSale(planID: plan, productID: "io.atendebem.\(product).monthly"))
        #expect(!NativeClinicalPlans.supportsSale(planID: plan, productID: "io.atendebem.\(product).yearly"))
    }
}
