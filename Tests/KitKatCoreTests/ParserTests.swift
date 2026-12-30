import XCTest
import KitKatCore

// Fixtures generados con python3 (zlib/zipfile y un generador AXML propio)
// y embebidos en base64; ver el historial del proyecto para regenerarlos.

final class ParserTests: XCTestCase {

    /// DEFLATE crudo (zlib wbits=-15) de un texto español repetido 40 veces.
    func testInflate() throws {
        let comprimido = try XCTUnwrap(Data(base64Encoded: "7cy7EUBAFAXQVm4FChAaCRsIaGDxguezzHrMKEkdGrNdSG52PzPHqTlvODSgrrocskCDvU/co5ig9MulM8aUovi1uNMmkwynefSpDFu6JECbNoOjRYsWLVq0aNGiRYvWr9YH"))
        let esperado = String(
            repeating: "KitKat sin JIT: el intérprete Dalvik de DreamByte ejecuta bytecode en iOS. ",
            count: 40)
        let resultado = try XCTUnwrap(Inflate.inflate(comprimido))
        XCTAssertEqual(resultado, Data(esperado.utf8))
        XCTAssertEqual(String(decoding: resultado, as: UTF8.self), esperado)
    }

    /// ZIP con una entrada almacenada, una deflate y un directorio (se salta).
    func testZipStoredAndDeflated() throws {
        let zip = try XCTUnwrap(Data(base64Encoded: "UEsDBBQAAAAAAAAAnV2x8whjHAAAABwAAAAIAAAAaG9sYS50eHRIb2xhIGRlc2RlIERyZWFtQnl0ZSBLaXRLYXQKUEsDBBQAAAAIAAAAnV0yCp72HwAAABoEAAAMAAAAcmVwZXRpZG8udHh0c8xLKcrPTFEw0QNCBe/MEu/EEgXHUcFRwVHBkS0IAFBLAwQUAAAAAAAAAJ1dAAAAAAAAAAAAAAAACAAAAGNhcnBldGEvUEsBAhQDFAAAAAAAAACdXbHzCGMcAAAAHAAAAAgAAAAAAAAAAAAAAIABAAAAAGhvbGEudHh0UEsBAhQDFAAAAAgAAACdXTIKnvYfAAAAGgQAAAwAAAAAAAAAAAAAAIABQgAAAHJlcGV0aWRvLnR4dFBLAQIUAxQAAAAAAAAAnV0AAAAAAAAAAAAAAAAIAAAAAAAAAAAAAACAAYsAAABjYXJwZXRhL1BLBQYAAAAAAwADAKYAAACxAAAAAAA="))
        let entradas = try ZipReader.read(zip)
        XCTAssertEqual(entradas.count, 2)
        let porNombre = Dictionary(uniqueKeysWithValues: entradas.map { ($0.name, $0.data) })
        XCTAssertEqual(porNombre["hola.txt"], Data("Hola desde DreamByte KitKat\n".utf8))
        XCTAssertEqual(porNombre["repetido.txt"],
                       Data(String(repeating: "Android 4.4.4 KitKat ", count: 50).utf8))
    }

