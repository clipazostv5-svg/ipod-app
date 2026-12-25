import XCTest

/// Toca los botones de abajo como lo haría una persona.
final class Pestanas: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
        app.launchArguments = ["-pcAddress", "127.0.0.1:8020", "-pcCode", "clave-de-prueba"]
        app.launch()
    }

    private func tab(_ name: String) -> XCUIElement { app.tabBars.buttons[name].firstMatch }

    private func open(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 15), "No aparece \(element)")
        for _ in 0..<6 where !element.isHittable || element.frame.maxY > tab("Música").frame.minY - 70 { app.swipeUp(velocity: .slow) }
        element.tap()
    }

    private func labelled(_ text: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch }

    func testMusicaVuelveDesdeDosNiveles() {
        let home = app.staticTexts["Tu música"]
        XCTAssertTrue(home.waitForExistence(timeout: 20))
        open(labelled("Artistas"))
        XCTAssertTrue(app.navigationBars["Artistas"].waitForExistence(timeout: 5))
        open(labelled("Melendi"))
        XCTAssertTrue(app.navigationBars["Melendi"].waitForExistence(timeout: 5))
        tab("Música").tap()
        XCTAssertTrue(app.navigationBars["Melendi"].waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.navigationBars["Artistas"].exists)
        XCTAssertTrue(labelled("Artistas").waitForExistence(timeout: 5))
        tab("Música").tap()   // ya en el inicio: sube arriba
        sleep(1)
        XCTAssertTrue(home.isHittable)
        open(labelled("Artistas"))   // y se puede volver a entrar
        XCTAssertTrue(app.navigationBars["Artistas"].waitForExistence(timeout: 5))
        tab("Viaje").tap(); tab("Música").tap()   // cambiar de pestaña no te saca de donde estabas
        XCTAssertTrue(app.navigationBars["Artistas"].waitForExistence(timeout: 5))
    }

    func testDeslizarQuitaLaBarra() {
        let bar = app.descendants(matching: .any)["Barra de la canción"].firstMatch
        for way in [CGVector(dx: 0.95, dy: 0.5), CGVector(dx: 0.3, dy: 2)] {
            open(labelled("Artistas"))
            open(labelled("Melendi"))
            open(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Prueba")).firstMatch)
            XCTAssertTrue(bar.waitForExistence(timeout: 5))
            sleep(1)
            XCTAssertTrue(bar.exists, "La barra desaparece sola")
            bar.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).press(forDuration: 0.05, thenDragTo: bar.coordinate(withNormalizedOffset: way))
            XCTAssertTrue(bar.waitForNonExistence(timeout: 5), "Deslizar no quita la barra")
            tab("Música").tap()
        }
    }

    func testClipazosVuelveDesdeUnCanal() {
        tab("Clipazos").tap()
        XCTAssertTrue(app.staticTexts["Tus canales"].waitForExistence(timeout: 20))
        open(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Canal de prueba")).firstMatch)
        XCTAssertTrue(app.navigationBars["Canal de prueba"].waitForExistence(timeout: 5))
        tab("Clipazos").tap()
        XCTAssertTrue(app.navigationBars["Canal de prueba"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Tus canales"].exists)
    }

    func testAprobarAbreClipazosYVuelve() {
        tab("Clipazos").tap()
        open(app.buttons["Ver y aprobar"].firstMatch)
        XCTAssertTrue(app.staticTexts["Pantalla: #biblioteca/review"].waitForExistence(timeout: 40), "No abre lo que hay por aprobar")
        app.buttons.matching(NSPredicate(format: "label IN %@", ["Done", "OK", "Listo", "Close", "Cerrar"])).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Tus canales"].waitForExistence(timeout: 10))
        open(labelled("Todos los números"))
        XCTAssertTrue(app.navigationBars["Todos los números"].waitForExistence(timeout: 5))
    }
}
