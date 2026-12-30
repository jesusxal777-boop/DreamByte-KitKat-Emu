import Foundation

// Tipos centrales del runtime KitKat sin JIT.
// Los nombres de clase internos usan descriptores Dalvik: "Ljava/lang/String;"

public enum KitKatError: Error, LocalizedError {
    case mensaje(String)
    public var errorDescription: String? {
        switch self { case .mensaje(let m): return m }
    }
}

/// Valor de un registro Dalvik.
public enum Value {
    case null
    case int(Int32)
    case long(Int64)
    case float(Float)
    case double(Double)
    case object(GuestObject)

    public var isNull: Bool { if case .null = self { return true }; return false }
    public var asInt: Int32 {
        switch self {
        case .int(let v): return v
        case .long(let v): return Int32(truncatingIfNeeded: v)
        case .float(let v): return Int32(v)
        case .double(let v): return Int32(v)
        case .object(let o): return o.hostInt ?? 0
        case .null: return 0
        }
    }
    public var asLong: Int64 {
        switch self {
        case .long(let v): return v
        case .int(let v): return Int64(v)
        case .float(let v): return Int64(v)
        case .double(let v): return Int64(v)
        default: return 0
        }
    }
    public var asFloat: Float {
        switch self {
        case .float(let v): return v
        case .double(let v): return Float(v)
        case .int(let v): return Float(v)
        case .long(let v): return Float(v)
        default: return 0
        }
    }
    public var asDouble: Double {
        switch self {
        case .double(let v): return v
        case .float(let v): return Double(v)
        case .int(let v): return Double(v)
        case .long(let v): return Double(v)
        default: return 0
        }
    }
    public var asObject: GuestObject? {
        if case .object(let o) = self { return o }; return nil
    }
    public var truthy: Bool { asInt != 0 }
    /// Representación tipo Java toString() para valores simples.
    public var javaString: String {
        switch self {
        case .null: return "null"
        case .int(let v): return String(v)
        case .long(let v): return String(v)
        case .float(let v): return Value.formatJavaDouble(Double(v))
        case .double(let v): return Value.formatJavaDouble(v)
        case .object(let o): return o.javaString
        }
    }
    public static func formatJavaDouble(_ v: Double) -> String {
        if v.isNaN { return "NaN" }
        if v.isInfinite { return v > 0 ? "Infinity" : "-Infinity" }
        if v == v.rounded() && abs(v) < 1e16 { return String(format: "%.1f", v) }
        return String(v)
    }
    public static func bool(_ b: Bool) -> Value { .int(b ? 1 : 0) }
}

/// Caja mutable genérica para payloads host (listas, mapas, etc.).
public final class Box<T> {
    public var value: T
    public init(_ v: T) { value = v }
}

/// Objeto guest: instancia de una clase Dalvik o de una clase host simulada.
public final class GuestObject {
    public let className: String          // descriptor, p.ej. "Ljava/lang/String;"
    public var fields: [String: Value] = [:]   // clave "clase->nombre:tipo"
    public var host: AnyObject?           // payload host (Box, HostView, etc.)
    public var hostString: String?        // para String y similares
    public var hostInt: Int32?            // para Integer, etc.
    public var arrayElements: [Value]?    // si es un array Dalvik
    public var arrayComponent: String?    // descriptor del componente
    public var byteArray: [UInt8]?        // array de bytes optimizado

    public init(_ className: String) { self.className = className }

    public static func string(_ s: String) -> GuestObject {
        let o = GuestObject("Ljava/lang/String;"); o.hostString = s; return o
    }
    public static func stringValue(_ s: String) -> Value { .object(string(s)) }
    public static func array(component: String, elements: [Value]) -> GuestObject {
        let o = GuestObject("[" + component)
        o.arrayComponent = component; o.arrayElements = elements; return o
    }
    public static func byteArrayValue(_ bytes: [UInt8]) -> Value {
        let o = GuestObject("[B"); o.arrayComponent = "B"
        o.byteArray = bytes; o.arrayElements = bytes.map { .int(Int32(Int8(bitPattern: $0))) }
        return .object(o)
    }
    public var isArray: Bool { arrayElements != nil }
    public var javaString: String {
        if let s = hostString { return s }
        if className == "Ljava/lang/StringBuilder;" || className == "Ljava/lang/StringBuffer;" {
            if let b = host as? Box<String> { return b.value }
        }
        if let i = hostInt { return String(i) }
        if let els = arrayElements {
            return "[" + els.map { $0.javaString }.joined(separator: ", ") + "]"
        }
        // Nombre legible tipo com.ejemplo.Clase@1a2b
        var n = className
        if n.hasPrefix("L") && n.hasSuffix(";") { n = String(n.dropFirst().dropLast()) }
        n = n.replacingOccurrences(of: "/", with: ".")
        return "\(n)@\(String(UInt(bitPattern: ObjectIdentifier(self).hashValue) & 0xffff, radix: 16))"
    }
}