    /// AXML sintético con pool UTF-16: paquete, versiones, SDK, permisos
    /// y dos actividades, solo la primera con MAIN + LAUNCHER.
    func testAxml() throws {
        let axml = try XCTUnwrap(Data(base64Encoded: "AwAIAOwGAAABABwAgAMAABgAAAAAAAAAAAAAAHwAAAAAAAAAAAAAABIAAABqAAAAfgAAAJAAAAC4AAAA0gAAANwAAAD2AAAACgEAACgBAABMAQAAbgEAAHoBAAC0AQAA6gEAAAQCAAAYAgAANgIAAFQCAABkAgAAnAIAALACAAD0AgAABwBhAG4AZAByAG8AaQBkAAAAKgBoAHQAdABwADoALwAvAHMAYwBoAGUAbQBhAHMALgBhAG4AZAByAG8AaQBkAC4AYwBvAG0ALwBhAHAAawAvAHIAZQBzAC8AYQBuAGQAcgBvAGkAZAAAAAgAbQBhAG4AaQBmAGUAcwB0AAAABwBwAGEAYwBrAGEAZwBlAAAAEgBjAG8AbQAuAGUAagBlAG0AcABsAG8ALgBrAGkAdABrAGEAdAAAAAsAdgBlAHIAcwBpAG8AbgBOAGEAbQBlAAAAAwAxAC4AMgAAAAsAdgBlAHIAcwBpAG8AbgBDAG8AZABlAAAACAB1AHMAZQBzAC0AcwBkAGsAAAANAG0AaQBuAFMAZABrAFYAZQByAHMAaQBvAG4AAAAQAHQAYQByAGcAZQB0AFMAZABrAFYAZQByAHMAaQBvAG4AAAAPAHUAcwBlAHMALQBwAGUAcgBtAGkAcwBzAGkAbwBuAAAABABuAGEAbQBlAAAAGwBhAG4AZAByAG8AaQBkAC4AcABlAHIAbQBpAHMAcwBpAG8AbgAuAEkATgBUAEUAUgBOAEUAVAAAABkAYQBuAGQAcgBvAGkAZAAuAHAAZQByAG0AaQBzAHMAaQBvAG4ALgBDAEEATQBFAFIAQQAAAAsAYQBwAHAAbABpAGMAYQB0AGkAbwBuAAAACABhAGMAdABpAHYAaQB0AHkAAAANAC4ATQBhAGkAbgBBAGMAdABpAHYAaQB0AHkAAAANAGkAbgB0AGUAbgB0AC0AZgBpAGwAdABlAHIAAAAGAGEAYwB0AGkAbwBuAAAAGgBhAG4AZAByAG8AaQBkAC4AaQBuAHQAZQBuAHQALgBhAGMAdABpAG8AbgAuAE0AQQBJAE4AAAAIAGMAYQB0AGUAZwBvAHIAeQAAACAAYQBuAGQAcgBvAGkAZAAuAGkAbgB0AGUAbgB0AC4AYwBhAHQAZQBnAG8AcgB5AC4ATABBAFUATgBDAEgARQBSAAAABQAuAE8AdAByAGEAAAAAAAABEAAYAAAAAQAAAP////8AAAAAAQAAAAIBJABgAAAAAQAAAP////8BAAAAAgAAABQAFAADAAAAAAAAAAEAAAADAAAABAAAAAgAAAMEAAAAAQAAAAUAAAAGAAAACAAAAwYAAAABAAAABwAAAP////8IAAAQAwAAAAIBJABMAAAAAQAAAP////8BAAAACAAAABQAFAACAAAAAAAAAAEAAAAJAAAA/////wgAABAPAAAAAQAAAAoAAAD/////CAAAEBMAAAADARAAGAAAAAEAAAD/////AQAAAAgAAAACASQAOAAAAAEAAAD/////AQAAAAsAAAAUABQAAQAAAAAAAAABAAAADAAAAA0AAAAIAAADDQAAAAMBEAAYAAAAAQAAAP////8BAAAACwAAAAIBJAA4AAAAAQAAAP////8BAAAACwAAABQAFAABAAAAAAAAAAEAAAAMAAAADgAAAAgAAAMOAAAAAwEQABgAAAABAAAA/////wEAAAALAAAAAgEkACQAAAABAAAA/////wEAAAAPAAAAFAAUAAAAAAAAAAAAAgEkADgAAAABAAAA/////wEAAAAQAAAAFAAUAAEAAAAAAAAAAQAAAAwAAAARAAAACAAAAxEAAAACASQAJAAAAAEAAAD/////AQAAABIAAAAUABQAAAAAAAAAAAACASQAOAAAAAEAAAD/////AQAAABMAAAAUABQAAQAAAAAAAAABAAAADAAAABQAAAAIAAADFAAAAAMBEAAYAAAAAQAAAP////8BAAAAEwAAAAIBJAA4AAAAAQAAAP////8BAAAAFQAAABQAFAABAAAAAAAAAAEAAAAMAAAAFgAAAAgAAAMWAAAAAwEQABgAAAABAAAA/////wEAAAAVAAAAAwEQABgAAAABAAAA/////wEAAAASAAAAAwEQABgAAAABAAAA/////wEAAAAQAAAAAgEkADgAAAABAAAA/////wEAAAAQAAAAFAAUAAEAAAAAAAAAAQAAAAwAAAAXAAAACAAAAxcAAAADARAAGAAAAAEAAAD/////AQAAABAAAAADARAAGAAAAAEAAAD/////AQAAAA8AAAADARAAGAAAAAEAAAD/////AQAAAAIAAAABARAAGAAAAAEAAAD/////AAAAAAEAAAA="))
        let manifiesto = try AxmlParser.parse(axml)
        XCTAssertEqual(manifiesto.packageName, "com.ejemplo.kitkat")
        XCTAssertEqual(manifiesto.versionName, "1.2")
        XCTAssertEqual(manifiesto.versionCode, 3)
        XCTAssertEqual(manifiesto.minSdk, 15)
        XCTAssertEqual(manifiesto.targetSdk, 19)
        XCTAssertEqual(manifiesto.permissions,
                       ["android.permission.INTERNET", "android.permission.CAMERA"])
        XCTAssertEqual(manifiesto.activities.count, 2)
        XCTAssertEqual(manifiesto.activities.first?.name, ".MainActivity")
        XCTAssertEqual(manifiesto.activities.first?.isLauncher, true)
        XCTAssertEqual(manifiesto.activities.last?.name, ".Otra")
        XCTAssertEqual(manifiesto.activities.last?.isLauncher, false)
        XCTAssertEqual(manifiesto.launcherActivity, "com.ejemplo.kitkat.MainActivity")
    }

    func testDexRejectsGarbage() {
        XCTAssertThrowsError(try DexFile(data: Data([1, 2, 3])))
        XCTAssertThrowsError(try DexFile(data: Data()))
        XCTAssertThrowsError(try ApkLoader.load(data: Data([1, 2, 3, 4, 5])))
    }
}
