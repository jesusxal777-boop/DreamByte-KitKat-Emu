import Foundation

// Descompresión DEFLATE (RFC 1951) y lectura ZIP en Swift puro.
// Sin framework Compression: el intérprete debe funcionar igual en iOS y macOS.

// MARK: - Inflate

public enum Inflate {
    /// Descomprime un flujo DEFLATE crudo (sin cabecera zlib ni gzip).
    /// Devuelve nil si el flujo está corrupto o truncado; nunca crashea.
    public static func inflate(_ data: Data) -> Data? {
        var lector = LectorBits(bytes: [UInt8](data))
        var salida: [UInt8] = []
        // Límite de seguridad contra bombas de descompresión.
        let limiteSalida = 1 << 29

        while true {
            guard let esFinal = lector.leerBits(1),
                  let tipoBloque = lector.leerBits(2) else { return nil }

            switch tipoBloque {
            case 0:
                // Bloque almacenado: alinear a byte, LEN y su complemento NLEN.
                lector.alinearAByte()
                guard let lenBajo = lector.leerByteAlineado(),
                      let lenAlto = lector.leerByteAlineado(),
                      let nlenBajo = lector.leerByteAlineado(),
                      let nlenAlto = lector.leerByteAlineado() else { return nil }
                let longitud = Int(lenBajo) | (Int(lenAlto) << 8)
                let complemento = Int(nlenBajo) | (Int(nlenAlto) << 8)
                guard longitud == (complemento ^ 0xFFFF) else { return nil }
                guard salida.count + longitud <= limiteSalida,
                      lector.copiarBytesAlineados(longitud, a: &salida) else { return nil }
            case 1, 2:
                let literales: Huffman
                let distancias: Huffman
                if tipoBloque == 1 {
                    // Huffman fijo (RFC 1951, sección 3.2.6).
                    var longLit = [Int](repeating: 8, count: 288)
                    for i in 144...255 { longLit[i] = 9 }
                    for i in 256...279 { longLit[i] = 7 }
                    let longDist = [Int](repeating: 5, count: 32)
                    guard let hLit = Huffman(longitudes: longLit),
                          let hDist = Huffman(longitudes: longDist) else { return nil }
                    literales = hLit
                    distancias = hDist
                } else {
                    guard let par = leerHuffmanDinamico(&lector) else { return nil }
                    literales = par.0
                    distancias = par.1
                }
                guard descomprimirBloque(&lector, literales: literales,
                                         distancias: distancias,
                                         salida: &salida, limite: limiteSalida) else { return nil }
            default:
                return nil // Tipo de bloque reservado (3).
            }

            if esFinal == 1 { break }
        }
        return Data(salida)
    }

