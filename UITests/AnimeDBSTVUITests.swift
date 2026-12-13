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

        // Catalog tab + verify Cargar más focus handoff & D-pad navigation on Page 2
        moveToTabBarAndSelect(tabTitle: "Catálogo")
        XCTAssertTrue(app.buttons["catalog_anime_card"].firstMatch.waitForExistence(timeout: 20), "Catalog cards did not load")
        sleep(2)
        attachScreenshot(named: "05_Catalogo")

        let loadMoreBtn = app.buttons["adbs_cat_load_more"].firstMatch
        if loadMoreBtn.waitForExistence(timeout: 8) {
            for _ in 0..<25 {
                if loadMoreBtn.hasFocus { break }
                remote.press(.down)
                usleep(220_000)
            }
            XCTAssertTrue(loadMoreBtn.hasFocus, "Should reach 'Cargar más' from any column in Catalog")
            remote.press(.select)

            let focusedCatalogCard = app.buttons.matching(NSPredicate(format: "identifier == 'catalog_anime_card' AND hasFocus == 1")).firstMatch
            XCTAssertTrue(focusedCatalogCard.waitForExistence(timeout: 15), "Focus must move onto a Page 2 Catalog card after 'Cargar más'")
            let firstPage2Label = focusedCatalogCard.label
            attachScreenshot(named: "05b_Catalogo_Pagina2")

            remote.press(.right)
            usleep(350_000)
            XCTAssertTrue(focusedCatalogCard.exists, "Pressing Right after Cargar más must keep focus on a catalog card")
            XCTAssertNotEqual(focusedCatalogCard.label, firstPage2Label, "Pressing Right after Cargar más must move to next card")

            remote.press(.up)
            usleep(350_000)
            XCTAssertTrue(focusedCatalogCard.exists, "Pressing Up after Cargar más must move cleanly to previous row card without jumping to top")
        }

        // Account / Login tab
        moveToTabBarAndSelect(tabTitle: "Cuenta")
        XCTAssertTrue(app.textFields["login_email_field"].waitForExistence(timeout: 10), "Login field missing")
        XCTAssertTrue(app.secureTextFields["login_password_field"].exists, "Password field missing")
        XCTAssertTrue(app.buttons["login_submit_button"].exists, "Login submit button missing")
        attachScreenshot(named: "06_Cuenta_Login")
    }

    private func moveToTabBarAndSelect(tabTitle: String) {
        let allTabs = app.tabBars.buttons
        for _ in 0..<18 {
            if allTabs.allElementsBoundByIndex.contains(where: { $0.hasFocus }) {
                break
            }
            remote.press(.up)
            usleep(200_000)
        }
        let target = allTabs[tabTitle].firstMatch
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
