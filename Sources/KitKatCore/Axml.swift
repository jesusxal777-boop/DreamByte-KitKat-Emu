import Foundation

// Parser de AndroidManifest.xml binario (AXML): pool de cadenas UTF-8/UTF-16,
// elementos de inicio/fin y valores tipados. Solo se extrae lo que el
// lanzador necesita; el namespace se ignora.

public struct ActivityInfo {
    public var name: String
    public var isLauncher: Bool
    public init(name: String, isLauncher: Bool = false) {
        self.name = name
        self.isLauncher = isLauncher
    }
}

public struct ManifestInfo {
    public var packageName: String
    public var versionName: String
    public var versionCode: Int
    public var minSdk: Int
    public var targetSdk: Int
    public var permissions: [String]
    public var activities: [ActivityInfo]

    public init(packageName: String = "",
                versionName: String = "",
                versionCode: Int = 0,
                minSdk: Int = 0,
                targetSdk: Int = 0,
                permissions: [String] = [],
                activities: [ActivityInfo] = []) {
        self.packageName = packageName
        self.versionName = versionName
        self.versionCode = versionCode
        self.minSdk = minSdk
        self.targetSdk = targetSdk
        self.permissions = permissions
        self.activities = activities
    }

    /// Nombre completo con puntos de la primera actividad lanzadora,
    /// resolviendo nombres relativos (".MainActivity") contra el paquete.
    public var launcherActivity: String? {
        guard let actividad = activities.first(where: { $0.isLauncher }) else { return nil }
        let nombre = actividad.name
        if nombre.hasPrefix(".") {
            return packageName.isEmpty ? String(nombre.dropFirst()) : packageName + nombre
        }
        if nombre.contains(".") { return nombre }
        return packageName.isEmpty ? nombre : packageName + "." + nombre
    }
}

public enum AxmlParser {
    public static func parse(_ data: Data) throws -> ManifestInfo {
        let bytes = [UInt8](data)
        guard bytes.count >= 8 else {
            throw KitKatError.mensaje("AndroidManifest.xml binario demasiado pequeño")
        }
        // Cabecera de archivo: tipo 0x0003, headerSize 8 => 0x00080003.
        guard leerU32(bytes, 0) == 0x0008_0003 else {
            throw KitKatError.mensaje("No es un AndroidManifest.xml binario válido (cabecera AXML incorrecta)")
        }
        let tamanoArchivo = leerU32(bytes, 4)
        guard tamanoArchivo >= 8, tamanoArchivo <= bytes.count else {
            throw KitKatError.mensaje("AndroidManifest.xml binario truncado")
        }

        var manifiesto = ManifestInfo()
        var cadenas: [String]? = nil
        var vioManifest = false
        var pila: [MarcoElemento] = []

        var offset = 8
        while offset + 8 <= tamanoArchivo {
            let tipoChunk = leerU16(bytes, offset)
            let headerSize = leerU16(bytes, offset + 2)
            let tamanoChunk = leerU32(bytes, offset + 4)
            guard headerSize >= 8, tamanoChunk >= headerSize,
                  tamanoChunk <= tamanoArchivo - offset else {
                throw KitKatError.mensaje("AndroidManifest.xml binario corrupto: chunk fuera de límites")
            }
            let finChunk = offset + tamanoChunk

            switch tipoChunk {
            case 0x0001: // Pool de cadenas.
                if cadenas == nil {
                    cadenas = try leerPoolCadenas(bytes, inicio: offset, fin: finChunk, headerSize: headerSize)
                }
            case 0x0102: // Inicio de elemento.
                guard let pool = cadenas else {
                    throw KitKatError.mensaje("AndroidManifest.xml binario sin pool de cadenas")
                }
                let (nombre, atributos) = try leerInicioElemento(
                    bytes, inicio: offset, fin: finChunk, pool: pool)
                procesarInicio(nombre: nombre, atributos: atributos,
                               manifiesto: &manifiesto, pila: &pila, vioManifest: &vioManifest)
            case 0x0103: // Fin de elemento.
                guard let pool = cadenas else {
                    throw KitKatError.mensaje("AndroidManifest.xml binario sin pool de cadenas")
                }
                guard tamanoChunk >= 24 else {
                    throw KitKatError.mensaje("AndroidManifest.xml binario corrupto: fin de elemento truncado")
                }
                let nombre = try cadena(pool, indice: leerU32(bytes, offset + 20))
                try procesarFin(nombre: nombre, manifiesto: &manifiesto, pila: &pila)
            default:
                // Namespaces (0x0100/0x0101), mapa de recursos (0x0180),
                // CDATA (0x0104) y chunks desconocidos: se saltan.
                break
            }
            offset = finChunk
        }

        guard cadenas != nil else {
            throw KitKatError.mensaje("AndroidManifest.xml binario sin pool de cadenas")
        }
        guard vioManifest else {
            throw KitKatError.mensaje("AndroidManifest.xml binario sin elemento <manifest>")
        }
        return manifiesto
    }

