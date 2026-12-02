import XCTest

/// A hardware keyboard on iPhone and iPad, end to end: keys reach the chart
/// and ⌘Z/⇧⌘Z reach the game. The mapping has unit tests; what broke in Just
/// Kakuro was delivery, which only a running app shows. (XCUITest on iOS does
/// not deliver Escape or Backspace; those are covered by the mapping tests.)
@MainActor
final class KeyboardUITests: XCTestCase {
    func testKeysMarkTheChartAndCommandZUndoes() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestResetState", "-NurikabeScreenshotScene", "hint"]
        app.launch()
        let board = app.otherElements["board"]
        XCTAssertTrue(board.waitForExistence(timeout: 15))
        let before = board.label

        // The first arrow puts the cursor on the top-left cell, a blank one in
        // this scene; Space cycles it to sea.
        app.typeKey(.rightArrow, modifierFlags: [])
        app.typeKey(" ", modifierFlags: [])
        XCTAssertNotEqual(board.label, before, "Space marked the cell")
        let marked = board.label

        app.typeKey("z", modifierFlags: .command)
        XCTAssertEqual(board.label, before, "⌘Z undid it")
        XCTAssertTrue(app.buttons["Redo"].isEnabled)

        app.typeKey("z", modifierFlags: [.command, .shift])
        XCTAssertEqual(board.label, marked, "⇧⌘Z redid it")
    }
}
