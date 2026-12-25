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

    /// Adelantar mueve la canción de verdad: la barra sigue andando y la canción acaba antes.
    func testAdelantarLaCancion() {
        open(labelled("Artistas"))
        open(labelled("Melendi"))
        open(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Prueba")).firstMatch)
        let bar = app.descendants(matching: .any)["Barra de la canción"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
        let slider = app.descendants(matching: .any)["Posición"].firstMatch
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        func at(_ x: CGFloat) -> XCUICoordinate { slider.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)) }
        func now() -> Int { (slider.value as? String ?? "").split(separator: ":").compactMap { Int($0) }.reduce(0) { $0 * 60 + $1 } }
        at(0.1).press(forDuration: 0.1, thenDragTo: at(0.6))
        var seen = [now()]
        for _ in 0..<4 { sleep(1); seen.append(now()) }
        XCTAssertGreaterThan(seen[0], 10, "No ha adelantado: \(seen)")
        XCTAssertGreaterThan(seen[4], seen[0], "La barra se queda enganchada: \(seen), sonando: \(app.buttons["Pausar"].exists)")
        at(0.9).tap()
        XCTAssertTrue(app.buttons["Pausar"].firstMatch.waitForNonExistence(timeout: 9), "La canción no ha saltado: sigue sonando en \(now())")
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

    /// El recorrido entero: aprobar, deshacer, dejar para luego, elegir día, borrar y terminar.
    func testAprobarVideos() {
        tab("Clipazos").tap()
        open(labelled("Ver y aprobar"))
        let first = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Vídeo nuevo número 1")).firstMatch
        XCTAssertTrue(app.staticTexts["1 de 5"].waitForExistence(timeout: 10))
        XCTAssertTrue(first.exists)
        app.buttons["Aprobar"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["1 de 4"].waitForExistence(timeout: 10))
        app.buttons["Deshacer"].tap()
        XCTAssertTrue(app.staticTexts["1 de 5"].waitForExistence(timeout: 10))
        XCTAssertTrue(first.exists, "Deshacer no devuelve el mismo vídeo")
        app.buttons["Aprobar"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["1 de 4"].waitForExistence(timeout: 10))
        app.buttons["Luego"].tap()
        XCTAssertTrue(app.staticTexts["2 de 4"].waitForExistence(timeout: 5))
        app.buttons["Elegir día"].tap()
        XCTAssertTrue(app.buttons["Aprobar para ese día"].waitForExistence(timeout: 5))
        app.buttons["Aprobar para ese día"].tap()
        XCTAssertTrue(app.staticTexts["2 de 3"].waitForExistence(timeout: 10))
        app.buttons["Borrar"].tap()
        XCTAssertTrue(app.buttons["Borrar para siempre"].waitForExistence(timeout: 5))
        app.buttons["Borrar para siempre"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["2 de 2"].waitForExistence(timeout: 10))
        app.buttons["Luego"].tap()
        XCTAssertTrue(app.staticTexts["Has llegado al final"].waitForExistence(timeout: 5))
        app.buttons["Terminar"].tap()
        XCTAssertTrue(app.staticTexts["2 vídeos por aprobar"].waitForExistence(timeout: 15), "El inicio no se pone al día")
        open(labelled("Todos los números"))
        XCTAssertTrue(app.navigationBars["Todos los números"].waitForExistence(timeout: 5))
    }
}
