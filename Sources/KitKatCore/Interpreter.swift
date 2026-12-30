import Foundation

// Intérprete de bytecode Dalvik (sin JIT): máquina de registros que ejecuta
// instrucciones una a una, igual que el modo intérprete de ART. Por eso puede
// correr en iOS/iPadOS sin permisos especiales.

public final class KitKatRuntime {
    public let bridge: HostBridge
    public var packageName = "com.dreambyte.kitkat"
    public private(set) var currentActivity: GuestObject?
    var rootView: HostView?
    /// Clases del APK: descriptor -> (clase, dex dueño de sus tablas de ids).
    var classes: [String: (DexClass, DexFile)] = [:]
    var staticFields: [String: Value] = [:]
    var pendingException: GuestObject?
    private var depth = 0
    private var budget = 0
    private var aborted = false
    private var loggedUnknown: Set<String> = []

    public init(dexFiles: [DexFile], bridge: HostBridge) {
        self.bridge = bridge
        for dex in dexFiles {
            for (name, cls) in dex.classes where classes[name] == nil {
                classes[name] = (cls, dex)
            }
        }
    }

    public func log(_ level: String, _ tag: String, _ message: String) {
        bridge.log(level: level, tag: tag, message: message)
    }
    func logUnknown(_ what: String) {
        if loggedUnknown.insert(what).inserted {
            log("W", "KitKatEmu", "API no implementada (se devuelve valor por defecto): \(what)")
        }
    }

    // MARK: - Jerarquía de clases

    public func superclass(of className: String) -> String? {
        if let (cls, _) = classes[className] { return cls.superclass }
        return HostAPI.superclass(of: className)
    }
    public func isSubclass(_ a: String, of b: String) -> Bool {
        if a == b { return true }
        if b == "Ljava/lang/Object;" { return true }
        var cur: String? = a
        var seen = Set<String>()
        while let c = cur, !seen.contains(c) {
            seen.insert(c)
            if let (cls, _) = classes[c], cls.interfaces.contains(b) { return true }
            cur = superclass(of: c)
            if cur == b { return true }
        }
        return false
    }
    func findDexMethod(from start: String, name: String, proto: String)
        -> (DexClass, DexFile, DexMethod)? {
        var cur: String? = start
        var seen = Set<String>()
        while let c = cur, !seen.contains(c) {
            seen.insert(c)
            if let (cls, dex) = classes[c], let m = cls.methods[name + proto] {
                return (cls, dex, m)
            }
            cur = superclass(of: c)
        }
        return nil
    }
    public func hasMethod(className: String, name: String, proto: String) -> Bool {
        findDexMethod(from: className, name: name, proto: proto) != nil
    }

    // MARK: - Entradas públicas

    public func instantiate(_ className: String) -> GuestObject {
        let obj = GuestObject(className)
        HostAPI.prepare(obj, runtime: self)
        return obj
    }

    /// Llama un método guest (o host) sobre un objeto.
    @discardableResult
    public func callMethod(_ obj: GuestObject, _ name: String, _ proto: String,
                           _ args: [Value]) -> Value {
        if depth == 0 { budget = 40_000_000; aborted = false }
        return invoke(receiver: obj, refClass: obj.className, name: name,
                      proto: proto, args: args, kind: .virtual, definingClass: obj.className)
    }

    /// Instancia una Activity y llama onCreate/onStart/onResume si existen.
    public func launchActivity(className: String, intent: GuestObject?) {
        if depth == 0 { budget = 40_000_000; aborted = false }
        let activity = instantiate(className)
        activity.fields["__intent"] = intent.map { .object($0) } ?? .null
        currentActivity = activity
        rootView = nil
        bridge.setContentView(nil)
        if hasMethod(className: className, name: "<init>", proto: "()V") {
            _ = invoke(receiver: activity, refClass: className, name: "<init>",
                       proto: "()V", args: [], kind: .direct, definingClass: className)
        }
        _ = callMethod(activity, "onCreate", "(Landroid/os/Bundle;)V", [.null])
        if hasMethod(className: className, name: "onStart", proto: "()V") {
            _ = callMethod(activity, "onStart", "()V", [])
        }
        if hasMethod(className: className, name: "onResume", proto: "()V") {
            _ = callMethod(activity, "onResume", "()V", [])
        }
        bridge.requestRender()
    }