    // MARK: - Elementos

    private struct MarcoElemento {
        var nombre: String
        var indiceActividad: Int? = nil     // Si este elemento es una activity.
        var esIntentFilter = false
        var actividadDelFiltro: Int? = nil  // Activity que contiene el filtro.
        var tieneMain = false
        var tieneLauncher = false
    }

    private enum ValorAtributo {
        case cadena(String)
        case entero(Int)
        case booleano(Bool)

        var comoCadena: String {
            switch self {
            case .cadena(let s): return s
            case .entero(let n): return String(n)
            case .booleano(let b): return b ? "true" : "false"
            }
        }
        var comoEntero: Int? {
            switch self {
            case .entero(let n): return n
            case .cadena(let s): return Int(s)
            case .booleano(let b): return b ? 1 : 0
            }
        }
    }

    private static func procesarInicio(nombre: String,
                                       atributos: [String: ValorAtributo],
                                       manifiesto: inout ManifestInfo,
                                       pila: inout [MarcoElemento],
                                       vioManifest: inout Bool) {
        var marco = MarcoElemento(nombre: nombre)
        switch nombre {
        case "manifest":
            vioManifest = true
            if let paquete = atributos["package"]?.comoCadena { manifiesto.packageName = paquete }
            if let version = atributos["versionName"]?.comoCadena { manifiesto.versionName = version }
            if let codigo = atributos["versionCode"]?.comoEntero { manifiesto.versionCode = codigo }
        case "uses-sdk":
            if let minimo = atributos["minSdkVersion"]?.comoEntero { manifiesto.minSdk = minimo }
            if let objetivo = atributos["targetSdkVersion"]?.comoEntero { manifiesto.targetSdk = objetivo }
        case "uses-permission", "uses-permission-sdk-23":
            if let permiso = atributos["name"]?.comoCadena, !permiso.isEmpty,
               !manifiesto.permissions.contains(permiso) {
                manifiesto.permissions.append(permiso)
            }
        case "activity", "activity-alias":
            // En un alias, la clase real está en targetActivity.
            let clase = atributos["targetActivity"]?.comoCadena ?? atributos["name"]?.comoCadena
            if let clase = clase, !clase.isEmpty {
                manifiesto.activities.append(ActivityInfo(name: clase, isLauncher: false))
                marco.indiceActividad = manifiesto.activities.count - 1
            }
        case "intent-filter":
            marco.esIntentFilter = true
            marco.actividadDelFiltro = pila.last(where: { $0.indiceActividad != nil })?.indiceActividad
        case "action":
            if atributos["name"]?.comoCadena == "android.intent.action.MAIN",
               let indice = pila.lastIndex(where: { $0.esIntentFilter }) {
                pila[indice].tieneMain = true
            }
        case "category":
            if atributos["name"]?.comoCadena == "android.intent.category.LAUNCHER",
               let indice = pila.lastIndex(where: { $0.esIntentFilter }) {
                pila[indice].tieneLauncher = true
            }
        default:
            break
        }
        pila.append(marco)
    }

