import XCTest

final class AtendeBemUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testAppLaunchesAndPresentsAnInteractiveScreen() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(pt-BR)", "-AppleLocale", "pt_BR"]
        app.launch()
        if app.buttons["login.clinic"].waitForExistence(timeout: 5) {
            app.buttons["login.clinic"].tap()
            XCTAssertTrue(app.buttons["login.useEmail"].waitForExistence(timeout: 5))
            app.buttons["login.useEmail"].tap()
        }

        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons.firstMatch.exists || app.textFields.firstMatch.exists || app.secureTextFields.firstMatch.exists)
        if app.textFields["login.email"].waitForExistence(timeout: 5) {
            attachScreen(app, named: "entrada-sem-autenticacao")
        }
    }

    @MainActor
    func testSignInRequiresCredentialsWhenSignedOut() throws {
        let app = XCUIApplication()
        app.launch()
        if app.buttons["login.clinic"].waitForExistence(timeout: 5) {
            app.buttons["login.clinic"].tap()
            XCTAssertTrue(app.buttons["login.useEmail"].waitForExistence(timeout: 5))
            app.buttons["login.useEmail"].tap()
        }
        let email = app.textFields["login.email"]
        guard email.waitForExistence(timeout: 10) else { throw XCTSkip("A sessão existente é preservada; teste requer aparelho sem login.") }
        XCTAssertFalse(app.buttons["login.submit"].isEnabled)
        email.tap()
        email.typeText("homologacao@example.invalid")
        XCTAssertFalse(app.buttons["login.submit"].isEnabled, "E-mail sozinho não autoriza entrar.")
    }

    @MainActor
    func testPrivacyAccessibleBeforeAuthentication() throws {
        let app = XCUIApplication()
        app.launch()
        if app.buttons["login.clinic"].waitForExistence(timeout: 5) {
            app.buttons["login.clinic"].tap()
            XCTAssertTrue(app.buttons["login.useEmail"].waitForExistence(timeout: 5))
            app.buttons["login.useEmail"].tap()
        }
        guard app.textFields["login.email"].waitForExistence(timeout: 10) else { throw XCTSkip("A sessão existente é preservada.") }
        let privacy = app.buttons["Privacidade e suporte"]
        if !privacy.isHittable { app.swipeUp() }
        XCTAssertTrue(privacy.waitForExistence(timeout: 5))
        privacy.tap()
        XCTAssertTrue(app.staticTexts["Seus dados no aplicativo"].waitForExistence(timeout: 5))
        attachScreen(app, named: "privacidade-antes-do-login")
    }

    @MainActor
    func testRegistrationAccessibleBeforeAuthenticationWithoutCreatingAnAccount() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(pt-BR)", "-AppleLocale", "pt_BR"]
        app.launch()
        if app.buttons["login.clinic"].waitForExistence(timeout: 5) {
            app.buttons["login.clinic"].tap()
            XCTAssertTrue(app.buttons["login.useEmail"].waitForExistence(timeout: 5))
            app.buttons["login.useEmail"].tap()
        }
        guard app.textFields["login.email"].waitForExistence(timeout: 10) else {
            throw XCTSkip("A sessão existente é preservada; não capturar dados autenticados.")
        }
        let discover = app.buttons["login.discoverAtendeBem"]
        for _ in 0..<6 {
            if discover.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(discover.isHittable, "O cadastro deve estar acessível antes do login.")
        discover.tap()
        XCTAssertTrue(app.navigationBars["Criar conta"].waitForExistence(timeout: 10))
        let clinicName = app.textFields["registration.clinicName"]
        XCTAssertTrue(clinicName.waitForExistence(timeout: 10), "O cadastro deve apresentar o campo da clínica.")
        attachScreen(app, named: "apresentacao-do-cadastro-sem-dados")
        let next = app.buttons["registration.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        next.tap()
        XCTAssertTrue(clinicName.exists)
        clinicName.tap()
        clinicName.typeText("Clínica de teste\n")
        XCTAssertTrue(app.buttons["registration.profession"].waitForExistence(timeout: 5) ||
                      app.descendants(matching: .any)["registration.profession"].exists)
        next.tap()
        let name = app.textFields["registration.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Pessoa de Teste\n")
        XCTAssertTrue(app.textFields["registration.email"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func attachScreen(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testHomeShortcutsOpenTheirOwnDestination() throws {
        let app = XCUIApplication()
        for (identifier, title) in [("home.prescription", "Receitas"), ("home.exams", "Exames"), ("home.consultation", "Consulta"), ("home.lari", "LARI")] {
            app.launch()
            let shortcut = app.buttons[identifier]
            guard shortcut.waitForExistence(timeout: 10) else {
                throw XCTSkip("Requer sessão de homologação com perfil clínico e quatro atalhos visíveis. Não modifica login nem preferências.")
            }
            shortcut.tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5), "O atalho \(identifier) deve abrir \(title).")
            if identifier != "home.lari" { XCTAssertFalse(app.navigationBars["LARI"].exists) }
            app.terminate()
        }
    }

    @MainActor
    func testAgendaDayAndListHaveDifferentPresentations() throws {
        let app = XCUIApplication()
        app.launch()
        if app.buttons["login.clinic"].waitForExistence(timeout: 5) {
            app.buttons["login.clinic"].tap()
            XCTAssertTrue(app.buttons["login.useEmail"].waitForExistence(timeout: 5))
            app.buttons["login.useEmail"].tap()
        }
        guard app.buttons["workspace.agenda"].waitForExistence(timeout: 10) else { throw XCTSkip("Requer sessão de homologação com Agenda habilitada.") }
        app.buttons["workspace.agenda"].tap()
        let dateButton = app.buttons["agenda.day"]
        XCTAssertTrue(dateButton.waitForExistence(timeout: 5))
        XCTAssertTrue(dateButton.isHittable)
        XCTAssertGreaterThanOrEqual(dateButton.frame.height, 44)
        XCTAssertGreaterThan(dateButton.frame.minX, app.frame.minX)
        XCTAssertLessThan(dateButton.frame.maxX, app.frame.maxX)
        XCTAssertFalse(app.staticTexts["Agenda do dia"].exists)
        XCTAssertTrue(app.buttons["agenda.previous"].isHittable)
        XCTAssertTrue(app.buttons["agenda.today"].isHittable)
        XCTAssertTrue(app.buttons["agenda.next"].isHittable)
        let selector = app.segmentedControls["agenda.displayMode"]
        XCTAssertTrue(selector.waitForExistence(timeout: 5))
        selector.buttons["Lista"].tap()
        XCTAssertTrue(selector.buttons["Lista"].isSelected)
        selector.buttons["Dia"].tap()
        XCTAssertTrue(selector.buttons["Dia"].isSelected)
        selector.buttons["Semana"].tap()
        XCTAssertTrue(selector.buttons["Semana"].isSelected)
        XCTAssertTrue(dateButton.isHittable)
    }
}