    private static func descomprimirBloque(_ lector: inout LectorBits,
                                           literales: Huffman,
                                           distancias: Huffman,
                                           salida: inout [UInt8],
                                           limite: Int) -> Bool {
        // Bases y bits extra de los códigos de longitud 257...285.
        let basesLongitud = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31,
                             35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
        let extrasLongitud = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2,
                              3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
        // Bases y bits extra de los códigos de distancia 0...29.
        let basesDistancia = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193,
                              257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145,
                              8193, 12289, 16385, 24577]
        let extrasDistancia = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6,
                               7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]

        while true {
            guard let simbolo = literales.decodificar(&lector) else { return false }
            if simbolo < 256 {
                guard salida.count < limite else { return false }
                salida.append(UInt8(simbolo))
            } else if simbolo == 256 {
                return true // Fin de bloque.
            } else {
                let indice = simbolo - 257
                guard indice >= 0 && indice < basesLongitud.count,
                      let extra = lector.leerBits(extrasLongitud[indice]) else { return false }
                let longitud = basesLongitud[indice] + extra
                guard let simboloDist = distancias.decodificar(&lector),
                      simboloDist < basesDistancia.count,
                      let extraDist = lector.leerBits(extrasDistancia[simboloDist]) else { return false }
                let distancia = basesDistancia[simboloDist] + extraDist
                guard distancia >= 1 && distancia <= salida.count,
                      salida.count + longitud <= limite else { return false }
                // Copia byte a byte: la referencia puede solaparse consigo misma.
                var origen = salida.count - distancia
                for _ in 0..<longitud {
                    salida.append(salida[origen])
                    origen += 1
                }
            }
        }
    }

    private static func leerHuffmanDinamico(_ lector: inout LectorBits) -> (Huffman, Huffman)? {
        guard let hlit = lector.leerBits(5),
              let hdist = lector.leerBits(5),
              let hclen = lector.leerBits(4) else { return nil }
        let totalLit = hlit + 257
        let totalDist = hdist + 1
        let totalCodigos = hclen + 4
        // Orden en que se transmiten las longitudes del código de longitudes.
        let orden = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]
        var longitudesCodigo = [Int](repeating: 0, count: 19)
        for i in 0..<totalCodigos {
            guard let valor = lector.leerBits(3) else { return nil }
            longitudesCodigo[orden[i]] = valor
        }
        guard let huffmanCodigo = Huffman(longitudes: longitudesCodigo),
              huffmanCodigo.totalSimbolos > 0 else { return nil }

        let total = totalLit + totalDist
        var longitudes: [Int] = []
        longitudes.reserveCapacity(total)
        while longitudes.count < total {
            guard let simbolo = huffmanCodigo.decodificar(&lector) else { return nil }
            switch simbolo {
            case 0...15:
                longitudes.append(simbolo)
            case 16:
                // Repetir la longitud anterior 3...6 veces.
                guard let anterior = longitudes.last,
                      let extra = lector.leerBits(2) else { return nil }
                let repeticiones = 3 + extra
                guard longitudes.count + repeticiones <= total else { return nil }
                for _ in 0..<repeticiones { longitudes.append(anterior) }
            case 17:
                // Repetir cero 3...10 veces.
                guard let extra = lector.leerBits(3) else { return nil }
                let repeticiones = 3 + extra
                guard longitudes.count + repeticiones <= total else { return nil }
                for _ in 0..<repeticiones { longitudes.append(0) }
            case 18:
                // Repetir cero 11...138 veces.
                guard let extra = lector.leerBits(7) else { return nil }
                let repeticiones = 11 + extra
                guard longitudes.count + repeticiones <= total else { return nil }
                for _ in 0..<repeticiones { longitudes.append(0) }
            default:
                return nil
            }
        }
        let longLit = Array(longitudes[0..<totalLit])
        let longDist = Array(longitudes[totalLit..<total])
        // El código de fin de bloque (256) debe existir.
        guard longLit.count > 256 && longLit[256] != 0,
              let hLit = Huffman(longitudes: longLit),
              let hDist = Huffman(longitudes: longDist) else { return nil }
        return (hLit, hDist)
    }
}

/// Lector de bits LSB primero, como exige DEFLATE.
private struct LectorBits {
    let bytes: [UInt8]
    private var posicion = 0        // Siguiente byte sin leer.
    private var acumulador: UInt32 = 0
    private var bitsEnAcumulador = 0

    init(bytes: [UInt8]) { self.bytes = bytes }

    mutating func leerBits(_ cantidad: Int) -> Int? {
        if cantidad == 0 { return 0 }
        while bitsEnAcumulador < cantidad {
            guard posicion < bytes.count else { return nil }
            acumulador |= UInt32(bytes[posicion]) << UInt32(bitsEnAcumulador)
            posicion += 1
            bitsEnAcumulador += 8
        }
        let mascara: UInt32 = (1 << UInt32(cantidad)) - 1
        let valor = Int(acumulador & mascara)
        acumulador >>= UInt32(cantidad)
        bitsEnAcumulador -= cantidad
        return valor
    }

    mutating func alinearAByte() {
        let sobrantes = bitsEnAcumulador % 8
        if sobrantes > 0 {
            acumulador >>= UInt32(sobrantes)
            bitsEnAcumulador -= sobrantes
        }
    }

    /// Lee un byte suponiendo que ya se alineó a frontera de byte.
    mutating func leerByteAlineado() -> UInt8? {
        if bitsEnAcumulador >= 8 {
            let valor = UInt8(acumulador & 0xFF)
            acumulador >>= 8
            bitsEnAcumulador -= 8
            return valor
        }
        guard posicion < bytes.count else { return nil }
        defer { posicion += 1 }
        return bytes[posicion]
    }

    mutating func copiarBytesAlineados(_ cantidad: Int, a salida: inout [UInt8]) -> Bool {
        var restantes = cantidad
        while restantes > 0 && bitsEnAcumulador >= 8 {
            guard let byte = leerByteAlineado() else { return false }
            salida.append(byte)
            restantes -= 1
        }
        guard restantes <= bytes.count - posicion else { return false }
        if restantes > 0 {
            salida.append(contentsOf: bytes[posicion..<(posicion + restantes)])
            posicion += restantes
        }
        return true
    }
}

