import XCTest

final class AnimeDBSTVUITests: XCTestCase {
    private var app: XCUIApplication!
    private var remote: XCUIRemote!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        remote = XCUIRemote.shared
    }

    func testHomeSearchCatalogDetailAndLoginFlow() throws {
        app.launch()

        let homeCard = app.buttons["home_anime_card"].firstMatch
        let heroCard = app.buttons["hero_slide_card"].firstMatch
        XCTAssertTrue(heroCard.waitForExistence(timeout: 35) || homeCard.waitForExistence(timeout: 10), "Home feed did not load")
        sleep(3)
        attachScreenshot(named: "01_Inicio")

        // Navigate to Buscar tab (.searchable + live query)
        moveToTabBarAndSelect(tabTitle: "Buscar")
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 10), "Native tvOS .searchable missing")
        sleep(2)
        attachScreenshot(named: "02_Buscar_Inicial")

        let focusedQuickTerm = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'quick_term_' AND hasFocus == 1")).firstMatch
        var landed = false
        for _ in 0..<8 {
            if focusedQuickTerm.exists {
                landed = true
                break
            }
            remote.press(.down)
            usleep(280_000)
        }
        XCTAssertTrue(landed, "Could not focus quick search term")
        remote.press(.select)

        let resultsHeader = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Resultados para")).firstMatch
        XCTAssertTrue(resultsHeader.waitForExistence(timeout: 20), "Search results header did not appear")
        XCTAssertTrue(app.buttons["search_result_card"].firstMatch.waitForExistence(timeout: 15), "Search result card did not load")
        sleep(2)
        attachScreenshot(named: "03_Buscar_Resultados")

        // Open anime detail from search result -> test tab reselect pop-to-root
        focusFirstMatchingButton(identifier: "search_result_card")
        let epBtn = app.buttons["detail_episode_button"].firstMatch
        XCTAssertTrue(epBtn.waitForExistence(timeout: 20), "Anime detail episodes did not load")
        sleep(2)
        attachScreenshot(named: "04_Detalle")

        moveToTabBarAndSelect(tabTitle: "Buscar")
        let returnedToSearchRoot = app.buttons["search_result_card"].firstMatch.waitForExistence(timeout: 10) || app.buttons["quick_term_Naruto"].exists
        XCTAssertTrue(returnedToSearchRoot, "Reselecting Buscar tab did not pop back to Buscar root")
        XCTAssertFalse(app.buttons["detail_episode_button"].exists, "Detail view stayed on Buscar stack")

        // Catalog tab
        moveToTabBarAndSelect(tabTitle: "Catálogo")
        XCTAssertTrue(app.buttons["catalog_anime_card"].firstMatch.waitForExistence(timeout: 20), "Catalog cards did not load")
        sleep(2)
        attachScreenshot(named: "05_Catalogo")

        // Account / Login tab
        moveToTabBarAndSelect(tabTitle: "Cuenta")
        XCTAssertTrue(app.textFields["login_email_field"].waitForExistence(timeout: 10), "Login field missing")
        XCTAssertTrue(app.secureTextFields["login_password_field"].exists, "Password field missing")
        XCTAssertTrue(app.buttons["login_submit_button"].exists, "Login submit button missing")
        attachScreenshot(named: "06_Cuenta_Login")
    }

    private func moveToTabBarAndSelect(tabTitle: String) {
        for _ in 0..<5 {
            remote.press(.up)
            usleep(200_000)
        }
        let target = app.buttons[tabTitle].firstMatch
        for _ in 0..<8 {
            if target.exists && target.hasFocus {
                remote.press(.select)
                return
            }
            remote.press(.right)
            usleep(220_000)
        }
        for _ in 0..<8 {
            if target.exists && target.hasFocus {
                remote.press(.select)
                return
            }
            remote.press(.left)
            usleep(220_000)
        }
    }

    private func focusFirstMatchingButton(identifier: String) {
        let focused = app.buttons.matching(NSPredicate(format: "identifier == %@ AND hasFocus == 1", identifier)).firstMatch
        for _ in 0..<10 {
            if focused.exists {
                remote.press(.select)
                return
            }
            remote.press(.down)
            usleep(280_000)
        }
        XCTFail("Could not focus button '\(identifier)'")
    }

    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
