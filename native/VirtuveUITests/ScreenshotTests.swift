//  ScreenshotTests.swift — smoke test: the five tab roots render in the demo household.
import XCTest

final class ScreenshotTests: ShotCase {
    func testTabRoots() {
        let app = launch()
        XCTAssertTrue(app.otherElements["tabbar"].waitForExistence(timeout: 12) || app.buttons["Šovakar"].waitForExistence(timeout: 5))
        for (tab, name) in [("recipes", "00-tab-Receptes"), ("kitchen", "00-tab-Virtuve"), ("shopping", "00-tab-Pirkumi"), ("household", "00-tab-Mes")] {
            app.buttons[["recipes": "Receptes", "kitchen": "Virtuve", "shopping": "Pirkumi", "household": "Mēs"][tab]!].firstMatch.tap()
            shot(app, name, wait: 1.2)
        }
    }
}