/// Árbol de vistas host que la app renderiza con SwiftUI.
public final class HostView {
    public var kind: String        // LinearLayout, TextView, Button, EditText, ...
    public var text: String = ""
    public var children: [HostView] = []
    public var orientation: Int32 = 0   // 0 horizontal, 1 vertical (LinearLayout)
    public var id: Int32 = -1
    public var visibility: Int32 = 0    // 0 VISIBLE, 4 INVISIBLE, 8 GONE
    public var textSize: Float = 14
    public var textColor: Int32? = nil
    public var bgColor: Int32? = nil
    public var checked: Bool = false
    public var progress: Int32 = 0
    public var maxProgress: Int32 = 100
    public var gravity: Int32 = 0
    public var padding: Int32 = 0
    public var hint: String = ""
    public var editValue: String = ""
    public var onClick: GuestObject? = nil       // listener guest (View.OnClickListener)
    public var guestObject: GuestObject? = nil   // el objeto View guest dueño
    public init(kind: String) { self.kind = kind }
}

/// Puente hacia el sistema host (iOS). Lo implementa la capa App.
public protocol HostBridge: AnyObject {
    func log(level: String, tag: String, message: String)
    func toast(_ message: String, long: Bool)
    func setContentView(_ root: HostView?)
    func presentAlert(title: String, message: String, positiveTitle: String?, onPositive: (() -> Void)?)
    func openURL(_ url: String)
    func isNetworkConnected() -> Bool
    /// Descarga síncrona usando la conexión real del host. Devuelve (código HTTP, datos).
    func fetchSync(url: String, method: String) -> (Int, Data)
    func cameraStartPreview()
    func cameraStopPreview()
    func cameraTakePicture(completion: @escaping (Data?) -> Void)
    @discardableResult func micStart(fileName: String) -> Bool
    func micStop()
    func micAmplitude() -> Int32
    func requestRender()
}

/// Puente nulo para tests y usos sin UI.
public final class NullBridge: HostBridge {
    public var logs: [String] = []
    public var toasts: [String] = []
    public var rootView: HostView? = nil
    public var networkConnected = true
    public var fetchResult: (Int, Data) = (200, Data())
    public var cameraStarted = false
    public var micStarted = false
    public init() {}
    public func log(level: String, tag: String, message: String) { logs.append("\(level)/\(tag): \(message)") }
    public func toast(_ message: String, long: Bool) { toasts.append(message) }
    public func setContentView(_ root: HostView?) { rootView = root }
    public func presentAlert(title: String, message: String, positiveTitle: String?, onPositive: (() -> Void)?) {
        logs.append("AlertDialog: \(title) - \(message)")
    }
    public func openURL(_ url: String) { logs.append("openURL: \(url)") }
    public func isNetworkConnected() -> Bool { networkConnected }
    public func fetchSync(url: String, method: String) -> (Int, Data) { fetchResult }
    public func cameraStartPreview() { cameraStarted = true }
    public func cameraStopPreview() { cameraStarted = false }
    public func cameraTakePicture(completion: @escaping (Data?) -> Void) { completion(Data([0xFF, 0xD8, 0xFF, 0xD9])) }
    @discardableResult public func micStart(fileName: String) -> Bool { micStarted = true; return true }
    public func micStop() { micStarted = false }
    public func micAmplitude() -> Int32 { micStarted ? 12000 : 0 }
    public func requestRender() {}
}

/// Utilidades de descriptores.
public enum Descriptor {
    public static func dotted(_ desc: String) -> String {
        var n = desc
        if n.hasPrefix("L") && n.hasSuffix(";") { n = String(n.dropFirst().dropLast()) }
        return n.replacingOccurrences(of: "/", with: ".")
    }
    public static func ofDotted(_ dotted: String) -> String {
        if dotted.hasPrefix("L") && dotted.hasSuffix(";") { return dotted }
        return "L" + dotted.replacingOccurrences(of: ".", with: "/") + ";"
    }
    /// Divide un proto "(IILjava/lang/String;)V" en (parámetros, retorno).
    public static func parseProto(_ proto: String) -> ([String], String) {
        var params: [String] = []
        var i = proto.startIndex
        guard i < proto.endIndex, proto[i] == "(" else { return ([], "V") }
        i = proto.index(after: i)
        while i < proto.endIndex, proto[i] != ")" {
            let (t, next) = parseType(proto, i); params.append(t); i = next
        }
        if i < proto.endIndex { i = proto.index(after: i) }
        let ret = i < proto.endIndex ? String(proto[i...]) : "V"
        return (params, ret)
    }
    static func parseType(_ s: String, _ start: String.Index) -> (String, String.Index) {
        var i = start
        while i < s.endIndex, s[i] == "[" { i = s.index(after: i) }
        if i < s.endIndex, s[i] == "L" {
            while i < s.endIndex, s[i] != ";" { i = s.index(after: i) }
            if i < s.endIndex { i = s.index(after: i) }
        } else if i < s.endIndex {
            i = s.index(after: i)
        }
        return (String(s[start..<i]), i)
    }
    public static func isWide(_ type: String) -> Bool { type == "J" || type == "D" }
}
