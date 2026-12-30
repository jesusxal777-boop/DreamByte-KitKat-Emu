import Foundation

// Parser de archivos DEX (Dalvik Executable), versiones 035 a 039.
// Todo desplazamiento se comprueba contra el tamaño real: un DEX corrupto
// lanza KitKatError en español, nunca crashea.

public struct DexFieldRef {
    public var className: String   // Descriptor, p. ej. "Lcom/ejemplo/Foo;"
    public var name: String
    public var type: String        // Descriptor del tipo del campo.
    public init(className: String, name: String, type: String) {
        self.className = className
        self.name = name
        self.type = type
    }
}

public struct DexMethodRef {
    public var className: String   // Descriptor de la clase dueña.
    public var name: String
    public var proto: String       // P. ej. "(ILjava/lang/String;)V"
    public var returnType: String
    public var paramTypes: [String]
    public init(className: String, name: String, proto: String,
                returnType: String, paramTypes: [String]) {
        self.className = className
        self.name = name
        self.proto = proto
        self.returnType = returnType
        self.paramTypes = paramTypes
    }
    /// Clave de búsqueda nombre+proto, como se usa en DexClass.methods.
    public var signature: String { name + proto }
}

public struct DexCode {
    public var registers: Int
    public var ins: Int            // Registros de entrada (parámetros + this).
    public var outs: Int           // Registros de salida para invocaciones.
    public var insns: [UInt16]     // Unidades de código de 16 bits.
    public init(registers: Int, ins: Int, outs: Int, insns: [UInt16]) {
        self.registers = registers
        self.ins = ins
        self.outs = outs
        self.insns = insns
    }
}

public struct DexMethod {
    public var ref: DexMethodRef
    public var accessFlags: UInt32
    public var code: DexCode?      // nil en métodos abstractos o nativos.
    public init(ref: DexMethodRef, accessFlags: UInt32, code: DexCode?) {
        self.ref = ref
        self.accessFlags = accessFlags
        self.code = code
    }
}

public struct DexField {
    public var ref: DexFieldRef
    public var accessFlags: UInt32
    public init(ref: DexFieldRef, accessFlags: UInt32) {
        self.ref = ref
        self.accessFlags = accessFlags
    }
}

public final class DexClass {
    public let name: String            // Descriptor.
    public let superclass: String?     // Descriptor; nil solo en java.lang.Object.
    public let interfaces: [String]    // Descriptores.
    public var fields: [DexField] = []
    public var methods: [String: DexMethod] = [:]  // Clave: nombre+proto.

    public init(name: String, superclass: String?, interfaces: [String]) {
        self.name = name
        self.superclass = superclass
        self.interfaces = interfaces
    }
}

public final class DexFile {
    public let strings: [String]
    public let types: [String]         // Descriptores.
    public let fields: [DexFieldRef]
    public let methods: [DexMethodRef]
    public let classes: [String: DexClass]  // Clave: descriptor de la clase.