/// Código Huffman canónico decodificado con el algoritmo de conteo (tipo puff).
private struct Huffman {
    private let conteos: [Int]     // Símbolos por longitud (índice 0 sin usar).
    private let simbolos: [Int]    // Símbolos ordenados por (longitud, símbolo).
    let totalSimbolos: Int

    init?(longitudes: [Int]) {
        var conteos = [Int](repeating: 0, count: 16)
        for longitud in longitudes {
            guard longitud >= 0 && longitud <= 15 else { return nil }
            conteos[longitud] += 1
        }
        // Detectar códigos sobresuscritos. Los incompletos se toleran
        // (p. ej. un único código de distancia) y fallan al decodificar
        // si se usa una ruta inexistente.
        var restantes = 1
        for longitud in 1...15 {
            restantes <<= 1
            restantes -= conteos[longitud]
            if restantes < 0 { return nil }
        }
        conteos[0] = 0
        var desplazamientos = [Int](repeating: 0, count: 16)
        for longitud in 1..<15 {
            desplazamientos[longitud + 1] = desplazamientos[longitud] + conteos[longitud]
        }
        var simbolos = [Int](repeating: 0, count: longitudes.filter { $0 != 0 }.count)
        for (simbolo, longitud) in longitudes.enumerated() where longitud != 0 {
            simbolos[desplazamientos[longitud]] = simbolo
            desplazamientos[longitud] += 1
        }
        self.conteos = conteos
        self.simbolos = simbolos
        self.totalSimbolos = simbolos.count
    }

    func decodificar(_ lector: inout LectorBits) -> Int? {
        var codigo = 0
        var primero = 0
        var indice = 0
        for longitud in 1...15 {
            guard let bit = lector.leerBits(1) else { return nil }
            codigo |= bit
            let conteo = conteos[longitud]
            if codigo >= primero && codigo - primero < conteo {
                return simbolos[indice + (codigo - primero)]
            }
            indice += conteo
            primero = (primero + conteo) << 1
            codigo <<= 1
        }
        return nil
    }
}

// MARK: - ZIP

public struct ZipEntry {
    public let name: String
    public let data: Data
    public init(name: String, data: Data) {
        self.name = name
        self.data = data
    }
}