    /// Toque en una vista: invoca el OnClickListener guest si lo hay.
    public func dispatchClick(view: HostView) {
        if let listener = view.onClick, let guestView = view.guestObject {
            if depth == 0 { budget = 40_000_000; aborted = false }
            _ = invoke(receiver: listener, refClass: listener.className, name: "onClick",
                       proto: "(Landroid/view/View;)V", args: [.object(guestView)],
                       kind: .virtual, definingClass: listener.className)
        }
        if let guestView = view.guestObject,
           let checked = guestView.fields["__checkedListener"]?.asObject {
            _ = invoke(receiver: checked, refClass: checked.className, name: "onCheckedChanged",
                       proto: "(Landroid/widget/CompoundButton;Z)V",
                       args: [.object(guestView), .bool(view.checked)],
                       kind: .virtual, definingClass: checked.className)
        }
        bridge.requestRender()
    }

    enum InvokeKind { case virtual, `super`, direct, `static`, interface }

    @discardableResult
    func invoke(receiver: GuestObject?, refClass: String, name: String, proto: String,
                args: [Value], kind: InvokeKind, definingClass: String) -> Value {
        if aborted { return .null }
        let (_, ret) = Descriptor.parseProto(proto)
        // Resolución del método guest
        let searchStart: String?
        switch kind {
        case .virtual, .interface: searchStart = receiver?.className ?? refClass
        case .super: searchStart = superclass(of: definingClass) ?? refClass
        case .direct, .static: searchStart = refClass
        }
        if let start = searchStart,
           let (cls, dex, method) = findDexMethod(from: start, name: name, proto: proto),
           let code = method.code {
            // invoke-direct/super a un <init> host no debe buscar en el guest si
            // la clase encontrada es la misma pero el método es abstracto: code nil ya filtrado.
            return execute(cls: cls, dex: dex, method: method, code: code,
                           receiver: kind == .static ? nil : receiver, args: args)
        }
        // Sin método guest: despachar a la API host simulada.
        return HostAPI.invoke(runtime: self, receiver: receiver, className: refClass,
                              name: name, proto: proto, args: args,
                              isStatic: kind == .static, returnType: ret)
    }

    // MARK: - Ejecución de un método