    public init(data: Data) throws {
        let lector = LectorDex(bytes: [UInt8](data))
        let total = lector.bytes.count
        guard total >= 0x70 else {
            throw KitKatError.mensaje("Archivo DEX demasiado pequeño o truncado")
        }
        // Magia: "dex\n" + versión de 3 dígitos + '\0' (035 a 039).
        let magia = lector.bytes[0..<8]
        let versionValida: Bool = {
            guard magia[0] == 0x64, magia[1] == 0x65, magia[2] == 0x78, magia[3] == 0x0A,
                  magia[7] == 0 else { return false }
            let digitos = [magia[4], magia[5], magia[6]]
            guard digitos.allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }) else { return false }
            let version = Int(digitos[0] - 0x30) * 100 + Int(digitos[1] - 0x30) * 10 + Int(digitos[2] - 0x30)
            return version >= 35 && version <= 39
        }()
        guard versionValida else {
            throw KitKatError.mensaje("No es un archivo DEX válido (magia o versión no soportada, se espera 035-039)")
        }
        let tamanoArchivo = try lector.u32(32)
        let tamanoCabecera = try lector.u32(36)
        let etiquetaEndian = try lector.u32(40)
        guard tamanoArchivo >= 0x70, tamanoArchivo <= total, tamanoCabecera >= 0x70 else {
            throw KitKatError.mensaje("Archivo DEX truncado: la cabecera declara más datos de los que hay")
        }
        guard etiquetaEndian == 0x1234_5678 else {
            throw KitKatError.mensaje("DEX con orden de bytes inverso no soportado")
        }

        // Secciones de la cabecera: (tamaño, desplazamiento) por identificador.
        func seccion(_ offsetTamano: Int, _ tamanoEntrada: Int, _ nombre: String) throws -> (Int, Int) {
            let cantidad = try lector.u32(offsetTamano)
            let desplazamiento = try lector.u32(offsetTamano + 4)
            if cantidad > 0 {
                guard desplazamiento <= total,
                      cantidad <= (total - desplazamiento) / tamanoEntrada else {
                    throw KitKatError.mensaje("DEX corrupto: la sección \(nombre) queda fuera del archivo")
                }
            }
            return (cantidad, desplazamiento)
        }
        let (cantidadCadenas, desplazamientoCadenas) = try seccion(56, 4, "string_ids")
        let (cantidadTipos, desplazamientoTipos) = try seccion(64, 4, "type_ids")
        let (cantidadProtos, desplazamientoProtos) = try seccion(72, 12, "proto_ids")
        let (cantidadCampos, desplazamientoCampos) = try seccion(80, 8, "field_ids")
        let (cantidadMetodos, desplazamientoMetodos) = try seccion(88, 8, "method_ids")
        let (cantidadClases, desplazamientoClases) = try seccion(96, 32, "class_defs")

        // Cadenas: cada id apunta a string_data (ULEB128 + MUTF-8 + '\0').
        var cadenas: [String] = []
        cadenas.reserveCapacity(cantidadCadenas)
        for i in 0..<cantidadCadenas {
            let desplazamiento = try lector.u32(desplazamientoCadenas + i * 4)
            cadenas.append(try lector.cadenaMUTF8(en: desplazamiento))
        }
        func cadena(_ indice: Int) throws -> String {
            guard indice >= 0 && indice < cadenas.count else {
                throw KitKatError.mensaje("DEX corrupto: índice de cadena fuera de rango")
            }
            return cadenas[indice]
        }

        // Tipos: descriptor_idx hacia las cadenas.
        var tipos: [String] = []
        tipos.reserveCapacity(cantidadTipos)
        for i in 0..<cantidadTipos {
            tipos.append(try cadena(try lector.u32(desplazamientoTipos + i * 4)))
        }
        func tipo(_ indice: Int) throws -> String {
            guard indice >= 0 && indice < tipos.count else {
                throw KitKatError.mensaje("DEX corrupto: índice de tipo fuera de rango")
            }
            return tipos[indice]
        }
        func listaTipos(en desplazamiento: Int) throws -> [String] {
            if desplazamiento == 0 { return [] }
            let cantidad = try lector.u32(desplazamiento)
            guard desplazamiento + 4 <= total,
                  cantidad <= (total - desplazamiento - 4) / 2 else {
                throw KitKatError.mensaje("DEX corrupto: lista de tipos fuera del archivo")
            }
            var resultado: [String] = []
            resultado.reserveCapacity(cantidad)
            for i in 0..<cantidad {
                resultado.append(try tipo(try lector.u16(desplazamiento + 4 + i * 2)))
            }
            return resultado
        }

        // Protos: shorty_idx, return_type_idx, parameters_off.
        struct Proto { var texto: String; var retorno: String; var parametros: [String] }
        var protos: [Proto] = []
        protos.reserveCapacity(cantidadProtos)
        for i in 0..<cantidadProtos {
            let base = desplazamientoProtos + i * 12
            _ = try cadena(try lector.u32(base)) // shorty: se valida, no se guarda.
            let retorno = try tipo(try lector.u32(base + 4))
            let parametros = try listaTipos(en: try lector.u32(base + 8))
            protos.append(Proto(texto: "(" + parametros.joined() + ")" + retorno,
                                retorno: retorno, parametros: parametros))
        }

        // Campos: class_idx (u16), type_idx (u16), name_idx (u32).
        var campos: [DexFieldRef] = []
        campos.reserveCapacity(cantidadCampos)
        for i in 0..<cantidadCampos {
            let base = desplazamientoCampos + i * 8
            campos.append(DexFieldRef(className: try tipo(try lector.u16(base)),
                                      name: try cadena(try lector.u32(base + 4)),
                                      type: try tipo(try lector.u16(base + 2))))
        }

        // Métodos: class_idx (u16), proto_idx (u16), name_idx (u32).
        var metodos: [DexMethodRef] = []
        metodos.reserveCapacity(cantidadMetodos)
        for i in 0..<cantidadMetodos {
            let base = desplazamientoMetodos + i * 8
            let indiceProto = try lector.u16(base + 2)
            guard indiceProto < protos.count else {
                throw KitKatError.mensaje("DEX corrupto: índice de proto fuera de rango")
            }
            let proto = protos[indiceProto]
            metodos.append(DexMethodRef(className: try tipo(try lector.u16(base)),
                                        name: try cadena(try lector.u32(base + 4)),
                                        proto: proto.texto,
                                        returnType: proto.retorno,
                                        paramTypes: proto.parametros))
        }

        // Definiciones de clase (32 bytes cada una).
        var clases: [String: DexClass] = [:]
        for i in 0..<cantidadClases {
            let base = desplazamientoClases + i * 32
            let nombre = try tipo(try lector.u32(base))
            // access_flags en +4 y source_file_idx en +16 no se necesitan.
            let indiceSuperclase = try lector.u32(base + 8)
            let superclase: String? = indiceSuperclase == 0xFFFF_FFFF
                ? nil : try tipo(indiceSuperclase)
            let interfaces = try listaTipos(en: try lector.u32(base + 12))
            let desplazamientoDatos = try lector.u32(base + 24)
            if clases[nombre] != nil { continue } // Duplicada: gana la primera.
            let clase = DexClass(name: nombre, superclass: superclase, interfaces: interfaces)
            if desplazamientoDatos != 0 {
                try lector.leerDatosClase(en: desplazamientoDatos, clase: clase,
                                          campos: campos, metodos: metodos)
            }
            clases[nombre] = clase
        }

        self.strings = cadenas
        self.types = tipos
        self.fields = campos
        self.methods = metodos
        self.classes = clases
    }
}