public enum ZipReader {
    /// Lee un ZIP (y por tanto un APK): directorio central + cabeceras locales.
    /// Soporta método 0 (almacenado) y 8 (deflate). Salta directorios.
    public static func read(_ data: Data) throws -> [ZipEntry] {
        let bytes = [UInt8](data)
        guard bytes.count >= 22 else {
            throw KitKatError.mensaje("No es un archivo ZIP válido: es demasiado pequeño")
        }

        // Buscar el End Of Central Directory desde el final (con comentario).
        var posicionEOCD: Int? = nil
        let inicioBusqueda = max(0, bytes.count - 65557)
        var i = bytes.count - 22
        while i >= inicioBusqueda {
            if bytes[i] == 0x50 && bytes[i + 1] == 0x4B && bytes[i + 2] == 0x05 && bytes[i + 3] == 0x06 {
                let comentario = leerU16(bytes, i + 20)
                if i + 22 + comentario == bytes.count {
                    posicionEOCD = i
                    break
                }
            }
            i -= 1
        }
        guard let eocd = posicionEOCD else {
            throw KitKatError.mensaje("No es un archivo ZIP válido: no se encontró el directorio central")
        }

        let totalEntradas = leerU16(bytes, eocd + 10)
        let tamanoDirectorio = leerU32(bytes, eocd + 12)
        let desplazamientoDirectorio = leerU32(bytes, eocd + 16)
        if totalEntradas == 0xFFFF || tamanoDirectorio == 0xFFFF_FFFF || desplazamientoDirectorio == 0xFFFF_FFFF {
            throw KitKatError.mensaje("ZIP64 no está soportado todavía")
        }
        guard desplazamientoDirectorio <= bytes.count,
              tamanoDirectorio <= bytes.count - desplazamientoDirectorio else {
            throw KitKatError.mensaje("ZIP corrupto: el directorio central queda fuera del archivo")
        }
        let finDirectorio = desplazamientoDirectorio + tamanoDirectorio

        var entradas: [ZipEntry] = []
        var cursor = desplazamientoDirectorio
        for _ in 0..<totalEntradas {
            guard cursor + 46 <= finDirectorio else {
                throw KitKatError.mensaje("ZIP corrupto: entrada del directorio central truncada")
            }
            guard leerU32(bytes, cursor) == 0x0201_4B50 else {
                throw KitKatError.mensaje("ZIP corrupto: firma del directorio central no válida")
            }
            let banderas = leerU16(bytes, cursor + 8)
            let metodo = leerU16(bytes, cursor + 10)
            let crcEsperado = UInt32(leerU32(bytes, cursor + 16))
            let tamanoComprimido = leerU32(bytes, cursor + 20)
            let tamanoOriginal = leerU32(bytes, cursor + 24)
            let longitudNombre = leerU16(bytes, cursor + 28)
            let longitudExtra = leerU16(bytes, cursor + 30)
            let longitudComentario = leerU16(bytes, cursor + 32)
            let desplazamientoLocal = leerU32(bytes, cursor + 42)
            if tamanoComprimido == 0xFFFF_FFFF || tamanoOriginal == 0xFFFF_FFFF || desplazamientoLocal == 0xFFFF_FFFF {
                throw KitKatError.mensaje("ZIP64 no está soportado todavía")
            }
            let inicioNombre = cursor + 46
            let finEntrada = inicioNombre + longitudNombre + longitudExtra + longitudComentario
            guard finEntrada <= finDirectorio else {
                throw KitKatError.mensaje("ZIP corrupto: nombre de entrada truncado en el directorio central")
            }
            let nombre = String(decoding: bytes[inicioNombre..<(inicioNombre + longitudNombre)], as: UTF8.self)
            cursor = finEntrada

            if nombre.isEmpty || nombre.hasSuffix("/") { continue } // Directorio.
            if banderas & 0x0001 != 0 {
                throw KitKatError.mensaje("La entrada ZIP «\(nombre)» está cifrada y no se puede leer")
            }

            // Cabecera local: localizar dónde empiezan los datos.
            guard desplazamientoLocal + 30 <= bytes.count,
                  leerU32(bytes, desplazamientoLocal) == 0x0403_4B50 else {
                throw KitKatError.mensaje("ZIP corrupto: cabecera local no válida para «\(nombre)»")
            }
            let nombreLocal = leerU16(bytes, desplazamientoLocal + 26)
            let extraLocal = leerU16(bytes, desplazamientoLocal + 28)
            let inicioDatos = desplazamientoLocal + 30 + nombreLocal + extraLocal
            guard inicioDatos <= bytes.count,
                  tamanoComprimido <= bytes.count - inicioDatos else {
                throw KitKatError.mensaje("ZIP corrupto: datos truncados para «\(nombre)»")
            }
            let datosComprimidos = Data(bytes[inicioDatos..<(inicioDatos + tamanoComprimido)])

            let contenido: Data
            switch metodo {
            case 0:
                contenido = datosComprimidos
            case 8:
                guard let descomprimido = Inflate.inflate(datosComprimidos) else {
                    throw KitKatError.mensaje("No se pudo descomprimir «\(nombre)»: flujo DEFLATE corrupto")
                }
                contenido = descomprimido
            default:
                throw KitKatError.mensaje("Método de compresión ZIP \(metodo) no soportado en «\(nombre)» (solo almacenado y deflate)")
            }
            guard contenido.count == tamanoOriginal else {
                throw KitKatError.mensaje("ZIP corrupto: el tamaño descomprimido de «\(nombre)» no coincide")
            }
            guard crc32([UInt8](contenido)) == crcEsperado else {
                throw KitKatError.mensaje("ZIP corrupto: el CRC de «\(nombre)» no coincide")
            }
            entradas.append(ZipEntry(name: nombre, data: contenido))
        }
        return entradas
    }

    // Lecturas little-endian; el llamador ya comprobó los límites.
    private static func leerU16(_ bytes: [UInt8], _ offset: Int) -> Int {
        Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8)
    }
    private static func leerU32(_ bytes: [UInt8], _ offset: Int) -> Int {
        Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8)
            | (Int(bytes[offset + 2]) << 16) | (Int(bytes[offset + 3]) << 24)
    }

    private static let tablaCRC: [UInt32] = {
        (0..<256).map { valor in
            var crc = UInt32(valor)
            for _ in 0..<8 {
                crc = (crc & 1) != 0 ? (0xEDB8_8320 ^ (crc >> 1)) : (crc >> 1)
            }
            return crc
        }
    }()

    private static func crc32(_ bytes: [UInt8]) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in bytes {
            crc = tablaCRC[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
        }
        return crc ^ 0xFFFF_FFFF
    }
}