    private func execute(cls: DexClass, dex: DexFile, method: DexMethod, code: DexCode,
                         receiver: GuestObject?, args: [Value]) -> Value {
        depth += 1
        defer { depth -= 1 }
        if depth > 400 {
            log("E", "KitKatEmu", "Profundidad de llamadas excedida en \(cls.name).\(method.ref.name); se aborta.")
            aborted = true
            return .null
        }
        let (paramTypes, _) = Descriptor.parseProto(method.ref.proto)
        var regs = [Value](repeating: .null, count: max(code.registers, 1))
        // Colocar this + argumentos al final, respetando slots anchos (J/D = 2).
        var slots: [(Int, Value)] = []
        var slot = 0
        if let receiver = receiver { slots.append((slot, .object(receiver))); slot += 1 }
        for (i, arg) in args.enumerated() {
            slots.append((slot, arg))
            slot += (i < paramTypes.count && Descriptor.isWide(paramTypes[i])) ? 2 : 1
        }
        let base = code.registers - code.ins
        for (off, value) in slots where base + off >= 0 && base + off < regs.count {
            regs[base + off] = value
        }

        let insns = code.insns
        var pc = 0
        var result: Value = .null

        func reg(_ i: Int) -> Value { (i >= 0 && i < regs.count) ? regs[i] : .null }
        func setReg(_ i: Int, _ v: Value) { if i >= 0 && i < regs.count { regs[i] = v } }
        func unit(_ i: Int) -> UInt16 { (i >= 0 && i < insns.count) ? insns[i] : 0 }
        func defaultFor(_ type: String) -> Value {
            switch type {
            case "J": return .long(0)
            case "F": return .float(0)
            case "D": return .double(0)
            case "V": return .null
            default: return type.hasPrefix("L") || type.hasPrefix("[") ? .null : .int(0)
            }
        }
        func gatherArgs(_ regList: [Int], _ ref: DexMethodRef, _ isStatic: Bool)
            -> (GuestObject?, [Value]) {
            var idx = 0
            var recv: GuestObject? = nil
            if !isStatic {
                recv = regList.first.flatMap { reg($0).asObject }
                idx = 1
            }
            var out: [Value] = []
            for t in ref.paramTypes {
                out.append(idx < regList.count ? reg(regList[idx]) : .null)
                idx += Descriptor.isWide(t) ? 2 : 1
            }
            return (recv, out)
        }

        while pc >= 0 && pc < insns.count {
            if aborted { return .null }
            budget -= 1
            if budget <= 0 {
                log("E", "KitKatEmu", "Presupuesto de instrucciones agotado (¿bucle infinito?) en \(cls.name).\(method.ref.name); se aborta la ejecución.")
                aborted = true
                return .null
            }
            let u = insns[pc]
            let op = UInt8(u & 0xFF)
            let a = Int((u >> 8) & 0xF)
            let b = Int((u >> 12) & 0xF)
            let aa = Int((u >> 8) & 0xFF)
            var next = pc + 1

            switch op {
            case 0x00: // nop (también payloads sueltos)
                break
            case 0x01, 0x04, 0x07: // move / move-wide / move-object vA, vB
                setReg(a, reg(b))
            case 0x02, 0x05, 0x08: // move/from16
                setReg(aa, reg(Int(unit(pc + 1)))); next = pc + 2
            case 0x03, 0x06, 0x09: // move/16
                setReg(Int(unit(pc + 1)), reg(Int(unit(pc + 2)))); next = pc + 3
            case 0x0A, 0x0B, 0x0C: // move-result*
                setReg(aa, result)
            case 0x0D: // move-exception
                setReg(aa, pendingException.map { .object($0) } ?? .null)
                pendingException = nil
            case 0x0E: // return-void
                return .null
            case 0x0F, 0x10, 0x11: // return / return-wide / return-object
                return reg(aa)
            case 0x12: // const/4
                var v = Int32(b); if v >= 8 { v -= 16 }
                setReg(a, .int(v))
            case 0x13: // const/16
                setReg(aa, .int(Int32(Int16(bitPattern: unit(pc + 1))))); next = pc + 2
            case 0x14: // const
                let bits = UInt32(unit(pc + 1)) | (UInt32(unit(pc + 2)) << 16)
                setReg(aa, .int(Int32(bitPattern: bits))); next = pc + 3
            case 0x15: // const/high16
                setReg(aa, .int(Int32(bitPattern: UInt32(unit(pc + 1)) << 16))); next = pc + 2
            case 0x16: // const-wide/16
                setReg(aa, .long(Int64(Int16(bitPattern: unit(pc + 1))))); next = pc + 2
            case 0x17: // const-wide/32
                let bits = UInt32(unit(pc + 1)) | (UInt32(unit(pc + 2)) << 16)
                setReg(aa, .long(Int64(Int32(bitPattern: bits)))); next = pc + 3
            case 0x18: // const-wide
                var bits: UInt64 = 0
                for i in 0..<4 { bits |= UInt64(unit(pc + 1 + i)) << (16 * i) }
                setReg(aa, .long(Int64(bitPattern: bits))); next = pc + 5
            case 0x19: // const-wide/high16
                setReg(aa, .long(Int64(bitPattern: UInt64(unit(pc + 1)) << 48))); next = pc + 2
            case 0x1A: // const-string
                let idx = Int(unit(pc + 1))
                setReg(aa, .object(GuestObject.string(idx < dex.strings.count ? dex.strings[idx] : "")))
                next = pc + 2
            case 0x1B: // const-string/jumbo
                let idx = Int(UInt32(unit(pc + 1)) | (UInt32(unit(pc + 2)) << 16))
                setReg(aa, .object(GuestObject.string(idx < dex.strings.count ? dex.strings[idx] : "")))
                next = pc + 3
            case 0x1C: // const-class
                let idx = Int(unit(pc + 1))
                let o = GuestObject("Ljava/lang/Class;")
                o.hostString = idx < dex.types.count ? dex.types[idx] : "Ljava/lang/Object;"
                setReg(aa, .object(o)); next = pc + 2
            case 0x1D, 0x1E: // monitor-enter/exit: sin hilos guest reales, no-op
                break
            case 0x1F: // check-cast (no aborta: se registra y sigue)
                let idx = Int(unit(pc + 1))
                if let obj = reg(aa).asObject, idx < dex.types.count,
                   !isSubclass(obj.className, of: dex.types[idx]) {
                    log("W", "KitKatEmu", "check-cast fallaría: \(obj.className) no es \(dex.types[idx]) (se continúa)")
                }
                next = pc + 2
            case 0x20: // instance-of vA, vB, type@
                let idx = Int(unit(pc + 1))
                let ok = reg(b).asObject.map {
                    idx < dex.types.count && isSubclass($0.className, of: dex.types[idx])
                } ?? false
                setReg(a, .bool(ok)); next = pc + 2
            case 0x21: // array-length
                setReg(a, .int(Int32(reg(b).asObject?.arrayElements?.count ?? 0)))
            case 0x22: // new-instance
                let idx = Int(unit(pc + 1))
                setReg(aa, .object(instantiate(idx < dex.types.count ? dex.types[idx] : "Ljava/lang/Object;")))
                next = pc + 2
            case 0x23: // new-array vA, vB, type@
                let idx = Int(unit(pc + 1))
                let arrayType = idx < dex.types.count ? dex.types[idx] : "[Ljava/lang/Object;"
                let comp = String(arrayType.dropFirst())
                let size = max(0, min(Int(reg(b).asInt), 1_000_000))
                let fill: Value = (comp.hasPrefix("L") || comp.hasPrefix("[")) ? .null
                    : (comp == "J" ? .long(0) : comp == "D" ? .double(0)
                       : comp == "F" ? .float(0) : .int(0))
                setReg(a, .object(GuestObject.array(component: comp,
                                                    elements: [Value](repeating: fill, count: size))))
                next = pc + 2
            case 0x24, 0x25: // filled-new-array /range
                let idx = Int(unit(pc + 1))
                let arrayType = idx < dex.types.count ? dex.types[idx] : "[Ljava/lang/Object;"
                let comp = String(arrayType.dropFirst())
                var elements: [Value] = []
                if op == 0x24 {
                    let count = a
                    let w = unit(pc + 2)
                    let list = [Int(w & 0xF), Int((w >> 4) & 0xF), Int((w >> 8) & 0xF),
                                Int((w >> 12) & 0xF), b]
                    elements = (0..<count).map { reg(list[$0]) }
                } else {
                    let first = Int(unit(pc + 2))
                    elements = (0..<aa).map { reg(first + $0) }
                }
                result = .object(GuestObject.array(component: comp, elements: elements))
                next = pc + 3
            case 0x26: // fill-array-data vAA, +BBBBBBBB
                let off = Int32(bitPattern: UInt32(unit(pc + 1)) | (UInt32(unit(pc + 2)) << 16))
                let p = pc + Int(off)
                if let obj = reg(aa).asObject, p + 4 <= insns.count {
                    let width = Int(unit(p + 1))
                    let count = Int(UInt32(unit(p + 2)) | (UInt32(unit(p + 3)) << 16))
                    var bytes: [UInt8] = []
                    var q = p + 4
                    while bytes.count < width * count && q < insns.count {
                        bytes.append(UInt8(unit(q) & 0xFF)); bytes.append(UInt8(unit(q) >> 8)); q += 1
                    }
                    var elements: [Value] = []
                    for i in 0..<count {
                        let s = i * width
                        guard s + width <= bytes.count else { break }
                        switch width {
                        case 1: elements.append(.int(Int32(Int8(bitPattern: bytes[s]))))
                        case 2: elements.append(.int(Int32(Int16(bitPattern:
                            UInt16(bytes[s]) | (UInt16(bytes[s + 1]) << 8)))))
                        case 4:
                            var v: UInt32 = 0
                            for k in 0..<4 { v |= UInt32(bytes[s + k]) << (8 * k) }
                            elements.append(.int(Int32(bitPattern: v)))
                        case 8:
                            var v: UInt64 = 0
                            for k in 0..<8 { v |= UInt64(bytes[s + k]) << (8 * k) }
                            elements.append(.long(Int64(bitPattern: v)))
                        default: break
                        }
                    }
                    obj.arrayElements = elements
                    if obj.arrayComponent == "B" { obj.byteArray = bytes.prefix(count).map { $0 } }
                }
                next = pc + 3
            case 0x27: // throw
                pendingException = reg(aa).asObject
                log("E", "KitKatEmu", "Excepción guest sin capturar: \(reg(aa).javaString)")
                return .null
            case 0x28: // goto +AA
                var off = Int32(aa); if off >= 128 { off -= 256 }
                next = pc + Int(off)
            case 0x29: // goto/16
                next = pc + Int(Int16(bitPattern: unit(pc + 1)))
            case 0x2A: // goto/32
                let off = Int32(bitPattern: UInt32(unit(pc + 1)) | (UInt32(unit(pc + 2)) << 16))
                next = pc + Int(off)
            case 0x2B, 0x2C: // packed-switch / sparse-switch
                let off = Int32(bitPattern: UInt32(unit(pc + 1)) | (UInt32(unit(pc + 2)) << 16))
                let p = pc + Int(off)
                let value = reg(aa).asInt
                var target: Int? = nil
                if p >= 0 && p + 2 <= insns.count {
                    let size = Int(unit(p + 1))
                    if op == 0x2B { // packed: ident, size, first_key(2), targets(2 c/u)
                        let first = Int32(bitPattern: UInt32(unit(p + 2)) | (UInt32(unit(p + 3)) << 16))
                        let i = Int(value - first)
                        if i >= 0 && i < size {
                            let t = Int32(bitPattern: UInt32(unit(p + 4 + 2 * i)) |
                                        (UInt32(unit(p + 5 + 2 * i)) << 16))
                            target = pc + Int(t)
                        }
                    } else { // sparse: ident, size, keys(2 c/u), targets(2 c/u)
                        for i in 0..<size {
                            let key = Int32(bitPattern: UInt32(unit(p + 2 + 2 * i)) |
                                            (UInt32(unit(p + 3 + 2 * i)) << 16))
                            if key == value {
                                let baseT = p + 2 + 2 * size + 2 * i
                                let t = Int32(bitPattern: UInt32(unit(baseT)) |
                                              (UInt32(unit(baseT + 1)) << 16))
                                target = pc + Int(t)
                                break
                            }
                        }
                    }
                }
                next = target ?? (pc + 3)
            case 0x2D, 0x2E, 0x2F, 0x30, 0x31: // cmp* vAA, vBB, vCC
                let rb = Int(unit(pc + 1) & 0xFF), rc = Int(unit(pc + 1) >> 8)
                let x = reg(rb), y = reg(rc)
                var cmp: Int32 = 0
                if op == 0x31 {
                    cmp = x.asLong < y.asLong ? -1 : (x.asLong > y.asLong ? 1 : 0)
                } else {
                    let dx = (op <= 0x2E) ? Double(x.asFloat) : x.asDouble
                    let dy = (op <= 0x2E) ? Double(y.asFloat) : y.asDouble
                    if dx.isNaN || dy.isNaN {
                        cmp = (op == 0x2D || op == 0x2F) ? 1 : -1 // cmpg / cmpl
                    } else {
                        cmp = dx < dy ? -1 : (dx > dy ? 1 : 0)
                    }
                }
                setReg(aa, .int(cmp)); next = pc + 2
            case 0x32...0x37: // if-* vA, vB, +CCCC
                let x = reg(a), y = reg(b)
                let take: Bool
                switch op {
                case 0x32: take = valuesEqual(x, y)
                case 0x33: take = !valuesEqual(x, y)
                case 0x34: take = x.asInt < y.asInt
                case 0x35: take = x.asInt >= y.asInt
                case 0x36: take = x.asInt > y.asInt
                default: take = x.asInt <= y.asInt
                }
                next = take ? pc + Int(Int16(bitPattern: unit(pc + 1))) : pc + 2
            case 0x38...0x3D: // if-*z vAA, +BBBB
                let x = reg(aa).asInt
                let isNull = reg(aa).isNull
                let take: Bool
                switch op {
                case 0x38: take = x == 0 || isNull
                case 0x39: take = x != 0 && !isNull
                case 0x3A: take = x < 0
                case 0x3B: take = x >= 0
                case 0x3C: take = x > 0
                default: take = x <= 0
                }
                next = take ? pc + Int(Int16(bitPattern: unit(pc + 1))) : pc + 2
            case 0x44...0x4A: // aget* vAA, vBB, vCC
                let rb = Int(unit(pc + 1) & 0xFF), rc = Int(unit(pc + 1) >> 8)
                let arr = reg(rb).asObject
                let i = Int(reg(rc).asInt)
                if let els = arr?.arrayElements, i >= 0 && i < els.count {
                    setReg(aa, els[i])
                } else {
                    setReg(aa, op == 0x45 ? .long(0) : .int(0))
                }
                next = pc + 2
            case 0x4B...0x51: // aput* vAA, vBB, vCC
                let rb = Int(unit(pc + 1) & 0xFF), rc = Int(unit(pc + 1) >> 8)
                if let arr = reg(rb).asObject {
                    let i = Int(reg(rc).asInt)
                    if arr.arrayElements != nil && i >= 0 && i < arr.arrayElements!.count {
                        arr.arrayElements![i] = reg(aa)
                        if arr.arrayComponent == "B" {
                            if arr.byteArray == nil {
                                arr.byteArray = arr.arrayElements!.map { UInt8(bitPattern: Int8(truncatingIfNeeded: $0.asInt)) }
                            }
                            if i < arr.byteArray!.count {
                                arr.byteArray![i] = UInt8(bitPattern: Int8(truncatingIfNeeded: reg(aa).asInt))
                            }
                        }
                    }
                }
                next = pc + 2
            case 0x52...0x58, 0x59...0x5F: // iget*/iput* vA, vB, field@
                let idx = Int(unit(pc + 1))
                if idx < dex.fields.count {
                    let ref = dex.fields[idx]
                    let key = "\(ref.name):\(ref.type)"
                    if ref.name == "recorder" {
                        log("D", "KitKatEmu", "campo recorder op=\(op) valor=\(reg(a).javaString) objeto=\(reg(b).javaString) guardado=\(reg(b).asObject?.fields[key]?.javaString ?? "nil")")
                    }
                    if op <= 0x58 {
                        if let obj = reg(b).asObject, let v = obj.fields[key] {
                            setReg(a, v)
                        } else if let obj = reg(b).asObject,
                                  let v = HostAPI.instanceField(runtime: self, obj: obj, ref: ref) {
                            setReg(a, v)
                        } else {
                            setReg(a, defaultFor(ref.type))
                        }
                    } else if let obj = reg(b).asObject {
                        obj.fields[key] = reg(a)
                        HostAPI.didSetInstanceField(runtime: self, obj: obj, ref: ref, value: reg(a))
                    }
                }
                next = pc + 2
            case 0x60...0x66, 0x67...0x6D: // sget*/sput* vAA, field@
                let idx = Int(unit(pc + 1))
                if idx < dex.fields.count {
                    let ref = dex.fields[idx]
                    let key = "\(ref.className).\(ref.name):\(ref.type)"
                    if op <= 0x66 {
                        if let v = staticFields[key] {
                            setReg(aa, v)
                        } else if let v = HostAPI.knownStaticField(runtime: self, ref: ref) {
                            setReg(aa, v)
                        } else {
                            logUnknown("campo estático \(Descriptor.dotted(ref.className)).\(ref.name)")
                            setReg(aa, defaultFor(ref.type))
                        }
                    } else {
                        staticFields[key] = reg(aa)
                    }
                }
                next = pc + 2
            case 0x6E...0x72, 0x74...0x78: // invoke-* / invoke-*/range
                let idx = Int(unit(pc + 1))
                guard idx < dex.methods.count else { next = pc + 3; break }
                let ref = dex.methods[idx]
                let isStatic = (op == 0x71 || op == 0x77)
                var regList: [Int] = []
                if op <= 0x72 {
                    let w = unit(pc + 2)
                    let list = [Int(w & 0xF), Int((w >> 4) & 0xF), Int((w >> 8) & 0xF),
                                Int((w >> 12) & 0xF), b]
                    regList = Array(list.prefix(a))
                } else {
                    let first = Int(unit(pc + 2))
                    regList = (0..<aa).map { first + $0 }
                }
                let (recv, callArgs) = gatherArgs(regList, ref, isStatic)
                let kind: InvokeKind
                switch op {
                case 0x6E, 0x74: kind = .virtual
                case 0x6F, 0x75: kind = .super
                case 0x70, 0x76: kind = .direct
                case 0x71, 0x77: kind = .static
                default: kind = .interface
                }
                if !isStatic && recv == nil && regList.first.map({ !reg($0).isNull }) != true {
                    log("W", "KitKatEmu", "NullPointer: \(Descriptor.dotted(ref.className)).\(ref.name) sobre null (se continúa)")
                    result = defaultFor(ref.returnType)
                } else {
                    result = invoke(receiver: recv, refClass: ref.className, name: ref.name,
                                    proto: ref.proto, args: callArgs, kind: kind,
                                    definingClass: cls.name)
                }
                next = pc + 3
            case 0x7B...0x8F: // unarios y conversiones vA, vB
                setReg(a, unary(op, reg(b)))
            case 0x90...0xAF: // binarios 23x vAA, vBB, vCC
                let rb = Int(unit(pc + 1) & 0xFF), rc = Int(unit(pc + 1) >> 8)
                if let v = binary(op, reg(rb), reg(rc)) { setReg(aa, v) } else { return .null }
                next = pc + 2
            case 0xB0...0xCF: // binarios 2addr vA, vB
                if let v = binary(op - 0x20, reg(a), reg(b)) { setReg(a, v) } else { return .null }
            case 0xD0...0xD7: // lit16 vA, vB, #CCCC
                let lit = Int32(Int16(bitPattern: unit(pc + 1)))
                let base: UInt8 = [0x90, 0x91, 0x92, 0x93, 0x94, 0x95, 0x96, 0x97][Int(op - 0xD0)]
                if let v = binary(base, reg(b), .int(lit)) { setReg(a, v) } else { return .null }
                next = pc + 2
            case 0xD8...0xE2: // lit8 vAA, vBB, #CC
                let rb = Int(unit(pc + 1) & 0xFF)
                var lit = Int32(unit(pc + 1) >> 8); if lit >= 128 { lit -= 256 }
                let ops: [UInt8] = [0x90, 0x93, 0x94, 0x95, 0x96, 0x97, 0x98, 0x99, 0x9A, 0x9B, 0x9C]
                if let v = binary(ops[Int(op - 0xD8)], reg(rb), .int(lit)) { setReg(aa, v) } else { return .null }
                next = pc + 2
            default:
                logUnknown("opcode 0x\(String(op, radix: 16))")
                next = pc + 1
            }
            pc = next
        }
        return .null
    }