    private static func procesarFin(nombre: String,
                                    manifiesto: inout ManifestInfo,
                                    pila: inout [MarcoElemento]) throws {
        guard let indice = pila.lastIndex(where: { $0.nombre == nombre }) else {
            throw KitKatError.mensaje("AndroidManifest.xml binario corrupto: cierre </\(nombre)> sin apertura")
        }
        // Desapilar hasta el elemento coincidente (tolerante con cierres omitidos).
        while pila.count > indice {
            let marco = pila.removeLast()
            if marco.esIntentFilter && marco.tieneMain && marco.tieneLauncher,
               let actividad = marco.actividadDelFiltro,
               actividad >= 0 && actividad < manifiesto.activities.count {
                manifiesto.activities[actividad].isLauncher = true
            }
        }
    }

    private static func leerInicioElemento(_ bytes: [UInt8], inicio: Int, fin: Int,
                                           pool: [String]) throws -> (String, [String: ValorAtributo]) {
        // ResXMLTree_node (16 bytes) + ResXMLTree_attrExt (20 bytes).
        guard fin - inicio >= 36 else {
            throw KitKatError.mensaje("AndroidManifest.xml binario corrupto: inicio de elemento truncado")
        }
        let nombre = try cadena(pool, indice: leerU32(bytes, inicio + 20))
        let inicioAtributos = leerU16(bytes, inicio + 24)
        let tamanoAtributo = leerU16(bytes, inicio + 26)
        let cantidadAtributos = leerU16(bytes, inicio + 28)
        // attributeStart es relativo al inicio de attrExt (inicio + 16).
        let baseAtributos = inicio + 16 + inicioAtributos
        guard tamanoAtributo >= 20, baseAtributos <= fin,
              cantidadAtributos <= (fin - baseAtributos) / tamanoAtributo else {
            throw KitKatError.mensaje("AndroidManifest.xml binario corrupto: atributos fuera de límites")
        }

        var atributos: [String: ValorAtributo] = [:]
        for i in 0..<cantidadAtributos {
            let base = baseAtributos + i * tamanoAtributo
            let nombreAtributo = try cadena(pool, indice: leerU32(bytes, base + 4))
            let valorCrudo = leerU32(bytes, base + 8)
            let tipoDato = bytes[base + 15]
            let dato = leerU32(bytes, base + 16)
            atributos[nombreAtributo] = try valor(valorCrudo: valorCrudo,
                                                  tipoDato: tipoDato, dato: dato, pool: pool)
        }
        return (nombre, atributos)
    }

    private static func valor(valorCrudo: Int, tipoDato: UInt8, dato: Int,
                              pool: [String]) throws -> ValorAtributo {
        if valorCrudo != 0xFFFF_FFFF {
            return .cadena(try cadena(pool, indice: valorCrudo))
        }
        switch tipoDato {
        case 0x03: // TYPE_STRING: dato es índice en el pool.
            return .cadena(try cadena(pool, indice: dato))
        case 0x10, 0x11: // TYPE_INT_DEC / TYPE_INT_HEX.
            return .entero(Int(Int32(bitPattern: UInt32(dato))))
        case 0x12: // TYPE_INT_BOOLEAN.
            return .booleano(dato != 0)
        case 0x01: // TYPE_REFERENCE.
            return .cadena(String(format: "@%08x", UInt32(dato)))
        case 0x02: // TYPE_ATTRIBUTE.
            return .cadena(String(format: "?%08x", UInt32(dato)))
        case 0x04: // TYPE_FLOAT.
            return .cadena(String(Float(bitPattern: UInt32(dato))))
        case 0x00: // TYPE_NULL.
            return .cadena("")
        default: // Dimensiones, fracciones, colores...: entero crudo.
            return .entero(Int(Int32(bitPattern: UInt32(dato))))
        }
    }

    private static func cadena(_ pool: [String], indice: Int) throws -> String {
        guard indice >= 0 && indice < pool.count else {
            throw KitKatError.mensaje("AndroidManifest.xml binario corrupto: índice de cadena fuera de rango")
        }
        return pool[indice]
    }

    // MARK: - Pool de cadenas

