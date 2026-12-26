import XCTest

/// Captures the signed-in screens used for App Store listing material.
/// Credentials arrive only through the test runner environment
/// (`ATENDEBEM_UITEST_EMAIL` / `ATENDEBEM_UITEST_PASSWORD`); nothing is stored.
/// The test only navigates and captures: it never creates, edits, purchases or deletes.
final class StoreCaptureUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    @MainActor
    func testCaptureSignedInScreens() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let email = environment["ATENDEBEM_UITEST_EMAIL"], let password = environment["ATENDEBEM_UITEST_PASSWORD"],
              !email.isEmpty, !password.isEmpty else {
            throw XCTSkip("Requer ATENDEBEM_UITEST_EMAIL e ATENDEBEM_UITEST_PASSWORD no ambiente do runner.")
        }
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(pt-BR)", "-AppleLocale", "pt_BR"]
        app.launch()
        if app.buttons["login.clinic"].waitForExistence(timeout: 5) {
            app.buttons["login.clinic"].tap()
            XCTAssertTrue(app.buttons["login.useEmail"].waitForExistence(timeout: 5))
            app.buttons["login.useEmail"].tap()
        }
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))

        if app.textFields["login.email"].waitForExistence(timeout: 10) {
            capture(app, "00-login")
            try type(email, into: app.textFields["login.email"], in: app)
            try type(password, into: app.secureTextFields["login.password"], in: app)
            XCTAssertTrue(app.buttons["login.submit"].isEnabled)
            app.buttons["login.submit"].tap()
        }

        // iPhone shows a tab bar; iPad (`.sidebarAdaptable`) shows the same tabs as buttons in a top bar.
        let workspace = NSPredicate(format: "exists == true")
        let anchor = app.tabBars.firstMatch.exists ? app.tabBars.firstMatch : app.buttons["workspace.agenda"].firstMatch
        let opened = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: workspace, object: anchor)], timeout: 60)
        XCTAssertTrue(opened == .completed || app.tabBars.firstMatch.exists || app.buttons["workspace.agenda"].firstMatch.exists,
                      "A área autenticada não abriu em 60 s.")
        sleep(4)
        dismissPasswordSavePrompt(app)
        capture(app, "01-hoje")

        for (index, title) in [("02", "Agenda"), ("03", "Pacientes"), ("04", "Mais")] {
            guard openTab(title, in: app) else { continue }
            sleep(4)
            capture(app, "\(index)-\(title.lowercased())")
            if title == "Agenda" {
                // Verify the segmented control actually switched instead of trusting a single tap.
                for mode in ["Lista", "Semana"] where app.buttons[mode].exists {
                    for _ in 0..<3 where !app.buttons[mode].isSelected {
                        app.buttons[mode].tap()
                        sleep(2)
                    }
                    sleep(3)
                    capture(app, "\(index)-agenda-\(mode.lowercased())")
                }
                if app.buttons["Dia"].exists { app.buttons["Dia"].tap(); sleep(2) }
                let waitingRoom = app.staticTexts["Sala de espera e atendimentos"].firstMatch
                if waitingRoom.exists, waitingRoom.isHittable {
                    waitingRoom.tap()
                    sleep(4)
                    capture(app, "\(index)-agenda-sala-de-espera")
                    goBack(app)
                }
            }
            if title == "Pacientes" {
                // Open the first patient's record; the list only exists when the demo clinic has patients.
                // The first cell is the search field; a patient row is the first cell that carries a name label.
                _ = app.cells.firstMatch.waitForExistence(timeout: 5)
                let rows = app.cells.allElementsBoundByIndex.prefix(12)
                let isPatientRow: (XCUIElement) -> Bool = { row in
                    guard row.isHittable, row.staticTexts.count > 0 else { return false }
                    // Skip the "10 pacientes" section header, which is also exposed as a cell.
                    return !row.staticTexts.firstMatch.label.localizedCaseInsensitiveContains("paciente")
                }
                if let firstPatient = rows.first(where: isPatientRow),
                   !app.staticTexts["Nenhum paciente"].exists {
                    firstPatient.tap()
                    sleep(4)
                    // Only a real record changes the navigation title; an empty list keeps "Pacientes".
                    guard !app.navigationBars["Pacientes"].exists else { continue }
                    capture(app, "\(index)-paciente")
                    let chart = app.buttons["patient.clinicalChart"].firstMatch
                    if chart.exists, chart.isHittable {
                        chart.tap()
                        sleep(5)
                        capture(app, "\(index)-paciente-prontuario")
                        goBack(app)
                    }
                    goBack(app)
                }
            }
        }

        // Mais > Configurações > Minha conta e acesso > Assinatura e compras Apple
        let settings = app.buttons["more.settings"].exists ? app.buttons["more.settings"] : app.staticTexts["Configurações"].firstMatch
        // "Configurações" sits in the last group of the More list; scroll until it is on screen.
        for _ in 0..<4 where !(settings.exists && settings.isHittable) { app.swipeUp(); sleep(1) }
        if settings.waitForExistence(timeout: 5), settings.isHittable {
            settings.tap()
            sleep(3)
            capture(app, "05-configuracoes")
            let account = app.buttons["settings.account"].exists ? app.buttons["settings.account"] : app.staticTexts["Minha conta e acesso"].firstMatch
            if account.waitForExistence(timeout: 5) {
                account.tap()
                sleep(3)
                capture(app, "06-minha-conta")
                let subscription = app.staticTexts["Assinatura e compras Apple"].firstMatch
                for _ in 0..<4 where !(subscription.exists && subscription.isHittable) { app.swipeUp(); sleep(1) }
                if subscription.waitForExistence(timeout: 5), subscription.isHittable {
                    subscription.tap()
                    sleep(6)
                    capture(app, "07-assinatura")
                }
            }
        }
    }

    /// Tabs live in a tab bar on iPhone and in a sidebar or top bar on iPad (`.sidebarAdaptable`).
    @MainActor
    private func openTab(_ title: String, in app: XCUIApplication) -> Bool {
        let destinations = ["Hoje":"today","Agenda":"agenda","Receitas":"prescriptions","Pacientes":"patients","Mais":"more"]
        let candidates = [app.buttons["workspace." + (destinations[title] ?? title)], app.tabBars.buttons[title], app.buttons[title].firstMatch, app.staticTexts[title].firstMatch]
        for attempt in 0..<2 {
            if let target = candidates.first(where: { $0.exists && $0.isHittable }) { target.tap(); return true }
            // A system sheet (password save, notifications) may still cover the tab bar.
            if attempt == 0 { dismissPasswordSavePrompt(app, within: 5) }
        }
        return false
    }

    @MainActor
    private func goBack(_ app: XCUIApplication) {
        let back = app.navigationBars.buttons.element(boundBy: 0)
        if back.exists, back.isHittable { back.tap() } else { app.swipeRight() }
        sleep(2)
    }

    /// iOS offers to save the typed password after sign-in; the sheet would cover the first capture.
    /// The sheet can take several seconds to appear on slower simulators, so poll instead of a single check.
    @MainActor
    @discardableResult
    private func dismissPasswordSavePrompt(_ app: XCUIApplication, within seconds: Int = 10) -> Bool {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deadline = Date().addingTimeInterval(TimeInterval(seconds))
        repeat {
            for host in [app, springboard] {
                for label in ["Agora Não", "Not Now"] {
                    let button = host.buttons[label].firstMatch
                    if button.exists, button.isHittable { button.tap(); sleep(1); return true }
                }
            }
            sleep(1)
        } while Date() < deadline
        return false
    }

    /// SwiftUI fields in a scrolling form do not always take focus on the first tap.
    @MainActor
    private func type(_ text: String, into field: XCUIElement, in app: XCUIApplication) throws {
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        for attempt in 0..<4 {
            if attempt.isMultiple(of: 2) { field.tap() } else { field.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
            if app.keyboards.firstMatch.waitForExistence(timeout: 3), (field.value(forKey: "hasKeyboardFocus") as? Bool) != false {
                field.typeText(text)
                return
            }
        }
        throw XCTSkip("O campo \(field.identifier) não recebeu foco do teclado no Simulator.")
    }

    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "store-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