    private func valuesEqual(_ x: Value, _ y: Value) -> Bool {
        if x.isNull || y.isNull { return x.isNull && y.isNull }
        if let xo = x.asObject, let yo = y.asObject { return xo === yo }
        return x.asInt == y.asInt
    }

    private func unary(_ op: UInt8, _ v: Value) -> Value {
        switch op {
        case 0x7B: return .int(0 &- v.asInt)                    // neg-int
        case 0x7C: return .int(~v.asInt)                        // not-int
        case 0x7D: return .long(0 &- v.asLong)                  // neg-long
        case 0x7E: return .long(~v.asLong)                      // not-long
        case 0x7F: return .float(-v.asFloat)                    // neg-float
        case 0x80: return .double(-v.asDouble)                  // neg-double
        case 0x81: return .long(Int64(v.asInt))                 // int-to-long
        case 0x82: return .float(Float(v.asInt))                // int-to-float
        case 0x83: return .double(Double(v.asInt))              // int-to-double
        case 0x84: return .int(Int32(truncatingIfNeeded: v.asLong)) // long-to-int
        case 0x85: return .float(Float(v.asLong))
        case 0x86: return .double(Double(v.asLong))
        case 0x87: return .int(clampInt(Double(v.asFloat)))
        case 0x88: return .long(clampLong(Double(v.asFloat)))
        case 0x89: return .double(Double(v.asFloat))
        case 0x8A: return .int(clampInt(v.asDouble))
        case 0x8B: return .long(clampLong(v.asDouble))
        case 0x8C: return .float(Float(v.asDouble))
        case 0x8D: return .int(Int32(Int8(truncatingIfNeeded: v.asInt)))   // int-to-byte
        case 0x8E: return .int(Int32(UInt16(truncatingIfNeeded: v.asInt))) // int-to-char
        case 0x8F: return .int(Int32(Int16(truncatingIfNeeded: v.asInt)))  // int-to-short
        default: return v
        }
    }
    private func clampInt(_ d: Double) -> Int32 {
        if d.isNaN { return 0 }
        return Int32(max(Double(Int32.min), min(Double(Int32.max), d)))
    }
    private func clampLong(_ d: Double) -> Int64 {
        if d.isNaN { return 0 }
        return Int64(max(Double(Int64.min), min(Double(Int64.max), d)))
    }

