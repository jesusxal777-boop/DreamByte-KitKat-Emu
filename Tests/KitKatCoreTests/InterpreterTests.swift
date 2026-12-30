import XCTest
@testable import KitKatCore

/// Pruebas de que el intérprete Dalvik ejecuta bytecode de verdad:
/// cargan el DEX demo incrustado, lanzan su MainActivity y simulan toques.
final class InterpreterTests: XCTestCase {

    private func findAll(_ view: HostView?, kind: String) -> [HostView] {
        guard let view = view else { return [] }
        var out = view.kind == kind ? [view] : []
        for child in view.children { out += findAll(child, kind: kind) }
        return out
    }
    private func findText(_ view: HostView?, containing text: String) -> HostView? {
        guard let view = view else { return nil }
        if view.text.contains(text) { return view }
        for child in view.children {
            if let found = findText(child, containing: text) { return found }
        }
        return nil
    }

    func testDemoDexSeCargaYParsea() throws {
        let dex = try DexFile(data: DemoDex.data)
        let main = try XCTUnwrap(dex.classes[DemoDex.mainActivityClass])
        XCTAssertEqual(main.superclass, "Landroid/app/Activity;")
        XCTAssertNotNil(main.methods["onCreate(Landroid/os/Bundle;)V"])
        XCTAssertNotNil(main.methods["onClick(Landroid/view/View;)V"])
        XCTAssertTrue(dex.strings.contains("Hola desde Android 4.4.4"))
    }

    func testDemoOnCreateConstruyeUIYToast() throws {
        let bridge = NullBridge()
        let package = try ApkLoader.load(data: DemoDex.data)
        XCTAssertTrue(package.isRawDex)
        let runtime = KitKatRuntime(dexFiles: package.dexFiles, bridge: bridge)
        runtime.launchActivity(className: DemoDex.mainActivityClass, intent: nil)

        let root = try XCTUnwrap(bridge.rootView)
        XCTAssertEqual(root.kind, "LinearLayout")
        XCTAssertEqual(root.orientation, 1)
        XCTAssertNotNil(findText(root, containing: "Hola desde Android 4.4.4"))
        let buttons = findAll(root, kind: "Button")
        XCTAssertEqual(buttons.count, 3)
        XCTAssertEqual(buttons.map { $0.id }, [1, 2, 3])
        XCTAssertEqual(buttons.map { $0.text },
                       ["Contador (Dalvik)", "Cámara del host", "Micrófono del host"])
        XCTAssertTrue(bridge.toasts.contains("KitKat sin JIT funcionando"))
        XCTAssertTrue(bridge.logs.contains { $0.contains("onCreate ejecutado en Dalvik") })
    }

    func testDemoContadorDalvik() throws {
        let bridge = NullBridge()
        let runtime = KitKatRuntime(dexFiles: [try DexFile(data: DemoDex.data)],
                                    bridge: bridge)
        runtime.launchActivity(className: DemoDex.mainActivityClass, intent: nil)
        let root = try XCTUnwrap(bridge.rootView)
        let counter = try XCTUnwrap(findAll(root, kind: "Button").first { $0.id == 1 })

        runtime.dispatchClick(view: counter)
        XCTAssertNotNil(findText(bridge.rootView, containing: "Toques: 1"))
        runtime.dispatchClick(view: counter)
        XCTAssertNotNil(findText(bridge.rootView, containing: "Toques: 2"))
    }

    func testDemoCamaraYMicrofonoDelHost() throws {
        let bridge = NullBridge()
        let runtime = KitKatRuntime(dexFiles: [try DexFile(data: DemoDex.data)],
                                    bridge: bridge)
        runtime.launchActivity(className: DemoDex.mainActivityClass, intent: nil)
        let root = try XCTUnwrap(bridge.rootView)
        let buttons = findAll(root, kind: "Button")

        let camera = try XCTUnwrap(buttons.first { $0.id == 2 })
        runtime.dispatchClick(view: camera)
        XCTAssertTrue(bridge.cameraStarted)
        XCTAssertNotNil(findText(bridge.rootView, containing: "Cámara del host activa"))

        let mic = try XCTUnwrap(buttons.first { $0.id == 3 })
        runtime.dispatchClick(view: mic)
        XCTAssertTrue(bridge.micStarted)
        XCTAssertNotNil(findText(bridge.rootView, containing: "Grabando"))
        runtime.dispatchClick(view: mic)
        XCTAssertFalse(bridge.micStarted, "logs: \(bridge.logs.joined(separator: " | "))")
        XCTAssertNotNil(findText(bridge.rootView, containing: "Grabación detenida"))
    }

    func testDexBasuraNoCrashea() {
        XCTAssertThrowsError(try DexFile(data: Data([0x00, 0x01, 0x02])))
        XCTAssertThrowsError(try ApkLoader.load(data: Data("no es un apk".utf8)))
    }
}
