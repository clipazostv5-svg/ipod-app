import XCTest

/// Usa el modo rueda como lo haría un pulgar.
final class Rueda: XCTestCase {
    private let app = XCUIApplication()
    private var wheel: XCUIElement { app.descendants(matching: .any)["Rueda"].firstMatch }
    private func row(_ text: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch }
    private func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { wheel.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }

    /// La pantalla de la rueda acaba justo encima de ella; lo que quede más abajo no se ve.
    private func onScreen(_ text: String) -> Bool { row(text).exists && row(text).frame.midY < wheel.frame.minY - 30 }

    override func setUp() {
        continueAfterFailure = false
    }

    private func openWheel() {
        app.launchArguments = ["-wheelClick", "NO"]
        app.launch()
        let open = app.buttons["Modo rueda"]
        XCTAssertTrue(open.waitForExistence(timeout: 20))
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: open)
        waitForExpectations(timeout: 15)
        open.tap()
        XCTAssertTrue(wheel.waitForExistence(timeout: 5))
        XCTAssertTrue(row("Sonando").waitForExistence(timeout: 5))
    }

    /// Al tamaño del iPod: en un iPhone más alto caben todas las filas y no hay nada que deslizar.
    func testDeslizarConElDedo() {
        app.launchArguments = ["-wheelClick", "NO", "-pantalla", "rueda"]
        app.launch()
        XCTAssertTrue(row("Sonando").waitForExistence(timeout: 20))
        XCTAssertFalse(onScreen("Salir"))
        row("Artistas").press(forDuration: 0.05, thenDragTo: row("Sonando"))
        sleep(1)
        XCTAssertTrue(onScreen("Salir"), "Con el dedo no se llega al final")
        XCTAssertFalse(onScreen("Color") && row("Color").isSelected, "Deslizar no debe elegir nada")
        at(0.9, 0.5).press(forDuration: 0.02, thenDragTo: at(0.5, 0.9), withVelocity: .slow, thenHoldForDuration: 0)
        sleep(1)
        XCTAssertFalse(row("Sonando").exists && row("Sonando").isSelected, "Tras deslizar, la rueda no sigue")
    }

    func testGirarElegirYVolver() {
        openWheel()
        XCTAssertTrue(row("Sonando").isSelected)
        at(0.9, 0.5).press(forDuration: 0.02, thenDragTo: at(0.5, 0.9), withVelocity: .slow, thenHoldForDuration: 0)
        XCTAssertFalse(row("Sonando").exists && row("Sonando").isSelected, "Girar no mueve la selección")
        for _ in 0..<3 { at(0.9, 0.5).press(forDuration: 0.02, thenDragTo: at(0.5, 0.9), withVelocity: .slow, thenHoldForDuration: 0) }
        XCTAssertTrue(row("Salir").exists && row("Salir").isSelected, "Girar no llega al final")
        for _ in 0..<4 { at(0.5, 0.9).press(forDuration: 0.02, thenDragTo: at(0.9, 0.5), withVelocity: .slow, thenHoldForDuration: 0) }
        XCTAssertTrue(row("Sonando").exists && row("Sonando").isSelected, "Girar no vuelve arriba")
        row("Artistas").tap()
        XCTAssertTrue(row("Melendi").waitForExistence(timeout: 5))
        row("Melendi").tap()
        XCTAssertTrue(row("Prueba").waitForExistence(timeout: 5))
        at(0.5, 0.1).press(forDuration: 1)      // mantener MENÚ: al principio, sin salir
        XCTAssertTrue(row("Carpetas").waitForExistence(timeout: 5))
        row("Artistas").tap()
        XCTAssertTrue(row("Melendi").waitForExistence(timeout: 5))
        at(0.5, 0.1).tap()                      // un toque: un nivel atrás
        XCTAssertTrue(row("Carpetas").waitForExistence(timeout: 5))
        row("Salir").tap()
        XCTAssertTrue(app.staticTexts["Tu música"].waitForExistence(timeout: 5))
    }
}