    /// Operaciones binarias 0x90-0xAF. nil = excepción (división por cero).
    private func binary(_ op: UInt8, _ x: Value, _ y: Value) -> Value? {
        switch op {
        // int
        case 0x90: return .int(x.asInt &+ y.asInt)
        case 0x91: return .int(x.asInt &- y.asInt)
        case 0x92: return .int(x.asInt &* y.asInt)
        case 0x93:
            if y.asInt == 0 { arithException(); return nil }
            return .int((x.asInt == Int32.min && y.asInt == -1) ? Int32.min : x.asInt / y.asInt)
        case 0x94:
            if y.asInt == 0 { arithException(); return nil }
            return .int((x.asInt == Int32.min && y.asInt == -1) ? 0 : x.asInt % y.asInt)
        case 0x95: return .int(x.asInt & y.asInt)
        case 0x96: return .int(x.asInt | y.asInt)
        case 0x97: return .int(x.asInt ^ y.asInt)
        case 0x98: return .int(x.asInt << (y.asInt & 31))
        case 0x99: return .int(x.asInt >> (y.asInt & 31))
        case 0x9A: return .int(Int32(bitPattern: UInt32(bitPattern: x.asInt) >> (y.asInt & 31)))
        // long
        case 0x9B: return .long(x.asLong &+ y.asLong)
        case 0x9C: return .long(x.asLong &- y.asLong)
        case 0x9D: return .long(x.asLong &* y.asLong)
        case 0x9E:
            if y.asLong == 0 { arithException(); return nil }
            return .long((x.asLong == Int64.min && y.asLong == -1) ? Int64.min : x.asLong / y.asLong)
        case 0x9F:
            if y.asLong == 0 { arithException(); return nil }
            return .long((x.asLong == Int64.min && y.asLong == -1) ? 0 : x.asLong % y.asLong)
        case 0xA0: return .long(x.asLong & y.asLong)
        case 0xA1: return .long(x.asLong | y.asLong)
        case 0xA2: return .long(x.asLong ^ y.asLong)
        case 0xA3: return .long(x.asLong << (y.asInt & 63))
        case 0xA4: return .long(x.asLong >> (y.asInt & 63))
        case 0xA5: return .long(Int64(bitPattern: UInt64(bitPattern: x.asLong) >> (y.asInt & 63)))
        // float
        case 0xA6: return .float(x.asFloat + y.asFloat)
        case 0xA7: return .float(x.asFloat - y.asFloat)
        case 0xA8: return .float(x.asFloat * y.asFloat)
        case 0xA9: return .float(x.asFloat / y.asFloat)
        case 0xAA: return .float(x.asFloat.truncatingRemainder(dividingBy: y.asFloat))
        // double
        case 0xAB: return .double(x.asDouble + y.asDouble)
        case 0xAC: return .double(x.asDouble - y.asDouble)
        case 0xAD: return .double(x.asDouble * y.asDouble)
        case 0xAE: return .double(x.asDouble / y.asDouble)
        case 0xAF: return .double(x.asDouble.truncatingRemainder(dividingBy: y.asDouble))
        default: return .int(0)
        }
    }
    private func arithException() {
        let e = GuestObject("Ljava/lang/ArithmeticException;")
        e.hostString = "/ by zero"
        pendingException = e
        log("E", "KitKatEmu", "ArithmeticException: / by zero")
    }
}