/// Lector con límites comprobados para el formato DEX.
private struct LectorDex {
    let bytes: [UInt8]

    func u16(_ offset: Int) throws -> Int {
        guard offset >= 0, offset + 2 <= bytes.count else {
            throw KitKatError.mensaje("DEX corrupto: lectura fuera del archivo")
        }
        return Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8)
    }

    func u32(_ offset: Int) throws -> Int {
        guard offset >= 0, offset + 4 <= bytes.count else {
            throw KitKatError.mensaje("DEX corrupto: lectura fuera del archivo")
        }
        return Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8)
            | (Int(bytes[offset + 2]) << 16) | (Int(bytes[offset + 3]) << 24)
    }

    func uleb128(en cursor: inout Int) throws -> Int {
        var resultado = 0
        var desplazamiento = 0
        for _ in 0..<5 {
            guard cursor >= 0, cursor < bytes.count else {
                throw KitKatError.mensaje("DEX corrupto: ULEB128 truncado")
            }
            let byte = bytes[cursor]
            cursor += 1
            resultado |= Int(byte & 0x7F) << desplazamiento
            if byte & 0x80 == 0 { return resultado }
            desplazamiento += 7
        }
        throw KitKatError.mensaje("DEX corrupto: ULEB128 demasiado largo")
    }

    /// string_data_item: longitud UTF-16 en ULEB128, bytes MUTF-8 y '\0'.
    func cadenaMUTF8(en offset: Int) throws -> String {
        var cursor = offset
        _ = try uleb128(en: &cursor) // Longitud en unidades UTF-16.
        let inicio = cursor
        while cursor < bytes.count && bytes[cursor] != 0 { cursor += 1 }
        guard cursor < bytes.count else {
            throw KitKatError.mensaje("DEX corrupto: cadena sin terminador nulo")
        }
        return LectorDex.decodificarMUTF8(Array(bytes[inicio..<cursor]))
    }

    /// MUTF-8 a String: 0xC0 0x80 es el nulo y los pares sustitutos vienen
    /// codificados como dos secuencias de 3 bytes; se decodifica a unidades
    /// UTF-16 y se deja que Foundation resuelva los pares. Lo inválido se
    /// sustituye por U+FFFD en vez de fallar.
    static func decodificarMUTF8(_ bytes: [UInt8]) -> String {
        var unidades: [UInt16] = []
        unidades.reserveCapacity(bytes.count)
        var i = 0
        func esContinuacion(_ indice: Int) -> Bool {
            indice < bytes.count && (bytes[indice] & 0xC0) == 0x80
        }
        while i < bytes.count {
            let b = bytes[i]
            if b < 0x80 {
                unidades.append(UInt16(b))
                i += 1
            } else if (b & 0xE0) == 0xC0, esContinuacion(i + 1) {
                unidades.append(UInt16(b & 0x1F) << 6 | UInt16(bytes[i + 1] & 0x3F))
                i += 2
            } else if (b & 0xF0) == 0xE0, esContinuacion(i + 1), esContinuacion(i + 2) {
                unidades.append(UInt16(b & 0x0F) << 12
                                | UInt16(bytes[i + 1] & 0x3F) << 6
                                | UInt16(bytes[i + 2] & 0x3F))
                i += 3
            } else if (b & 0xF8) == 0xF0, esContinuacion(i + 1),
                      esContinuacion(i + 2), esContinuacion(i + 3) {
                // UTF-8 estándar de 4 bytes (no debería aparecer en MUTF-8).
                let escalar = Int(b & 0x07) << 18
                    | Int(bytes[i + 1] & 0x3F) << 12
                    | Int(bytes[i + 2] & 0x3F) << 6
                    | Int(bytes[i + 3] & 0x3F)
                if escalar >= 0x10000 && escalar <= 0x10FFFF {
                    let ajustado = escalar - 0x10000
                    unidades.append(UInt16(0xD800 + (ajustado >> 10)))
                    unidades.append(UInt16(0xDC00 + (ajustado & 0x3FF)))
                } else {
                    unidades.append(0xFFFD)
                }
                i += 4
            } else {
                unidades.append(0xFFFD)
                i += 1
            }
        }
        return String(decoding: unidades, as: UTF16.self)
    }

    /// class_data_item: conteos y listas con índices diferenciales.
    func leerDatosClase(en offset: Int, clase: DexClass,
                                 campos: [DexFieldRef], metodos: [DexMethodRef]) throws {
        var cursor = offset
        let camposEstaticos = try uleb128(en: &cursor)
        let camposInstancia = try uleb128(en: &cursor)
        let metodosDirectos = try uleb128(en: &cursor)
        let metodosVirtuales = try uleb128(en: &cursor)

        func leerCampos(_ cantidad: Int) throws {
            var indice = 0
            for _ in 0..<cantidad {
                let diferencia = try uleb128(en: &cursor)
                let banderas = try uleb128(en: &cursor)
                guard diferencia <= campos.count else {
                    throw KitKatError.mensaje("DEX corrupto: índice de campo fuera de rango")
                }
                indice += diferencia
                guard indice < campos.count else {
                    throw KitKatError.mensaje("DEX corrupto: índice de campo fuera de rango")
                }
                clase.fields.append(DexField(ref: campos[indice],
                                             accessFlags: UInt32(truncatingIfNeeded: banderas)))
            }
        }
        func leerMetodos(_ cantidad: Int) throws {
            var indice = 0
            for _ in 0..<cantidad {
                let diferencia = try uleb128(en: &cursor)
                let banderas = try uleb128(en: &cursor)
                let desplazamientoCodigo = try uleb128(en: &cursor)
                guard diferencia <= metodos.count else {
                    throw KitKatError.mensaje("DEX corrupto: índice de método fuera de rango")
                }
                indice += diferencia
                guard indice < metodos.count else {
                    throw KitKatError.mensaje("DEX corrupto: índice de método fuera de rango")
                }
                let codigo = desplazamientoCodigo == 0
                    ? nil : try leerCodigo(en: desplazamientoCodigo)
                let metodo = DexMethod(ref: metodos[indice],
                                       accessFlags: UInt32(truncatingIfNeeded: banderas),
                                       code: codigo)
                let clave = metodo.ref.signature
                // Si hay duplicado, conserva el que tenga código.
                if let existente = clase.methods[clave], existente.code != nil, codigo == nil {
                    continue
                }
                clase.methods[clave] = metodo
            }
        }
        try leerCampos(camposEstaticos)
        try leerCampos(camposInstancia)
        try leerMetodos(metodosDirectos)
        try leerMetodos(metodosVirtuales)
    }

    /// code_item: registers/ins/outs/tries (u16), debug_off, insns_size, insns.
    func leerCodigo(en offset: Int) throws -> DexCode {
        let registros = try u16(offset)
        let entradas = try u16(offset + 2)
        let salidas = try u16(offset + 4)
        // tries_size en +6 y debug_info_off en +8 se ignoran.
        let cantidadInsns = try u32(offset + 12)
        let inicioInsns = offset + 16
        guard inicioInsns <= bytes.count,
              cantidadInsns <= (bytes.count - inicioInsns) / 2 else {
            throw KitKatError.mensaje("DEX corrupto: instrucciones fuera del archivo")
        }
        var insns: [UInt16] = []
        insns.reserveCapacity(cantidadInsns)
        for i in 0..<cantidadInsns {
            insns.append(UInt16(try u16(inicioInsns + i * 2)))
        }
        return DexCode(registers: registros, ins: entradas, outs: salidas, insns: insns)
    }
}
