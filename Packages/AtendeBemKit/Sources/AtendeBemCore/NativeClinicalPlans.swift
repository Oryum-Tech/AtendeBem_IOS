import Foundation

/// New sales and registration supported by the distributed clinical app.
/// Historical transactions use their full recognized catalog for reconciliation.
public enum NativeClinicalPlans {
    private static let productsByPlan = [
        "pln_consultorio": "io.atendebem.medico.monthly",
        "pln_clinica": "io.atendebem.clinica.monthly",
        "pln_fisio": "io.atendebem.fisioterapia.monthly",
        "pln_odonto": "io.atendebem.odontologia.monthly",
        "pln_psico": "io.atendebem.psicologia.monthly",
        "pln_fono": "io.atendebem.fonoaudiologia.monthly",
        "pln_nutri": "io.atendebem.nutricao.monthly",
    ]
    public static let registrationProfessions: [RegistrationProfession] = [
        .medico, .fisioterapeuta, .dentista, .psicologo, .fonoaudiologo, .nutricionista,
    ]
    public static func supportsRegistration(planID: String) -> Bool { productsByPlan[planID] != nil }
    public static func supportsSale(planID: String, productID: String) -> Bool {
        productsByPlan[planID] == productID
    }
}