    private static func leerPoolCadenas(_ bytes: [UInt8], inicio: Int, fin: Int,
                                        headerSize: Int) throws -> [String] {
        // ResStringPool_header: 28 bytes.
        guard fin - inicio >= 28, headerSize >= 28 else {
            throw KitKatError.mensaje("AndroidManifest.xml binario corrupto: pool de cadenas truncado")
        }
        let cantidad = leerU32(bytes, inicio + 8)
        // styleCount en +12 se ignora; los estilos no hacen falta.
        let banderas = leerU32(bytes, inicio + 16)
        let inicioCadenas = leerU32(bytes, inicio + 20)
        let esUTF8 = (banderas & 0x100) != 0
        guard inicioCadenas <= fin - inicio,
              cantidad <= (fin - inicio - headerSize) / 4 else {
            throw KitKatError.mensaje("AndroidManifest.xml binario corrupto: pool de cadenas fuera de límites")
        }

        var cadenas: [String] = []
        cadenas.reserveCapacity(cantidad)
        for i in 0..<cantidad {
            let desplazamiento = leerU32(bytes, inicio + headerSize + i * 4)
            let posicion = inicio + inicioCadenas + desplazamiento
            guard posicion >= inicio && posicion < fin else {
                throw KitKatError.mensaje("AndroidManifest.xml binario corrupto: cadena fuera del pool")
            }
            if esUTF8 {
                cadenas.append(try leerCadenaUTF8(bytes, posicion: posicion, fin: fin))
            } else {
                cadenas.append(try leerCadenaUTF16(bytes, posicion: posicion, fin: fin))
            }
        }
        return cadenas
    }

    private static func leerCadenaUTF16(_ bytes: [UInt8], posicion: Int, fin: Int) throws -> String {
        guard posicion + 2 <= fin else {
            throw KitKatError.mensaje("AndroidManifest.xml binario corrupto: cadena UTF-16 truncada")
        }
        var cursor = posicion
        var longitud = leerU16(bytes, cursor)
        cursor += 2
        if longitud & 0x8000 != 0 {
            guard cursor + 2 <= fin else {
                throw KitKatError.mensaje("AndroidManifest.xml binario corrupto: cadena UTF-16 truncada")
            }
            longitud = ((longitud & 0x7FFF) << 16) | leerU16(bytes, cursor)
            cursor += 2
        }
        guard longitud <= (fin - cursor) / 2 else {
            throw KitKatError.mensaje("AndroidManifest.xml binario corrupto: cadena UTF-16 fuera del pool")
        }
        var unidades: [UInt16] = []
        unidades.reserveCapacity(longitud)
        for i in 0..<longitud {
            unidades.append(UInt16(leerU16(bytes, cursor + i * 2)))
        }
        return String(decoding: unidades, as: UTF16.self)
    }

    private static func leerCadenaUTF8(_ bytes: [UInt8], posicion: Int, fin: Int) throws -> String {
        // Primero la longitud en caracteres y luego en bytes (ambas con
        // codificación de 1 o 2 bytes); solo necesitamos la de bytes.
        var cursor = posicion
        _ = try leerLongitudUTF8(bytes, cursor: &cursor, fin: fin)
        let longitudBytes = try leerLongitudUTF8(bytes, cursor: &cursor, fin: fin)
        guard longitudBytes <= fin - cursor else {
            throw KitKatError.mensaje("AndroidManifest.xml binario corrupto: cadena UTF-8 fuera del pool")
        }
        return String(decoding: bytes[cursor..<(cursor + longitudBytes)], as: UTF8.self)
    }

    private static func leerLongitudUTF8(_ bytes: [UInt8], cursor: inout Int, fin: Int) throws -> Int {
        guard cursor < fin else {
            throw KitKatError.mensaje("AndroidManifest.xml binario corrupto: cadena UTF-8 truncada")
        }
        let primero = Int(bytes[cursor])
        cursor += 1
        if primero & 0x80 == 0 { return primero }
        guard cursor < fin else {
            throw KitKatError.mensaje("AndroidManifest.xml binario corrupto: cadena UTF-8 truncada")
        }
        let segundo = Int(bytes[cursor])
        cursor += 1
        return ((primero & 0x7F) << 8) | segundo
    }

    // Lecturas little-endian; el llamador ya comprobó los límites.
    private static func leerU16(_ bytes: [UInt8], _ offset: Int) -> Int {
        Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8)
    }
    private static func leerU32(_ bytes: [UInt8], _ offset: Int) -> Int {
        Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8)
            | (Int(bytes[offset + 2]) << 16) | (Int(bytes[offset + 3]) << 24)
    }
}
