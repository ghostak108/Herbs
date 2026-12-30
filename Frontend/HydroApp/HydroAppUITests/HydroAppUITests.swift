import XCTest

/// Oberflächentests (C73): die wichtigsten Wege einmal durchgehen, immer mit simuliertem Gerät (`UITestMode` in der App).
/// Gewartet wird auf Elemente, nie auf feste Zeiten. Gesucht wird nach sichtbaren Texten: So fällt auf, wenn ein Knopf
/// für VoiceOver und Sprachsteuerung anders heißt, als er aussieht.
final class HydroAppUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: Tests

    /// Willkommen → Einrichtung bis zum Ende → Startseite.
    @MainActor func testEinrichtungBisStart() {
        launch(welcome: true)
        tap(app.buttons["Einrichten"])
        tap(app.buttons["Weiter"])                                  // erst aktiv, wenn das Gerät gefunden ist
        see(app.textFields["Name deines Herbs"])
        tap(app.buttons["Weiter"])
        see(text(beginning: "Gemacht für"))
        tap(app.buttons["Weiter"])
        see(app.staticTexts["Alles bereit"])
        tap(app.buttons["Los geht’s"])
        see(tab("Start"))
        XCTAssertTrue(wait(tab("Start"), "isSelected == true"))
    }

    /// Jeder Tab lässt sich öffnen und zeigt seinen Inhalt.
    @MainActor func testAlleTabs() {
        launch()
        for (name, sentence) in [("Pflege", "So versorgt Herbs deine Kräuter."), ("Meldungen", "Das war zuletzt los."),
                                 ("Einstellungen", "Dein Herbs und diese App.")] {
            tap(tab(name))
            see(text(beginning: sentence))
        }
        tap(tab("Verlauf"))
        see(app.buttons["1 Tag"].firstMatch)
        tap(tab("Start"))
        XCTAssertTrue(wait(tab("Start"), "isSelected == true"))
    }

    /// Pumpe pausieren und wieder nach Plan laufen lassen.
    @MainActor func testPumpePausieren() {
        launch(tab: "care")
        let pause = app.buttons["Pause"], on = app.buttons["Einschalten"]
        // In einer Ruhezeit des Plans heißt der Knopf „Einschalten“; danach läuft die Pumpe und lässt sich pausieren.
        see(app.buttons.matching(NSPredicate(format: "label IN {'Pause', 'Einschalten'}")).firstMatch)
        if on.exists { tap(on) }
        tap(pause)
        tap(app.buttons["Weiter gießen"])
        see(app.buttons.matching(NSPredicate(format: "label IN {'Pause', 'Einschalten'}")).firstMatch)
    }

    /// Automatisches Düngen ein- und ausschalten; das Blatt schließt mit „Fertig“.
    @MainActor func testAutomatischDuengen() {
        launch(tab: "care")
        tap(app.buttons["Düngen einstellen"])
        let toggle = app.switches["Automatisch düngen"].firstMatch
        see(toggle)
        let before = toggle.value as? String ?? ""
        let after = before == "1" ? "0" : "1"
        tap(toggle)
        XCTAssertTrue(wait(toggle, "value == '\(after)'"), "Schalter folgt nicht")
        XCTAssertTrue(wait(toggle, "isEnabled == true"), "Schalter bleibt gesperrt")
        tap(toggle)
        XCTAssertTrue(wait(toggle, "value == '\(before)'"), "Schalter geht nicht zurück")
        tap(app.buttons["Fertig"])
        XCTAssertTrue(toggle.waitForNonExistence(timeout: 10))
    }

    /// Zeitraum einer Karte im Verlauf umschalten.
    @MainActor func testVerlaufZeitraum() {
        launch(tab: "simpleHistory")
        let day = app.buttons["1 Tag"].firstMatch, week = app.buttons["7 Tage"].firstMatch
        tap(day)
        XCTAssertTrue(wait(day, "isSelected == true"))
        tap(week)
        XCTAssertTrue(wait(week, "isSelected == true"))
        XCTAssertFalse(day.isSelected)
    }

    /// „Alles gelesen“ räumt auf und verschwindet dann selbst.
    @MainActor func testMeldungenGelesen() {
        launch(tab: "messages")
        let all = app.buttons["Alles gelesen"]
        see(all)
        let unread = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Neu. '"))
        XCTAssertGreaterThan(unread.count, 0)
        tap(all)
        XCTAssertTrue(all.waitForNonExistence(timeout: 10))
        XCTAssertTrue(unread.firstMatch.waitForNonExistence(timeout: 10))
    }

    /// Einstellungen → Hilfe → Suche findet ein Thema.
    @MainActor func testHilfeSuche() {
        launch(tab: "settings")
        tap(button(beginning: "Hilfe"))
        let search = app.searchFields.firstMatch
        tap(search)
        search.typeText("Pumpe")
        see(button(beginning: "", containing: "umpe"))
        XCTAssertFalse(text(beginning: "Nichts gefunden").exists)
    }

    /// Meine Kräuter: hinzufügen, ändern, entfernen; danach ist die Seite wieder leer.
    @MainActor func testMeineKraeuter() {
        launch(tab: "settings")
        tap(button(beginning: "Meine Kräuter"))
        see(app.staticTexts["Noch nichts eingepflanzt"])
        tap(app.buttons["Kraut hinzufügen"])
        XCTAssertFalse(app.buttons["Hinzufügen"].isEnabled)
        tap(app.buttons["Pfefferminze"])
        XCTAssertTrue(wait(app.buttons["Pfefferminze"], "isSelected == true"))
        tap(app.buttons["Hinzufügen"])
        let mint = button(beginning: "Pfefferminze", containing: "Heute eingesetzt")
        tap(mint)
        XCTAssertFalse(app.buttons["Sichern"].isEnabled)
        tap(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Kraut' AND (value == 'Pfefferminze' OR label CONTAINS 'Pfefferminze')")).firstMatch)
        tap(app.buttons["Dill"])
        tap(app.buttons["Sichern"])
        tap(button(beginning: "Dill", containing: "Heute eingesetzt"))
        tap(app.buttons["Aus dem Turm nehmen"])
        see(app.staticTexts["Noch nichts eingepflanzt"])
    }

    /// Tipp aufs Widget: aus einem anderen Tab zu den Werten und zurück zur Bühne, im Entwicklermodus zum Dashboard.
    @MainActor func testWidgetLinks() {
        launch(tab: "care")
        see(text(beginning: "So versorgt Herbs"))
        app.open(URL(string: "herbs-widget://values")!)
        XCTAssertTrue(wait(tab("Start"), "isSelected == true"))
        let grip = app.buttons["Zurück zum Start"]
        XCTAssertTrue(wait(grip, "isHittable == true"), "Werte-Seite nicht zu sehen")
        app.open(URL(string: "herbs-widget://start")!)
        XCTAssertTrue(wait(grip, "isHittable == false"), "Bühne nicht zu sehen")

        launch(tab: "events", developer: true)
        see(tab("Ereignisse"))
        app.open(URL(string: "herbs-widget://values")!)
        XCTAssertTrue(wait(tab("Dashboard"), "isSelected == true"))
    }

    /// Entwicklermodus: Kalibrierung bis vor den Pumpenstart. Der Testlauf selbst wird hier nie ausgelöst.
    @MainActor func testKalibrierungBisPumpenstart() {
        launch(tab: "settings", developer: true)
        tap(button(beginning: "Dosierung"))
        tap(button(beginning: "Düngerpumpe einmessen"))
        tap(app.buttons["Weiter"])
        tap(app.buttons["Weiter"])
        see(app.buttons["Testlauf starten"])
        XCTAssertFalse(app.buttons["Lauf abbrechen"].exists)
        tap(app.buttons["Schließen"])
        XCTAssertTrue(app.buttons["Testlauf starten"].waitForNonExistence(timeout: 10))
    }

    // MARK: Hilfen

    @MainActor private func launch(tab: String = "home", developer: Bool = false, welcome: Bool = false) {
        app = XCUIApplication()
        app.launchArguments = ["-UITestMode", "-UITestTab", tab, "-UITestDeveloper", developer ? "YES" : "NO",
                               "-UITestWelcome", welcome ? "YES" : "NO", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launch()
    }

    @MainActor private func tab(_ name: String) -> XCUIElement { app.tabBars.buttons[name] }

    @MainActor private func text(beginning start: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
    }

    @MainActor private func button(beginning start: String, containing part: String = "") -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "(%@ == '' OR label BEGINSWITH %@) AND (%@ == '' OR label CONTAINS %@)", start, start, part, part)).firstMatch
    }

    @MainActor private func wait(_ element: XCUIElement, _ condition: String, timeout: TimeInterval = 10) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: condition), object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    @MainActor private func see(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 15), "fehlt: \(element)", file: file, line: line)
    }

    /// Wartet, bis das Element antippbar ist, und rollt sonst weiter.
    @MainActor private func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        see(element, file: file, line: line)
        if !wait(element, "isHittable == true AND isEnabled == true", timeout: 8) {
            for _ in 0..<5 where !element.isHittable { app.swipeUp(velocity: .slow) }
        }
        XCTAssertTrue(wait(element, "isHittable == true AND isEnabled == true"), "nicht antippbar: \(element)", file: file, line: line)
        element.tap()
    }
}
