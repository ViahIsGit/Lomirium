// SPDX-License-Identifier: GPL-2.0-or-later

import XCTest

final class TouchariumUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testLaunchShowsTouchariumAndSetupOrHomeControls() throws {
        let app = XCUIApplication()
        app.launch()

        // Fresh launch opens Setup Wizard or shows Home Screen when already installed.
        let wizardTitle = app.navigationBars["Ubuntu Touch Setup"]
        let homeLabel = app.staticTexts["Toucharium"]
        XCTAssertTrue(
            wizardTitle.waitForExistence(timeout: 8) || homeLabel.waitForExistence(timeout: 8),
            "Expected Toucharium Home or Setup Wizard on launch"
        )
    }

    @MainActor
    func testSettingsAndDeveloperToolsAccessible() throws {
        let app = XCUIApplication()
        app.launch()

        // Close wizard if presented over an existing install, or inspect import button on fresh install
        let closeButton = app.buttons["Close"]
        if closeButton.waitForExistence(timeout: 3) {
            closeButton.tap()
        }

        let settingsButton = app.buttons["Settings"]
        if settingsButton.waitForExistence(timeout: 4) {
            settingsButton.tap()
            XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
            app.buttons["Done"].tap()
        }

        let devToolsButton = app.buttons["Developer Tools"]
        if devToolsButton.waitForExistence(timeout: 4) {
            devToolsButton.tap()
            XCTAssertTrue(app.navigationBars["Developer Tools"].waitForExistence(timeout: 5))
            app.buttons["Done"].tap()
        }
    }
}
