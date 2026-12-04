import XCTest

/// End-to-end checks of the app against a real server with demo data
/// (`TEST_RUNNER_CT_TEST_SERVER`, default http://127.0.0.1:8765). The iOS
/// workflow starts that server; never point these tests at real data.
@MainActor
final class CapitalTrackerUITests: XCTestCase {
  static var server: String {
    ProcessInfo.processInfo.environment["CT_TEST_SERVER"] ?? "http://127.0.0.1:8765"
  }

  override func setUp() {
    continueAfterFailure = false
  }

  /// Starts the app signed in to the test server. Debug-only launch
  /// arguments pick the tab and month (AppModel.applyDebugLaunchArguments).
  func launch(tab: String? = nil, month: String? = nil) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["-server.origin", Self.server, "-debug.showAmounts", "YES"]
    if let tab { app.launchArguments += ["-debug.tab", tab] }
    if let month { app.launchArguments += ["-debug.month", month] }
    app.launch()
    return app
  }

  func reveal(_ element: XCUIElement, in app: XCUIApplication) {
    var attempts = 0
    while !(element.exists && element.isHittable) && attempts < 12 {
      app.swipeUp()
      attempts += 1
    }
    XCTAssertTrue(element.isHittable, "\(element) is not reachable")
  }

  /// Closes the keyboard, which otherwise covers the buttons and the tab bar.
  func dismissKeyboard(in app: XCUIApplication) {
    let done = app.buttons["Done"].firstMatch
    if done.exists && done.isHittable {
      done.tap()
    } else if app.keyboards.count > 0 {
      app.keyboards.buttons.element(boundBy: app.keyboards.buttons.count - 1).tap()
    }
    _ = app.keyboards.firstMatch.waitForNonExistence(timeout: 5)
  }

  /// Any element whose label contains `text` (rows are buttons and menus,
  /// not plain static texts).
  func element(_ text: String, in app: XCUIApplication) -> XCUIElement {
    app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
  }

  func expectToast(_ texts: [String], in app: XCUIApplication) {
    let toast = app.descendants(matching: .any)["toast"]
    XCTAssertTrue(toast.waitForExistence(timeout: 10), "no toast")
    XCTAssertTrue(texts.contains(toast.label), "unexpected toast: \(toast.label)")
  }

  /// The latest month with saved balances on the test server.
  func latestMonth() async throws -> String {
    let url = URL(string: Self.server + "/api/months")!
    let (data, _) = try await URLSession.shared.data(from: url)
    let months = try JSONDecoder().decode([[String: String]].self, from: data).compactMap { $0["month"] }
    return try XCTUnwrap(months.max())
  }

  func testConnectsToTheServer() {
    let app = XCUIApplication()
    app.launchArguments = ["-server.origin", ""]
    app.launch()
    let address = app.textFields["server.address"]
    XCTAssertTrue(address.waitForExistence(timeout: 10))
    address.tap()
    address.typeText(Self.server)
    app.buttons["Continue"].tap()
    XCTAssertTrue(element("Total family balance", in: app).waitForExistence(timeout: 15))
  }

  func testAddsAndSavesIncome() {
    let app = launch(tab: "income", month: "2031-01")
    let name = app.textFields["entry.name"]
    XCTAssertTrue(name.waitForExistence(timeout: 15))
    name.tap()
    name.typeText("UI test income")
    let amount = app.textFields["entry.amount"]
    amount.tap()
    amount.typeText("12.34")
    app.buttons["Add income"].tap()
    XCTAssertTrue(element("UI test income", in: app).waitForExistence(timeout: 5))
    dismissKeyboard(in: app)
    let save = app.buttons["Save income"]
    reveal(save, in: app)
    save.tap()
    expectToast(["Income saved."], in: app)
  }

  func testUnsavedChangesAreGuarded() {
    let app = launch(tab: "income", month: "2031-02")
    let name = app.textFields["entry.name"]
    XCTAssertTrue(name.waitForExistence(timeout: 15))
    name.tap()
    name.typeText("Draft row 77")
    let amount = app.textFields["entry.amount"]
    amount.tap()
    amount.typeText("1")
    app.buttons["Add income"].tap()
    XCTAssertTrue(element("Draft row 77", in: app).waitForExistence(timeout: 5))
    dismissKeyboard(in: app)
    app.tabBars.buttons["Home"].tap()
    XCTAssertTrue(element("Discard unsaved changes?", in: app).waitForExistence(timeout: 5))
  }

  func testSavesTheLatestMonth() async throws {
    let month = try await latestMonth()
    let app = launch(tab: "balances", month: month)
    XCTAssertTrue(element("Accounts updated", in: app).waitForExistence(timeout: 15))
    let save = app.buttons["Save month"]
    reveal(save, in: app)
    save.tap()
    // The integration tests may leave new accounts without a balance.
    expectToast(["Month saved.", "Partial month saved. You can fill in the rest later."], in: app)
  }
}
