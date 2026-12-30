import Foundation

// Shim de la API de Android 4.4.4 (API 19) + java.lang/java.util básico.
// Cuando el bytecode invoca un método que no está en el DEX, se despacha aquí
// por firma. Lo no implementado se registra en consola y devuelve un valor por
// defecto: la app guest sigue viva en vez de crashear todo el emulador.
// Wi-Fi/red, cámara y micrófono son los del host vía HostBridge.

final class IntentBox {
    var action: String?; var data: String?; var componentClass: String?
    var extras: [String: Value] = [:]
}
final class ConnBox {
    var url: String; var method = "GET"; var status = 0
    var data = Data(); var fetched = false
    init(url: String) { self.url = url }
}
final class StreamBox {
    var data: Data; var pos = 0
    init(_ d: Data) { data = d }
}
final class DialogBox {
    var title = ""; var message = ""
    var positiveTitle: String?; var positiveListener: GuestObject?
    var negativeTitle: String?
}
final class ToastBox { var text = ""; var duration: Int32 = 0 }
final class RecorderBox { var file = "grabacion.m4a"; var recording = false }
final class IteratorBox { var items: [Value] = []; var index = 0 }

enum HostAPI {
    // MARK: Jerarquía host conocida
    static let superclasses: [String: String] = [
        "Landroid/widget/Button;": "Landroid/widget/TextView;",
        "Landroid/widget/EditText;": "Landroid/widget/TextView;",
        "Landroid/widget/TextView;": "Landroid/view/View;",
        "Landroid/widget/CheckBox;": "Landroid/widget/CompoundButton;",
        "Landroid/widget/Switch;": "Landroid/widget/CompoundButton;",
        "Landroid/widget/RadioButton;": "Landroid/widget/CompoundButton;",
        "Landroid/widget/ToggleButton;": "Landroid/widget/CompoundButton;",
        "Landroid/widget/CompoundButton;": "Landroid/widget/Button;",
        "Landroid/widget/ImageView;": "Landroid/view/View;",
        "Landroid/widget/ProgressBar;": "Landroid/view/View;",
        "Landroid/widget/LinearLayout;": "Landroid/view/ViewGroup;",
        "Landroid/widget/FrameLayout;": "Landroid/view/ViewGroup;",
        "Landroid/widget/RelativeLayout;": "Landroid/view/ViewGroup;",
        "Landroid/widget/ScrollView;": "Landroid/widget/FrameLayout;",
        "Landroid/widget/HorizontalScrollView;": "Landroid/widget/FrameLayout;",
        "Landroid/widget/ListView;": "Landroid/widget/AbsListView;",
        "Landroid/widget/AbsListView;": "Landroid/widget/AdapterView;",
        "Landroid/widget/AdapterView;": "Landroid/view/ViewGroup;",
        "Landroid/view/ViewGroup;": "Landroid/view/View;",
        "Landroid/view/View;": "Ljava/lang/Object;",
        "Landroid/view/SurfaceView;": "Landroid/view/View;",
        "Landroid/webkit/WebView;": "Landroid/widget/AbsoluteLayout;",
        "Landroid/widget/AbsoluteLayout;": "Landroid/view/ViewGroup;",
        "Landroid/app/Activity;": "Landroid/view/ContextThemeWrapper;",
        "Landroid/view/ContextThemeWrapper;": "Landroid/content/ContextWrapper;",
        "Landroid/content/ContextWrapper;": "Landroid/content/Context;",
        "Landroid/content/Context;": "Ljava/lang/Object;",
        "Landroid/app/Service;": "Landroid/content/ContextWrapper;",
        "Landroid/app/Dialog;": "Ljava/lang/Object;",
        "Landroid/app/AlertDialog;": "Landroid/app/Dialog;",
        "Ljava/lang/StringBuilder;": "Ljava/lang/AbstractStringBuilder;",
        "Ljava/lang/StringBuffer;": "Ljava/lang/AbstractStringBuilder;",
        "Ljava/lang/AbstractStringBuilder;": "Ljava/lang/Object;",
        "Ljava/util/ArrayList;": "Ljava/util/AbstractList;",
        "Ljava/util/LinkedList;": "Ljava/util/AbstractList;",
        "Ljava/util/AbstractList;": "Ljava/util/AbstractCollection;",
        "Ljava/util/HashSet;": "Ljava/util/AbstractSet;",
        "Ljava/util/AbstractSet;": "Ljava/util/AbstractCollection;",
        "Ljava/util/AbstractCollection;": "Ljava/lang/Object;",
        "Ljava/util/HashMap;": "Ljava/util/AbstractMap;",
        "Ljava/util/AbstractMap;": "Ljava/lang/Object;",
        "Ljava/lang/Integer;": "Ljava/lang/Number;",
        "Ljava/lang/Long;": "Ljava/lang/Number;",
        "Ljava/lang/Float;": "Ljava/lang/Number;",
        "Ljava/lang/Double;": "Ljava/lang/Number;",
        "Ljava/lang/Short;": "Ljava/lang/Number;",
        "Ljava/lang/Byte;": "Ljava/lang/Number;",
        "Ljava/lang/Number;": "Ljava/lang/Object;",
        "Ljava/lang/Boolean;": "Ljava/lang/Object;",
        "Ljava/lang/Character;": "Ljava/lang/Object;",
        "Ljava/lang/Exception;": "Ljava/lang/Throwable;",
        "Ljava/lang/RuntimeException;": "Ljava/lang/Exception;",
        "Ljava/lang/ArithmeticException;": "Ljava/lang/RuntimeException;",
        "Ljava/lang/NullPointerException;": "Ljava/lang/RuntimeException;",
        "Ljava/lang/IllegalArgumentException;": "Ljava/lang/RuntimeException;",
        "Ljava/lang/Throwable;": "Ljava/lang/Object;",
        "Ljava/io/IOException;": "Ljava/lang/Exception;",
        "Ljava/net/HttpURLConnection;": "Ljava/net/URLConnection;",
        "Ljava/net/URLConnection;": "Ljava/lang/Object;",
        "Ljava/io/ByteArrayInputStream;": "Ljava/io/InputStream;",
        "Ljava/io/InputStream;": "Ljava/lang/Object;",
        "Ljava/io/ByteArrayOutputStream;": "Ljava/io/OutputStream;",
        "Ljava/io/OutputStream;": "Ljava/lang/Object;",
        "Ljava/io/BufferedReader;": "Ljava/io/Reader;",
        "Ljava/io/InputStreamReader;": "Ljava/io/Reader;",
        "Ljava/io/Reader;": "Ljava/lang/Object;",
        "Landroid/os/Bundle;": "Ljava/lang/Object;",
        "Landroid/content/Intent;": "Ljava/lang/Object;",
    ]
    static func superclass(of className: String) -> String? {
        if className == "Ljava/lang/Object;" { return nil }
        return superclasses[className] ?? "Ljava/lang/Object;"
    }

    static let viewKinds: [String: String] = [
        "Landroid/view/View;": "View", "Landroid/view/ViewGroup;": "FrameLayout",
        "Landroid/widget/TextView;": "TextView", "Landroid/widget/Button;": "Button",
        "Landroid/widget/EditText;": "EditText", "Landroid/widget/CheckBox;": "CheckBox",
        "Landroid/widget/Switch;": "Switch", "Landroid/widget/RadioButton;": "CheckBox",
        "Landroid/widget/ToggleButton;": "Switch", "Landroid/widget/CompoundButton;": "CheckBox",
        "Landroid/widget/LinearLayout;": "LinearLayout",
        "Landroid/widget/FrameLayout;": "FrameLayout",
        "Landroid/widget/RelativeLayout;": "RelativeLayout",
        "Landroid/widget/ScrollView;": "ScrollView",
        "Landroid/widget/HorizontalScrollView;": "ScrollView",
        "Landroid/widget/ImageView;": "ImageView",
        "Landroid/widget/ProgressBar;": "ProgressBar",
        "Landroid/widget/ListView;": "LinearLayout",
        "Landroid/view/SurfaceView;": "SurfaceView",
        "Landroid/webkit/WebView;": "WebView",
    ]

    /// Prepara el payload host de un objeto recién creado con new-instance.
    static func prepare(_ obj: GuestObject, runtime: KitKatRuntime) {
        let c = obj.className
        if let kind = viewKinds[c] {
            let v = HostView(kind: kind); v.guestObject = obj; obj.host = v; return
        }
        if runtime.isSubclass(c, of: "Landroid/view/View;") {
            // Vista personalizada del APK: se renderiza como contenedor.
            let v = HostView(kind: "FrameLayout"); v.guestObject = obj; obj.host = v; return
        }
        switch c {
        case "Ljava/lang/StringBuilder;", "Ljava/lang/StringBuffer;":
            obj.host = Box<String>("")
        case "Ljava/util/ArrayList;", "Ljava/util/LinkedList;", "Ljava/util/HashSet;":
            obj.host = Box<[Value]>([])
        case "Ljava/util/HashMap;", "Ljava/util/Hashtable;", "Landroid/os/Bundle;",
             "Landroid/content/SharedPreferences;", "Landroid/content/SharedPreferences$Editor;":
            obj.host = Box<[(Value, Value)]>([])
        case "Landroid/content/Intent;":
            obj.host = IntentBox()
        case "Landroid/app/AlertDialog$Builder;", "Landroid/app/AlertDialog;":
            obj.host = DialogBox()
        case "Landroid/widget/Toast;":
            obj.host = ToastBox()
        case "Landroid/media/MediaRecorder;", "Landroid/media/AudioRecord;":
            obj.host = RecorderBox()
        case "Ljava/io/ByteArrayOutputStream;":
            obj.host = Box<Data>(Data())
        case "Ljava/util/Random;":
            obj.host = Box<UInt64>(UInt64(Date().timeIntervalSince1970 * 1000) | 1)
        default:
            break
        }
    }

    static func view(of obj: GuestObject?) -> HostView? { obj?.host as? HostView }

    // MARK: Campos estáticos conocidos (constantes de la API)
    static func knownStaticField(runtime: KitKatRuntime, ref: DexFieldRef) -> Value? {
        let key = "\(Descriptor.dotted(ref.className)).\(ref.name)"
        let ints: [String: Int32] = [
            "android.view.View.VISIBLE": 0, "android.view.View.INVISIBLE": 4,
            "android.view.View.GONE": 8, "android.view.View.NO_ID": -1,
            "android.widget.LinearLayout.HORIZONTAL": 0,
            "android.widget.LinearLayout.VERTICAL": 1,
            "android.widget.Toast.LENGTH_SHORT": 0, "android.widget.Toast.LENGTH_LONG": 1,
            "android.view.Gravity.CENTER": 17, "android.view.Gravity.CENTER_HORIZONTAL": 1,
            "android.view.Gravity.CENTER_VERTICAL": 16, "android.view.Gravity.LEFT": 3,
            "android.view.Gravity.RIGHT": 5, "android.view.Gravity.TOP": 48,
            "android.view.Gravity.BOTTOM": 80, "android.view.Gravity.NO_GRAVITY": 0,
            "android.graphics.Color.BLACK": Int32(bitPattern: 0xFF000000),
            "android.graphics.Color.WHITE": -1,
            "android.graphics.Color.RED": Int32(bitPattern: 0xFFFF0000),
            "android.graphics.Color.GREEN": Int32(bitPattern: 0xFF00FF00),
            "android.graphics.Color.BLUE": Int32(bitPattern: 0xFF0000FF),
            "android.graphics.Color.YELLOW": Int32(bitPattern: 0xFFFFFF00),
            "android.graphics.Color.CYAN": Int32(bitPattern: 0xFF00FFFF),
            "android.graphics.Color.MAGENTA": Int32(bitPattern: 0xFFFF00FF),
            "android.graphics.Color.GRAY": Int32(bitPattern: 0xFF888888),
            "android.graphics.Color.DKGRAY": Int32(bitPattern: 0xFF444444),
            "android.graphics.Color.LTGRAY": Int32(bitPattern: 0xFFCCCCCC),
            "android.graphics.Color.TRANSPARENT": 0,
            "android.os.Build.VERSION.SDK_INT": 19,
            "android.os.Build.VERSION_CODES.KITKAT": 19,
            "java.lang.Integer.MAX_VALUE": Int32.max, "java.lang.Integer.MIN_VALUE": Int32.min,
            "android.media.MediaRecorder$AudioSource.MIC": 1,
            "android.media.MediaRecorder$AudioSource.DEFAULT": 0,
            "android.media.MediaRecorder$OutputFormat.MPEG_4": 2,
            "android.media.MediaRecorder$OutputFormat.THREE_GPP": 1,
            "android.media.MediaRecorder$AudioEncoder.AAC": 3,
            "android.media.MediaRecorder$AudioEncoder.AMR_NB": 1,
            "android.net.ConnectivityManager.TYPE_WIFI": 1,
            "android.net.ConnectivityManager.TYPE_MOBILE": 0,
            "android.content.Context.MODE_PRIVATE": 0,
            "android.util.Log.DEBUG": 3, "android.util.Log.INFO": 4,
            "android.util.Log.WARN": 5, "android.util.Log.ERROR": 6,
            "android.view.WindowManager$LayoutParams.MATCH_PARENT": -1,
            "android.view.WindowManager$LayoutParams.WRAP_CONTENT": -2,
            "android.view.ViewGroup$LayoutParams.MATCH_PARENT": -1,
            "android.view.ViewGroup$LayoutParams.WRAP_CONTENT": -2,
            "android.widget.RelativeLayout.CENTER_IN_PARENT": 13,
            "android.widget.RelativeLayout.ALIGN_PARENT_TOP": 10,
            "android.widget.RelativeLayout.ALIGN_PARENT_BOTTOM": 12,
        ]
        if let v = ints[key] { return .int(v) }
        let strings: [String: String] = [
            "android.os.Build.VERSION.RELEASE": "4.4.4",
            "android.os.Build.VERSION.CODENAME": "REL",
            "android.os.Build.MODEL": "DreamByte KitKat Emu (host iOS)",
            "android.os.Build.MANUFACTURER": "DreamByte Studios",
            "android.os.Build.BRAND": "DreamByte",
            "android.os.Build.DEVICE": "kitkat-emu",
            "android.os.Build.PRODUCT": "kitkat-emu",
            "android.os.Build.HARDWARE": "ios-host",
            "android.content.Intent.ACTION_VIEW": "android.intent.action.VIEW",
            "android.content.Intent.ACTION_MAIN": "android.intent.action.MAIN",
            "android.content.Intent.ACTION_SEND": "android.intent.action.SEND",
            "android.content.Intent.CATEGORY_LAUNCHER": "android.intent.category.LAUNCHER",
            "android.content.Intent.EXTRA_TEXT": "android.intent.extra.TEXT",
            "android.content.Context.CONNECTIVITY_SERVICE": "connectivity",
            "android.content.Context.WIFI_SERVICE": "wifi",
            "android.content.Context.AUDIO_SERVICE": "audio",
            "android.content.Context.LAYOUT_INFLATER_SERVICE": "layout_inflater",
            "android.content.Context.SENSOR_SERVICE": "sensor",
            "android.content.Context.POWER_SERVICE": "power",
            "android.content.Context.NOTIFICATION_SERVICE": "notification",
            "android.content.Context.INPUT_METHOD_SERVICE": "input_method",
            "android.content.Context.CLIPBOARD_SERVICE": "clipboard",
            "android.content.Context.VIBRATOR_SERVICE": "vibrator",
        ]
        if let v = strings[key] { return GuestObject.stringValue(v) }
        if key == "java.lang.System.out" || key == "java.lang.System.err" {
            let o = GuestObject("Ljava/io/PrintStream;")
            o.hostString = key.hasSuffix("out") ? "out" : "err"
            return .object(o)
        }
        if key == "java.lang.Boolean.TRUE" || key == "java.lang.Boolean.FALSE" {
            let o = GuestObject("Ljava/lang/Boolean;")
            o.hostInt = key.hasSuffix("TRUE") ? 1 : 0
            return .object(o)
        }
        if key == "java.lang.Math.PI" { return .double(Double.pi) }
        if key == "java.lang.Math.E" { return .double(2.718281828459045) }
        return nil
    }

    static func instanceField(runtime: KitKatRuntime, obj: GuestObject, ref: DexFieldRef) -> Value? {
        if let v = view(of: obj) {
            switch ref.name {
            case "id": return .int(v.id)
            default: break
            }
        }
        return nil
    }
    static func didSetInstanceField(runtime: KitKatRuntime, obj: GuestObject,
                                    ref: DexFieldRef, value: Value) {}
}

// MARK: - Despacho de métodos host
extension HostAPI {
    static func invoke(runtime: KitKatRuntime, receiver: GuestObject?, className: String,
                       name: String, proto: String, args: [Value], isStatic: Bool,
                       returnType: String) -> Value {
        let bridge = runtime.bridge
        func s(_ i: Int) -> String { i < args.count ? args[i].javaString : "" }
        func o(_ i: Int) -> GuestObject? { i < args.count ? args[i].asObject : nil }
        func n(_ i: Int) -> Int32 { i < args.count ? args[i].asInt : 0 }
        func str(_ v: String) -> Value { GuestObject.stringValue(v) }
        func def() -> Value {
            switch returnType {
            case "J": return .long(0)
            case "F": return .float(0)
            case "D": return .double(0)
            case "Z", "B", "C", "S", "I": return .int(0)
            default: return .null
            }
        }
        let cls = Descriptor.dotted(className)

        // ---------- constructores ----------
        if name == "<init>" {
            if let r = receiver {
                prepare(r, runtime: runtime)
                switch r.className {
                case "Ljava/lang/String;":
                    if let first = args.first {
                        if let bytes = first.asObject?.byteArray {
                            r.hostString = String(bytes: bytes, encoding: .utf8) ?? ""
                        } else if let els = first.asObject?.arrayElements {
                            r.hostString = String(els.map {
                                Character(UnicodeScalar(UInt32(max(0, $0.asInt))) ?? UnicodeScalar(UInt8(32)))
                            })
                        } else { r.hostString = first.javaString }
                    } else { r.hostString = "" }
                case "Ljava/lang/StringBuilder;", "Ljava/lang/StringBuffer;":
                    if let box = r.host as? Box<String>, !args.isEmpty {
                        box.value = s(0)
                    }
                case "Ljava/lang/Integer;", "Ljava/lang/Short;", "Ljava/lang/Byte;":
                    r.hostInt = n(0)
                    if !args.isEmpty, args[0].asObject != nil { r.hostInt = Int32(s(0)) ?? 0 }
                case "Ljava/lang/Long;": r.hostInt = Int32(truncatingIfNeeded: args.first?.asLong ?? 0)
                    r.fields["__long"] = .long(args.first?.asLong ?? 0)
                case "Ljava/lang/Float;", "Ljava/lang/Double;":
                    r.fields["__double"] = .double(args.first?.asDouble ?? 0)
                case "Ljava/lang/Boolean;":
                    r.hostInt = (!args.isEmpty && (args[0].truthy || s(0) == "true")) ? 1 : 0
                case "Ljava/lang/Character;": r.hostInt = n(0)
                case "Ljava/lang/Exception;", "Ljava/lang/RuntimeException;",
                     "Ljava/lang/Throwable;", "Ljava/io/IOException;",
                     "Ljava/lang/IllegalArgumentException;", "Ljava/lang/NullPointerException;":
                    r.hostString = args.isEmpty ? "" : s(0)
                case "Landroid/content/Intent;":
                    if let box = r.host as? IntentBox {
                        if args.count == 1 { box.action = s(0) }
                        if args.count >= 2 {
                            box.action = s(0)
                            if let c = o(1), c.className == "Ljava/lang/Class;" {
                                box.componentClass = c.hostString
                            } else if args.count >= 2 { box.data = s(1) }
                        }
                    }
                case "Ljava/net/URL;":
                    r.hostString = s(0)
                case "Ljava/io/File;":
                    r.hostString = args.count >= 2 ? s(0) + "/" + s(1) : s(0)
                case "Ljava/io/ByteArrayInputStream;":
                    let bytes = o(0)?.byteArray ?? []
                    r.host = StreamBox(Data(bytes))
                case "Ljava/io/InputStreamReader;", "Ljava/io/BufferedReader;":
                    if let inner = o(0), let sb = inner.host as? StreamBox {
                        r.host = StreamBox(sb.data)
                    } else if let inner = o(0), let text = inner.hostString {
                        r.host = StreamBox(Data(text.utf8))
                    } else { r.host = StreamBox(Data()) }
                case "Ljava/lang/Thread;":
                    if let run = o(0) { r.fields["__runnable"] = .object(run) }
                case "Ljava/util/Date;":
                    r.fields["__time"] = .long(args.first?.asLong ??
                        Int64(Date().timeIntervalSince1970 * 1000))
                case "Ljava/util/Random;":
                    if let seed = args.first?.asLong, seed != 0 {
                        r.host = Box<UInt64>(UInt64(bitPattern: seed) | 1)
                    }
                case "Lorg/json/JSONObject;":
                    r.host = Box<[(Value, Value)]>(parseJSONObject(s(0)))
                case "Lorg/json/JSONArray;":
                    r.host = Box<[Value]>(parseJSONArray(s(0)))
                case "Landroid/content/ComponentName;":
                    r.hostString = Descriptor.ofDotted(s(1))
                default:
                    if view(of: r) != nil, let ctx = o(0) {
                        r.fields["__context"] = .object(ctx)
                    }
                }
            }
            return .null
        }

        // ---------- estáticos por clase ----------
        if isStatic {
            switch (cls, name) {
            case ("android.util.Log", "d"), ("android.util.Log", "e"),
                 ("android.util.Log", "i"), ("android.util.Log", "w"),
                 ("android.util.Log", "v"):
                bridge.log(level: name.uppercased(), tag: s(0), message: s(1))
                return .int(0)
            case ("android.widget.Toast", "makeText"):
                let t = GuestObject("Landroid/widget/Toast;")
                let box = ToastBox(); box.text = s(1); box.duration = n(2)
                t.host = box
                return .object(t)
            case ("android.hardware.Camera", "open"):
                let c = GuestObject("Landroid/hardware/Camera;")
                c.hostInt = n(0)
                return .object(c)
            case ("android.hardware.Camera", "getNumberOfCameras"):
                return .int(2)
            case ("java.lang.System", "currentTimeMillis"):
                return .long(Int64(Date().timeIntervalSince1970 * 1000))
            case ("java.lang.System", "nanoTime"):
                return .long(Int64(Date().timeIntervalSince1970 * 1_000_000_000))
            case ("java.lang.System", "getProperty"):
                return str(s(0) == "os.name" ? "Android" : "")
            case ("java.lang.Thread", "sleep"):
                let ms = args.first?.asLong ?? 0
                if ms > 0 { Thread.sleep(forTimeInterval: Double(min(ms, 30_000)) / 1000) }
                return .null
            case ("java.lang.Thread", "currentThread"):
                return .object(GuestObject("Ljava/lang/Thread;"))
            case ("android.os.Looper", "myLooper"), ("android.os.Looper", "getMainLooper"):
                return .object(GuestObject("Landroid/os/Looper;"))
            case ("android.os.Looper", "prepare"), ("android.os.Looper", "loop"):
                return .null
            case ("android.os.Message", "obtain"):
                return .object(GuestObject("Landroid/os/Message;"))
            case ("android.os.Process", "myPid"):
                return .int(4242)
            case ("java.lang.Class", "forName"):
                let c = GuestObject("Ljava/lang/Class;")
                c.hostString = Descriptor.ofDotted(s(0))
                return .object(c)
            case ("java.util.UUID", "randomUUID"):
                let u = GuestObject("Ljava/util/UUID;")
                u.hostString = UUID().uuidString.lowercased()
                return .object(u)
            case ("android.graphics.Color", "parseColor"):
                return .int(parseColor(s(0)))
            case ("android.graphics.Color", "rgb"):
                return .int(Int32(bitPattern: 0xFF000000 | (UInt32(n(0) & 0xFF) << 16)
                                  | (UInt32(n(1) & 0xFF) << 8) | UInt32(n(2) & 0xFF)))
            case ("android.graphics.Color", "argb"):
                return .int(Int32(bitPattern: (UInt32(n(0) & 0xFF) << 24)
                                  | (UInt32(n(1) & 0xFF) << 16) | (UInt32(n(2) & 0xFF) << 8)
                                  | UInt32(n(3) & 0xFF)))
            case ("android.net.Uri", "parse"):
                let u = GuestObject("Landroid/net/Uri;"); u.hostString = s(0)
                return .object(u)
            case ("android.text.TextUtils", "isEmpty"):
                return .bool(args.first?.isNull ?? true || s(0).isEmpty)
            case ("android.text.TextUtils", "equals"):
                return .bool(s(0) == s(1))
            case ("android.util.Base64", "encodeToString"):
                let bytes = o(0)?.byteArray ?? []
                return str(Data(bytes).base64EncodedString())
            case ("android.util.Base64", "decode"):
                let d = Data(base64Encoded: s(0)) ?? Data()
                return GuestObject.byteArrayValue([UInt8](d))
            case ("android.os.Environment", "getExternalStorageDirectory"),
                 ("android.os.Environment", "getDataDirectory"):
                let f = GuestObject("Ljava/io/File;"); f.hostString = "/Documents"
                return .object(f)
            case ("android.media.AudioRecord", "getMinBufferSize"):
                return .int(4096)
            case ("android.view.LayoutInflater", "from"):
                return .object(GuestObject("Landroid/view/LayoutInflater;"))
            case ("java.util.Arrays", "toString"):
                return str(args.first?.javaString ?? "[]")
            case ("java.util.Arrays", "asList"):
                let list = GuestObject("Ljava/util/ArrayList;")
                list.host = Box<[Value]>(o(0)?.arrayElements ?? [])
                return .object(list)
            case ("java.lang.String", "valueOf"), ("java.lang.String", "format"):
                if name == "format" { return str(formatString(s(0), args: args)) }
                if let first = args.first {
                    if let els = first.asObject?.arrayElements, first.asObject?.arrayComponent == "C" {
                        return str(String(els.map {
                            Character(UnicodeScalar(UInt32(max(0, $0.asInt))) ?? UnicodeScalar(UInt8(32)))
                        }))
                    }
                    return str(first.javaString)
                }
                return str("")
            default:
                break
            }
            // Math, parseos y valueOf de envoltorios
            if cls == "java.lang.Math" { return math(name, args) }
            if name == "parseInt" || name == "parseLong" {
                return name == "parseInt" ? .int(Int32(s(0)) ?? 0) : .long(Int64(s(0)) ?? 0)
            }
            if name == "parseFloat" { return .float(Float(s(0)) ?? 0) }
            if name == "parseDouble" { return .double(Double(s(0)) ?? 0) }
            if name == "parseBoolean" { return .bool(s(0).lowercased() == "true") }
            if name == "valueOf" {
                let obj = GuestObject(className)
                prepare(obj, runtime: runtime)
                if let first = args.first {
                    obj.hostInt = first.asInt
                    obj.fields["__long"] = .long(first.asLong)
                    obj.fields["__double"] = .double(first.asDouble)
                    if first.asObject != nil {
                        obj.hostInt = Int32(first.javaString) ?? (first.javaString == "true" ? 1 : 0)
                        obj.fields["__double"] = .double(Double(first.javaString) ?? 0)
                    }
                }
                return .object(obj)
            }
            if name == "toString" && args.count == 1 { return str(args[0].javaString) }
            if name == "toHexString" { return str(String(UInt32(bitPattern: n(0)), radix: 16)) }
            if cls == "java.lang.Character" {
                let ch = UnicodeScalar(UInt32(max(0, n(0)))) ?? UnicodeScalar(UInt8(32))
                switch name {
                case "isDigit": return .bool(CharacterSet.decimalDigits.contains(ch))
                case "isLetter": return .bool(CharacterSet.letters.contains(ch))
                case "isWhitespace": return .bool(CharacterSet.whitespaces.contains(ch))
                case "toUpperCase": return .int(Int32(String(ch).uppercased().unicodeScalars.first?.value ?? 0))
                case "toLowerCase": return .int(Int32(String(ch).lowercased().unicodeScalars.first?.value ?? 0))
                default: break
                }
            }
            runtime.logUnknown("\(cls).\(name)\(proto)")
            return def()
        }

        guard let r = receiver else { return def() }
        let rcls = Descriptor.dotted(r.className)

        // ---------- java.lang.Object / String / StringBuilder ----------
        switch name {
        case "toString":
            if r.className == "Ljava/lang/StringBuilder;" || r.className == "Ljava/lang/StringBuffer;" {
                return str((r.host as? Box<String>)?.value ?? "")
            }
            if r.className == "Ljava/lang/Class;" {
                return str("class " + Descriptor.dotted(r.hostString ?? ""))
            }
            return str(r.javaString)
        case "equals":
            if let other = o(0) {
                if r.hostString != nil || other.hostString != nil {
                    return .bool(r.javaString == other.javaString)
                }
                if let a = r.hostInt, let b = other.hostInt { return .bool(a == b) }
                return .bool(r === other)
            }
            return .bool(false)
        case "hashCode":
            return .int(Int32(truncatingIfNeeded: r.javaString.hashValue))
        case "getClass":
            let c = GuestObject("Ljava/lang/Class;"); c.hostString = r.className
            return .object(c)
        case "getName", "getSimpleName":
            let dotted = Descriptor.dotted(r.hostString ?? r.className)
            return str(name == "getName" ? dotted
                       : String(dotted.split(separator: ".").last ?? ""))
        case "newInstance":
            let obj = runtime.instantiate(r.hostString ?? "Ljava/lang/Object;")
            _ = runtime.callMethod(obj, "<init>", "()V", [])
            return .object(obj)
        case "getMessage", "getLocalizedMessage":
            return r.hostString.map { str($0) } ?? .null
        case "printStackTrace":
            bridge.log(level: "E", tag: rcls, message: r.javaString)
            return .null
        case "intValue", "shortValue", "byteValue":
            return .int(r.hostInt ?? Int32(r.fields["__double"]?.asDouble ?? 0))
        case "longValue":
            return .long(r.fields["__long"]?.asLong ?? Int64(r.hostInt ?? 0))
        case "floatValue":
            return .float(Float(r.fields["__double"]?.asDouble ?? Double(r.hostInt ?? 0)))
        case "doubleValue":
            return .double(r.fields["__double"]?.asDouble ?? Double(r.hostInt ?? 0))
        case "booleanValue":
            return .bool((r.hostInt ?? 0) != 0)
        case "charValue":
            return .int(r.hostInt ?? 0)
        default:
            break
        }

        if r.className == "Ljava/lang/String;" || rcls == "java.lang.CharSequence" {
            let text = r.hostString ?? ""
            switch name {
            case "length": return .int(Int32(text.count))
            case "isEmpty": return .bool(text.isEmpty)
            case "charAt":
                let chars = Array(text)
                let i = Int(n(0))
                return .int(i >= 0 && i < chars.count
                            ? Int32(chars[i].unicodeScalars.first?.value ?? 0) : 0)
            case "concat": return str(text + s(0))
            case "contains": return .bool(text.contains(s(0)))
            case "startsWith": return .bool(text.hasPrefix(s(0)))
            case "endsWith": return .bool(text.hasSuffix(s(0)))
            case "trim": return str(text.trimmingCharacters(in: .whitespacesAndNewlines))
            case "toUpperCase": return str(text.uppercased())
            case "toLowerCase": return str(text.lowercased())
            case "substring":
                let chars = Array(text)
                let from = max(0, min(Int(n(0)), chars.count))
                let to = args.count > 1 ? max(from, min(Int(n(1)), chars.count)) : chars.count
                return str(String(chars[from..<to]))
            case "indexOf":
                if let range = text.range(of: s(0)) {
                    return .int(Int32(text.distance(from: text.startIndex, to: range.lowerBound)))
                }
                return .int(-1)
            case "lastIndexOf":
                if let range = text.range(of: s(0), options: .backwards) {
                    return .int(Int32(text.distance(from: text.startIndex, to: range.lowerBound)))
                }
                return .int(-1)
            case "replace":
                return str(text.replacingOccurrences(of: s(0), with: s(1)))
            case "equalsIgnoreCase": return .bool(text.lowercased() == s(0).lowercased())
            case "compareTo": return .int(text < s(0) ? -1 : (text > s(0) ? 1 : 0))
            case "getBytes": return GuestObject.byteArrayValue([UInt8](text.utf8))
            case "toCharArray":
                return .object(GuestObject.array(component: "C", elements: text.unicodeScalars.map {
                    .int(Int32($0.value))
                }))
            case "split":
                let parts = text.components(separatedBy: s(0))
                return .object(GuestObject.array(component: "Ljava/lang/String;",
                                                 elements: parts.map { GuestObject.stringValue($0) }))
            default: break
            }
        }
        if let box = r.host as? Box<String>,
           r.className.hasSuffix("StringBuilder;") || r.className.hasSuffix("StringBuffer;") {
            switch name {
            case "append", "insert":
                let piece = args.last?.javaString ?? ""
                if name == "append" { box.value += piece }
                else {
                    let i = max(0, min(Int(n(0)), box.value.count))
                    let idx = box.value.index(box.value.startIndex, offsetBy: i)
                    box.value.insert(contentsOf: piece, at: idx)
                }
                return .object(r)
            case "length": return .int(Int32(box.value.count))
            case "charAt":
                let chars = Array(box.value); let i = Int(n(0))
                return .int(i >= 0 && i < chars.count
                            ? Int32(chars[i].unicodeScalars.first?.value ?? 0) : 0)
            case "delete":
                let chars = Array(box.value)
                let from = max(0, min(Int(n(0)), chars.count))
                let to = max(from, min(Int(n(1)), chars.count))
                box.value = String(chars[0..<from]) + String(chars[to...].dropFirst(0))
                if to >= chars.count { box.value = String(chars[0..<from]) }
                return .object(r)
            case "setLength":
                let len = Int(n(0))
                if len < box.value.count { box.value = String(box.value.prefix(len)) }
                return .null
            case "reverse":
                box.value = String(box.value.reversed()); return .object(r)
            default: break
            }
        }

        // ---------- colecciones java.util ----------
        if let box = r.host as? Box<[Value]> {
            switch name {
            case "add":
                if args.count == 2 {
                    let i = max(0, min(Int(n(0)), box.value.count))
                    box.value.insert(args[1], at: i)
                } else if !args.isEmpty {
                    if r.className == "Ljava/util/HashSet;" {
                        if box.value.contains(where: { $0.javaString == args[0].javaString }) {
                            return .bool(false)
                        }
                    }
                    box.value.append(args[0])
                }
                return .bool(true)
            case "get":
                let i = Int(n(0))
                return i >= 0 && i < box.value.count ? box.value[i] : .null
            case "set":
                let i = Int(n(0))
                if i >= 0 && i < box.value.count { box.value[i] = args[1] }
                return .null
            case "size", "length": return .int(Int32(box.value.count))
            case "isEmpty": return .bool(box.value.isEmpty)
            case "remove":
                if args.first?.asObject != nil {
                    let before = box.value.count
                    box.value.removeAll { $0.javaString == args[0].javaString }
                    return .bool(box.value.count != before)
                }
                let i = Int(n(0))
                if i >= 0 && i < box.value.count { return box.value.remove(at: i) }
                return .null
            case "contains":
                return .bool(box.value.contains { $0.javaString == s(0) })
            case "indexOf":
                if let i = box.value.firstIndex(where: { $0.javaString == s(0) }) {
                    return .int(Int32(i))
                }
                return .int(-1)
            case "clear": box.value = []; return .null
            case "iterator":
                let it = GuestObject("Ljava/util/Iterator;")
                let ib = IteratorBox(); ib.items = box.value; it.host = ib
                return .object(it)
            case "toArray":
                return .object(GuestObject.array(component: "Ljava/lang/Object;",
                                                 elements: box.value))
            case "addAll":
                if let other = o(0)?.host as? Box<[Value]> { box.value += other.value }
                return .bool(true)
            default: break
            }
        }
        if let it = r.host as? IteratorBox {
            switch name {
            case "hasNext": return .bool(it.index < it.items.count)
            case "next":
                defer { it.index += 1 }
                return it.index < it.items.count ? it.items[it.index] : .null
            default: break
            }
        }
        if let box = r.host as? Box<[(Value, Value)]> {
            let isBundle = r.className == "Landroid/os/Bundle;"
            switch name {
            case "put", "putString", "putInt", "putBoolean", "putLong", "putFloat",
                 "putDouble", "putCharSequence", "putStringArrayList":
                if args.count >= 2 {
                    let key = args[0].javaString
                    box.value.removeAll { $0.0.javaString == key }
                    box.value.append((args[0], args[1]))
                }
                return isBundle ? .null : .null
            case "get", "getString", "getCharSequence":
                let key = s(0)
                if let pair = box.value.first(where: { $0.0.javaString == key }) {
                    return pair.1
                }
                return args.count > 1 ? args[1] : .null
            case "getInt", "getLong", "getFloat", "getDouble", "getBoolean":
                let key = s(0)
                if let pair = box.value.first(where: { $0.0.javaString == key }) {
                    return pair.1
                }
                return args.count > 1 ? args[1] : def()
            case "containsKey", "contains":
                return .bool(box.value.contains { $0.0.javaString == s(0) })
            case "remove":
                box.value.removeAll { $0.0.javaString == s(0) }
                return .null
            case "size": return .int(Int32(box.value.count))
            case "isEmpty": return .bool(box.value.isEmpty)
            case "clear": box.value = []; return .null
            case "keySet":
                let set = GuestObject("Ljava/util/HashSet;")
                set.host = Box<[Value]>(box.value.map { $0.0 })
                return .object(set)
            case "edit":
                let ed = GuestObject("Landroid/content/SharedPreferences$Editor;")
                ed.host = box
                return .object(ed)
            case "commit": return .bool(true)
            case "apply": return .null
            default: break
            }
        }
        if r.className == "Ljava/util/Random;", let box = r.host as? Box<UInt64> {
            func next() -> UInt64 {
                box.value ^= box.value << 13; box.value ^= box.value >> 7
                box.value ^= box.value << 17
                return box.value
            }
            switch name {
            case "nextInt":
                let bound = Int(n(0))
                return .int(bound > 0 ? Int32(next() % UInt64(bound))
                            : Int32(truncatingIfNeeded: next()))
            case "nextLong": return .long(Int64(bitPattern: next()))
            case "nextDouble": return .double(Double(next() % 1_000_000) / 1_000_000)
            case "nextFloat": return .float(Float(next() % 1_000_000) / 1_000_000)
            case "nextBoolean": return .bool(next() % 2 == 0)
            case "setSeed": box.value = UInt64(bitPattern: args.first?.asLong ?? 1) | 1; return .null
            default: break
            }
        }
        if r.className == "Ljava/util/Date;" {
            switch name {
            case "getTime": return .long(r.fields["__time"]?.asLong ?? 0)
            case "setTime": r.fields["__time"] = .long(args.first?.asLong ?? 0); return .null
            default: break
            }
        }

        // ---------- Intent ----------
        if let box = r.host as? IntentBox {
            switch name {
            case "putExtra":
                if args.count >= 2 { box.extras[s(0)] = args[1] }
                return .object(r)
            case "getStringExtra", "getCharSequenceExtra":
                return box.extras[s(0)] ?? .null
            case "getIntExtra", "getLongExtra", "getBooleanExtra", "getFloatExtra",
                 "getDoubleExtra":
                return box.extras[s(0)] ?? (args.count > 1 ? args[1] : def())
            case "hasExtra": return .bool(box.extras[s(0)] != nil)
            case "setClassName":
                box.componentClass = Descriptor.ofDotted(s(1)); return .object(r)
            case "setClass":
                box.componentClass = o(1)?.hostString; return .object(r)
            case "setComponent":
                box.componentClass = o(0)?.hostString; return .object(r)
            case "setAction": box.action = s(0); return .object(r)
            case "getAction": return box.action.map { str($0) } ?? .null
            case "setData": box.data = s(0); return .object(r)
            case "getData", "getDataString": return box.data.map { str($0) } ?? .null
            case "addCategory", "setFlags", "addFlags": return .object(r)
            case "getExtras":
                let b = GuestObject("Landroid/os/Bundle;")
                b.host = Box<[(Value, Value)]>(box.extras.map { (GuestObject.stringValue($0.key), $0.value) })
                return .object(b)
            default: break
            }
        }
        if r.className == "Landroid/content/ComponentName;" && name == "<init>" {
            r.hostString = Descriptor.ofDotted(s(1)); return .null
        }

        // ---------- Activity / Context ----------
        if runtime.isSubclass(r.className, of: "Landroid/content/Context;") {
            switch name {
            case "setContentView":
                if let v = view(of: o(0)) {
                    runtime.rootView = v
                    bridge.setContentView(v)
                } else {
                    bridge.log(level: "W", tag: "KitKatEmu",
                               message: "setContentView(\(n(0))): layouts de resources.arsc aún no soportados; se muestra un aviso.")
                    let layout = HostView(kind: "LinearLayout"); layout.orientation = 1
                    let label = HostView(kind: "TextView")
                    label.text = "Layout XML (resources.arsc) aún no soportado en esta versión. La app sigue ejecutándose; revisa la consola."
                    layout.children = [label]
                    runtime.rootView = layout
                    bridge.setContentView(layout)
                }
                return .null
            case "getIntent":
                return r.fields["__intent"] ?? .null
            case "setIntent":
                r.fields["__intent"] = args.first ?? .null; return .null
            case "startActivity", "startActivityForResult":
                if let intent = o(0), let box = intent.host as? IntentBox {
                    if let target = box.componentClass,
                       runtime.classes[target] != nil {
                        runtime.launchActivity(className: target, intent: intent)
                    } else if let url = box.data, url.hasPrefix("http") {
                        bridge.openURL(url)
                    } else {
                        bridge.log(level: "W", tag: "KitKatEmu",
                                   message: "startActivity sin destino resoluble (acción=\(box.action ?? "-"), datos=\(box.data ?? "-"))")
                    }
                }
                return .null
            case "finish":
                bridge.log(level: "I", tag: "KitKatEmu", message: "finish() de la Activity")
                return .null
            case "getPackageName":
                return str(runtime.packageName)
            case "getResources":
                return .object(GuestObject("Landroid/content/res/Resources;"))
            case "getAssets":
                return .object(GuestObject("Landroid/content/res/AssetManager;"))
            case "getSystemService":
                let service = args.first?.asObject != nil && o(0)?.className == "Ljava/lang/Class;"
                    ? Descriptor.dotted(o(0)?.hostString ?? "") : s(0)
                return .object(systemService(service))
            case "runOnUiThread":
                if let run = o(0) { _ = runtime.callMethod(run, "run", "()V", []) }
                return .null
            case "getApplicationContext", "getBaseContext", "getApplication":
                return .object(r)
            case "getSharedPreferences":
                let prefs = GuestObject("Landroid/content/SharedPreferences;")
                prefs.host = Box<[(Value, Value)]>([])
                return .object(prefs)
            case "getString":
                bridge.log(level: "W", tag: "KitKatEmu",
                           message: "getString(\(n(0))): resources.arsc aún no soportado")
                return str("")
            case "getLayoutInflater":
                return .object(GuestObject("Landroid/view/LayoutInflater;"))
            case "findViewById":
                if let found = findView(runtime.rootView, id: n(0)),
                   let guest = found.guestObject {
                    return .object(guest)
                }
                return .null
            case "getWindow":
                return .object(GuestObject("Landroid/view/Window;"))
            case "getContentResolver":
                return .object(GuestObject("Landroid/content/ContentResolver;"))
            case "getFilesDir", "getCacheDir":
                let f = GuestObject("Ljava/io/File;"); f.hostString = "/Documents"
                return .object(f)
            case "getPackageManager":
                return .object(GuestObject("Landroid/content/pm/PackageManager;"))
            case "sendBroadcast", "registerReceiver", "unregisterReceiver",
                 "setTitle", "setRequestedOrientation", "startService", "stopService":
                if name == "setTitle" {
                    bridge.log(level: "I", tag: "KitKatEmu", message: "Título: \(s(0))")
                }
                return name == "registerReceiver"
                    ? .object(GuestObject("Landroid/content/Intent;")) : .null
            default:
                break
            }
        }
        if r.className == "Landroid/content/res/Resources;" {
            switch name {
            case "getString": return str("")
            case "getColor", "getDimensionPixelSize", "getInteger": return .int(0)
            case "getDisplayMetrics":
                let m = GuestObject("Landroid/util/DisplayMetrics;")
                m.fields["widthPixels:I"] = .int(1080)
                m.fields["heightPixels:I"] = .int(1920)
                m.fields["density:F"] = .float(2.0)
                return .object(m)
            default: break
            }
        }
        if r.className == "Landroid/view/LayoutInflater;" && name == "inflate" {
            bridge.log(level: "W", tag: "KitKatEmu",
                       message: "LayoutInflater.inflate: layouts XML aún no soportados; vista vacía.")
            let v = GuestObject("Landroid/widget/LinearLayout;")
            prepare(v, runtime: runtime)
            return .object(v)
        }

        // ---------- Vistas y widgets ----------
        if let v = view(of: r) {
            switch name {
            case "setId": v.id = n(0); bridge.requestRender(); return .null
            case "getId": return .int(v.id)
            case "setVisibility": v.visibility = n(0); bridge.requestRender(); return .null
            case "getVisibility": return .int(v.visibility)
            case "setOnClickListener":
                v.onClick = o(0); return .null
            case "setOnCheckedChangeListener":
                r.fields["__checkedListener"] = args.first ?? .null; return .null
            case "setPadding":
                v.padding = n(0); bridge.requestRender(); return .null
            case "setBackgroundColor":
                v.bgColor = n(0); bridge.requestRender(); return .null
            case "setBackgroundResource", "setBackgroundDrawable":
                bridge.log(level: "W", tag: "KitKatEmu", message: "Fondo por recurso no soportado aún")
                return .null
            case "setLayoutParams", "setFocusable", "setClickable", "setLongClickable",
                 "setEnabled", "setAlpha", "setRotation", "setScaleX", "setScaleY",
                 "setTranslationX", "setTranslationY", "setTag", "bringToFront",
                 "requestLayout", "invalidate", "setMinimumHeight", "setMinimumWidth":
                if name == "setTag" { r.fields["__tag"] = args.first ?? .null }
                return .null
            case "getTag": return r.fields["__tag"] ?? .null
            case "isEnabled", "isClickable", "isFocusable": return .bool(true)
            case "requestFocus": return .bool(true)
            case "getContext":
                return r.fields["__context"] ?? runtime.currentActivity.map { .object($0) } ?? .null
            case "post", "postDelayed":
                if let run = o(0) { _ = runtime.callMethod(run, "run", "()V", []) }
                return .bool(true)
            case "setText":
                v.text = s(0); v.editValue = s(0); bridge.requestRender(); return .null
            case "getText":
                return str(v.kind == "EditText" ? v.editValue : v.text)
            case "setHint": v.hint = s(0); bridge.requestRender(); return .null
            case "getHint": return str(v.hint)
            case "setTextSize":
                v.textSize = args.last?.asFloat ?? 14; bridge.requestRender(); return .null
            case "setTextColor": v.textColor = n(0); bridge.requestRender(); return .null
            case "setGravity": v.gravity = n(0); bridge.requestRender(); return .null
            case "getGravity": return .int(v.gravity)
            case "setTypeface", "setInputType", "setSingleLine", "setLines",
                 "setMaxLines", "setEllipsize", "setSelection", "append":
                if name == "append" { v.text += s(0); bridge.requestRender() }
                return .null
            case "setOrientation":
                v.orientation = n(0); bridge.requestRender(); return .null
            case "getOrientation": return .int(v.orientation)
            case "addView":
                if let child = view(of: o(0)) {
                    v.children.append(child); bridge.requestRender()
                }
                return .null
            case "removeView":
                if let child = view(of: o(0)) {
                    v.children.removeAll { $0 === child }; bridge.requestRender()
                }
                return .null
            case "removeAllViews":
                v.children = []; bridge.requestRender(); return .null
            case "getChildCount": return .int(Int32(v.children.count))
            case "getChildAt":
                let i = Int(n(0))
                if i >= 0 && i < v.children.count, let g = v.children[i].guestObject {
                    return .object(g)
                }
                return .null
            case "findViewById":
                if let found = findView(v, id: n(0)), let g = found.guestObject {
                    return .object(g)
                }
                return .null
            case "isChecked": return .bool(v.checked)
            case "setChecked":
                v.checked = n(0) != 0; bridge.requestRender(); return .null
            case "toggle":
                v.checked.toggle(); bridge.requestRender(); return .null
            case "setProgress":
                v.progress = n(0); bridge.requestRender(); return .null
            case "getProgress": return .int(v.progress)
            case "setMax": v.maxProgress = n(0); return .null
            case "getMax": return .int(v.maxProgress)
            case "setIndeterminate", "setSecondaryProgress": return .null
            case "setImageResource", "setImageDrawable", "setImageBitmap", "setImageURI":
                bridge.log(level: "W", tag: "KitKatEmu",
                           message: "ImageView: imagen por recurso/bitmap aún no renderizada")
                return .null
            case "setAdapter", "setOnItemClickListener", "setSelection":
                bridge.log(level: "W", tag: "KitKatEmu", message: "\(name): adaptadores aún no soportados")
                return .null
            case "loadUrl":
                bridge.log(level: "I", tag: "KitKatEmu", message: "WebView.loadUrl(\(s(0))) -> navegador del host")
                if s(0).hasPrefix("http") { bridge.openURL(s(0)) }
                return .null
            case "getHolder":
                return .object(GuestObject("Landroid/view/SurfaceHolder;"))
            case "performClick":
                runtime.dispatchClick(view: v); return .bool(true)
            default:
                break
            }
        }

        // ---------- Toast / AlertDialog ----------
        if let box = r.host as? ToastBox {
            switch name {
            case "show":
                bridge.toast(box.text, long: box.duration == 1); return .null
            case "setText": box.text = s(0); return .null
            case "cancel": return .null
            default: break
            }
        }
        if let box = r.host as? DialogBox {
            switch name {
            case "setTitle": box.title = s(0); return .object(r)
            case "setMessage": box.message = s(0); return .object(r)
            case "setPositiveButton":
                box.positiveTitle = s(0); box.positiveListener = o(1); return .object(r)
            case "setNegativeButton", "setNeutralButton":
                box.negativeTitle = s(0); return .object(r)
            case "setCancelable", "setIcon", "setView": return .object(r)
            case "create":
                let d = GuestObject("Landroid/app/AlertDialog;"); d.host = box
                return .object(d)
            case "show":
                let listener = box.positiveListener
                bridge.presentAlert(title: box.title, message: box.message,
                                    positiveTitle: box.positiveTitle ?? "Aceptar") {
                    if let listener = listener {
                        let dialog = GuestObject("Landroid/app/AlertDialog;")
                        _ = runtime.callMethod(listener, "onClick",
                            "(Landroid/content/DialogInterface;I)V",
                            [.object(dialog), .int(-1)])
                    }
                }
                return r.className.hasSuffix("Builder;") ? .object(r) : .null
            case "dismiss", "cancel": return .null
            default: break
            }
        }

        // ---------- Handler / Thread / Runnable ----------
        switch name {
        case "post", "postDelayed", "postAtFrontOfQueue":
            if let run = o(0) {
                if name == "postDelayed", let delay = args.last?.asLong, delay > 0 {
                    DispatchQueue.global().asyncAfter(deadline: .now() + Double(min(delay, 60_000)) / 1000) {
                        _ = runtime.callMethod(run, "run", "()V", [])
                    }
                } else {
                    _ = runtime.callMethod(run, "run", "()V", [])
                }
            }
            return .bool(true)
        case "sendMessage", "sendEmptyMessage", "sendEmptyMessageDelayed",
             "removeCallbacks", "removeMessages":
            return .bool(true)
        case "start":
            if r.className == "Ljava/lang/Thread;" {
                let target = r.fields["__runnable"]?.asObject ?? r
                DispatchQueue.global().async {
                    _ = runtime.callMethod(target, "run", "()V", [])
                }
                return .null
            }
        case "run":
            return .null
        case "join", "interrupt", "setPriority", "setName":
            return .null
        case "isAlive": return .bool(false)
        case "getLooper":
            return .object(GuestObject("Landroid/os/Looper;"))
        default:
            break
        }

        // ---------- System.out / PrintStream ----------
        if r.className == "Ljava/io/PrintStream;" {
            switch name {
            case "println", "print":
                bridge.log(level: r.hostString == "err" ? "E" : "I",
                           tag: "System.\(r.hostString ?? "out")",
                           message: args.first?.javaString ?? "")
                return .null
            case "printf", "format":
                bridge.log(level: "I", tag: "System.out", message: formatString(s(0), args: args))
                return .object(r)
            default: break
            }
        }

        // ---------- Red del host: ConnectivityManager / WifiManager / URL ----------
        switch (rcls, name) {
        case ("android.net.ConnectivityManager", "getActiveNetworkInfo"),
             ("android.net.ConnectivityManager", "getNetworkInfo"):
            return .object(GuestObject("Landroid/net/NetworkInfo;"))
        case ("android.net.NetworkInfo", "isConnected"),
             ("android.net.NetworkInfo", "isAvailable"),
             ("android.net.NetworkInfo", "isConnectedOrConnecting"):
            return .bool(bridge.isNetworkConnected())
        case ("android.net.NetworkInfo", "getType"):
            return .int(1) // TYPE_WIFI
        case ("android.net.NetworkInfo", "getTypeName"):
            return str("WIFI")
        case ("android.net.wifi.WifiManager", "getConnectionInfo"):
            return .object(GuestObject("Landroid/net/wifi/WifiInfo;"))
        case ("android.net.wifi.WifiManager", "isWifiEnabled"):
            return .bool(bridge.isNetworkConnected())
        case ("android.net.wifi.WifiInfo", "getSSID"):
            // iOS no expone el SSID sin entitlement especial: etiqueta honesta.
            return str("\"Red del host (SSID no expuesto por iOS)\"")
        case ("android.net.wifi.WifiInfo", "getRssi"):
            return .int(bridge.isNetworkConnected() ? -50 : -127)
        case ("android.net.wifi.WifiInfo", "getLinkSpeed"):
            return .int(72)
        case ("android.net.wifi.WifiInfo", "getIpAddress"):
            return .int(0)
        case ("android.net.wifi.WifiInfo", "getMacAddress"):
            return str("02:00:00:00:00:00")
        default:
            break
        }
        if r.className == "Ljava/net/URL;" {
            switch name {
            case "openConnection":
                let conn = GuestObject("Ljava/net/HttpURLConnection;")
                conn.host = ConnBox(url: r.hostString ?? "")
                return .object(conn)
            case "openStream":
                let (_, data) = bridge.fetchSync(url: r.hostString ?? "", method: "GET")
                let stream = GuestObject("Ljava/io/InputStream;")
                stream.host = StreamBox(data)
                return .object(stream)
            case "getHost":
                return str(URL(string: r.hostString ?? "")?.host ?? "")
            case "getProtocol":
                return str(URL(string: r.hostString ?? "")?.scheme ?? "")
            case "getPath":
                return str(URL(string: r.hostString ?? "")?.path ?? "")
            case "getPort":
                return .int(Int32(URL(string: r.hostString ?? "")?.port ?? -1))
            default: break
            }
        }
        if let box = r.host as? ConnBox {
            func fetch() {
                if !box.fetched {
                    let (status, data) = bridge.fetchSync(url: box.url, method: box.method)
                    box.status = status; box.data = data; box.fetched = true
                }
            }
            switch name {
            case "setRequestMethod": box.method = s(0); return .null
            case "setConnectTimeout", "setReadTimeout", "setRequestProperty",
                 "addRequestProperty", "setDoInput", "setDoOutput", "setUseCaches",
                 "setInstanceFollowRedirects":
                return .null
            case "connect": fetch(); return .null
            case "getResponseCode": fetch(); return .int(Int32(box.status))
            case "getResponseMessage": fetch(); return str(box.status == 200 ? "OK" : "")
            case "getContentLength": fetch(); return .int(Int32(box.data.count))
            case "getContentType": return str("text/html; charset=utf-8")
            case "getInputStream", "getErrorStream":
                fetch()
                let stream = GuestObject("Ljava/io/InputStream;")
                stream.host = StreamBox(box.data)
                return .object(stream)
            case "disconnect": return .null
            case "getURL":
                let u = GuestObject("Ljava/net/URL;"); u.hostString = box.url
                return .object(u)
            default: break
            }
        }
        if let box = r.host as? StreamBox {
            switch name {
            case "read":
                if args.isEmpty {
                    if box.pos < box.data.count {
                        defer { box.pos += 1 }
                        return .int(Int32(box.data[box.pos]))
                    }
                    return .int(-1)
                }
                guard let arr = o(0) else { return .int(-1) }
                let off = args.count > 1 ? Int(n(1)) : 0
                let len = args.count > 2 ? Int(n(2)) : (arr.arrayElements?.count ?? 0)
                let available = box.data.count - box.pos
                if available <= 0 { return .int(-1) }
                let count = min(len, available)
                if arr.byteArray == nil {
                    arr.byteArray = [UInt8](repeating: 0, count: arr.arrayElements?.count ?? count)
                }
                if arr.arrayElements == nil {
                    arr.arrayElements = [Value](repeating: .int(0), count: arr.byteArray!.count)
                }
                for i in 0..<count {
                    let byte = box.data[box.pos + i]
                    if off + i < arr.byteArray!.count { arr.byteArray![off + i] = byte }
                    if off + i < arr.arrayElements!.count {
                        arr.arrayElements![off + i] = .int(Int32(Int8(bitPattern: byte)))
                    }
                }
                box.pos += count
                return .int(Int32(count))
            case "readLine":
                if box.pos >= box.data.count { return .null }
                let rest = box.data[box.pos...]
                if let nl = rest.firstIndex(of: 0x0A) {
                    let line = Data(box.data[box.pos..<nl])
                    box.pos = nl + 1
                    return str(String(data: line, encoding: .utf8) ?? "")
                }
                box.pos = box.data.count
                return str(String(data: rest, encoding: .utf8) ?? "")
            case "available":
                return .int(Int32(max(0, box.data.count - box.pos)))
            case "close", "reset":
                if name == "reset" { box.pos = 0 }
                return .null
            case "skip":
                let count = min(Int(args.first?.asLong ?? 0), box.data.count - box.pos)
                box.pos += max(0, count)
                return .long(Int64(max(0, count)))
            default: break
            }
        }
        if let box = r.host as? Box<Data> {
            switch name {
            case "write":
                if let bytes = o(0)?.byteArray { box.value.append(Data(bytes)) }
                else if !args.isEmpty { box.value.append(UInt8(truncatingIfNeeded: n(0))) }
                return .null
            case "toByteArray":
                return GuestObject.byteArrayValue([UInt8](box.value))
            case "size": return .int(Int32(box.value.count))
            case "reset": box.value = Data(); return .null
            case "close", "flush": return .null
            default: break
            }
        }

        // ---------- Cámara del host ----------
        if r.className == "Landroid/hardware/Camera;" {
            switch name {
            case "setPreviewDisplay", "setPreviewTexture", "setDisplayOrientation",
                 "setParameters", "autoFocus", "cancelAutoFocus", "lock", "unlock",
                 "reconnect":
                return .null
            case "startPreview":
                bridge.cameraStartPreview(); return .null
            case "stopPreview":
                bridge.cameraStopPreview(); return .null
            case "release":
                bridge.cameraStopPreview(); return .null
            case "takePicture":
                let callback = args.last?.asObject
                let camera = r
                bridge.cameraTakePicture { data in
                    if let callback = callback {
                        let bytes = GuestObject.byteArrayValue([UInt8](data ?? Data()))
                        _ = runtime.callMethod(callback, "onPictureTaken",
                            "([BLandroid/hardware/Camera;)V", [bytes, .object(camera)])
                    }
                }
                return .null
            case "getParameters":
                return .object(GuestObject("Landroid/hardware/Camera$Parameters;"))
            default: break
            }
        }
        if r.className == "Landroid/hardware/Camera$Parameters;" {
            switch name {
            case "setPreviewSize", "setPictureSize", "setFlashMode", "setFocusMode",
                 "setJpegQuality":
                return .null
            case "getPreviewSize", "getPictureSize":
                let size = GuestObject("Landroid/hardware/Camera$Size;")
                size.fields["width:I"] = .int(1920); size.fields["height:I"] = .int(1080)
                return .object(size)
            default: break
            }
        }

        // ---------- Micrófono del host ----------
        if let box = r.host as? RecorderBox {
            switch name {
            case "setAudioSource", "setOutputFormat", "setAudioEncoder",
                 "setAudioSamplingRate", "setAudioChannels", "setAudioEncodingBitRate",
                 "setVideoSource", "setPreviewDisplay", "setMaxDuration":
                return .null
            case "setOutputFile":
                let path = s(0)
                box.file = (path as NSString).lastPathComponent
                if box.file.isEmpty { box.file = "grabacion.m4a" }
                return .null
            case "prepare":
                return .null
            case "start":
                box.recording = bridge.micStart(fileName: box.file)
                bridge.log(level: "I", tag: "KitKatEmu",
                           message: "MediaRecorder.start -> micrófono del host (\(box.file))")
                if r.className == "Landroid/media/AudioRecord;" {
                    bridge.log(level: "W", tag: "KitKatEmu",
                               message: "AudioRecord: por ahora read() devuelve silencio (MediaRecorder sí graba de verdad).")
                    box.recording = true
                }
                return .null
            case "startRecording":
                bridge.log(level: "W", tag: "KitKatEmu",
                           message: "AudioRecord: por ahora read() devuelve silencio.")
                box.recording = true
                return .null
            case "stop":
                if r.className == "Landroid/media/MediaRecorder;" {
                    bridge.micStop()
                    bridge.log(level: "I", tag: "KitKatEmu",
                               message: "MediaRecorder.stop -> micrófono del host detenido")
                }
                box.recording = false
                return .null
            case "release", "reset":
                if box.recording && r.className == "Landroid/media/MediaRecorder;" {
                    bridge.micStop()
                }
                box.recording = false
                return .null
            case "getMaxAmplitude":
                return .int(bridge.micAmplitude())
            case "read":
                // AudioRecord.read: silencio del tamaño pedido, registrado arriba.
                if let arr = o(0) {
                    let len = args.count > 2 ? Int(n(2)) : (arr.arrayElements?.count ?? 0)
                    if arr.byteArray != nil {
                        for i in 0..<min(len, arr.byteArray!.count) { arr.byteArray![i] = 0 }
                    }
                    return .int(Int32(len))
                }
                return .int(0)
            case "getState", "getRecordingState":
                return .int(box.recording ? 3 : 1)
            default: break
            }
        }
        if r.className == "Landroid/media/AudioManager;" {
            switch name {
            case "getStreamVolume", "getStreamMaxVolume": return .int(7)
            case "setStreamVolume", "adjustStreamVolume", "setMode": return .null
            case "isMusicActive": return .bool(false)
            default: break
            }
        }

        // ---------- File / Uri / JSON ----------
        if r.className == "Ljava/io/File;" {
            switch name {
            case "getAbsolutePath", "getPath": return str(r.hostString ?? "")
            case "getName":
                return str(((r.hostString ?? "") as NSString).lastPathComponent)
            case "exists", "isFile": return .bool(false)
            case "isDirectory": return .bool(true)
            case "mkdirs", "mkdir", "createNewFile", "delete": return .bool(true)
            case "length": return .long(0)
            default: break
            }
        }
        if r.className == "Landroid/net/Uri;" {
            switch name {
            case "toString": return str(r.hostString ?? "")
            case "getScheme": return str(URL(string: r.hostString ?? "")?.scheme ?? "")
            case "getHost": return str(URL(string: r.hostString ?? "")?.host ?? "")
            default: break
            }
        }
        if r.className == "Lorg/json/JSONObject;",
           let box = r.host as? Box<[(Value, Value)]> {
            switch name {
            case "getString", "optString":
                let v = box.value.first { $0.0.javaString == s(0) }?.1
                return v.map { str($0.javaString) } ?? str(args.count > 1 ? s(1) : "")
            case "getInt", "optInt", "getLong", "optLong":
                let v = box.value.first { $0.0.javaString == s(0) }?.1
                return v.map { .int($0.asInt) } ?? .int(args.count > 1 ? n(1) : 0)
            case "getDouble", "optDouble":
                let v = box.value.first { $0.0.javaString == s(0) }?.1
                return .double(v?.asDouble ?? 0)
            case "getBoolean", "optBoolean":
                let v = box.value.first { $0.0.javaString == s(0) }?.1
                return .bool(v?.truthy ?? false)
            case "has": return .bool(box.value.contains { $0.0.javaString == s(0) })
            case "length": return .int(Int32(box.value.count))
            case "put":
                if args.count >= 2 {
                    box.value.removeAll { $0.0.javaString == s(0) }
                    box.value.append((args[0], args[1]))
                }
                return .object(r)
            default: break
            }
        }
        if r.className == "Lorg/json/JSONArray;", let box = r.host as? Box<[Value]> {
            switch name {
            case "length": return .int(Int32(box.value.count))
            case "get", "getString", "optString":
                let i = Int(n(0))
                if i >= 0 && i < box.value.count {
                    return name == "get" ? box.value[i] : str(box.value[i].javaString)
                }
                return name == "get" ? .null : str("")
            case "getInt", "optInt":
                let i = Int(n(0))
                return .int(i >= 0 && i < box.value.count ? box.value[i].asInt : 0)
            case "put":
                box.value.append(args.last ?? .null); return .object(r)
            default: break
            }
        }

        runtime.logUnknown("\(cls).\(name)\(proto)")
        return def()
    }

    // MARK: Ayudantes
    static func findView(_ root: HostView?, id: Int32) -> HostView? {
        guard let root = root else { return nil }
        if root.id == id { return root }
        for child in root.children {
            if let found = findView(child, id: id) { return found }
        }
        return nil
    }

    static func systemService(_ name: String) -> GuestObject {
        switch name {
        case "connectivity": return GuestObject("Landroid/net/ConnectivityManager;")
        case "wifi": return GuestObject("Landroid/net/wifi/WifiManager;")
        case "audio": return GuestObject("Landroid/media/AudioManager;")
        case "layout_inflater": return GuestObject("Landroid/view/LayoutInflater;")
        case "sensor": return GuestObject("Landroid/hardware/SensorManager;")
        case "power": return GuestObject("Landroid/os/PowerManager;")
        case "notification": return GuestObject("Landroid/app/NotificationManager;")
        case "input_method": return GuestObject("Landroid/view/inputmethod/InputMethodManager;")
        case "clipboard": return GuestObject("Landroid/content/ClipboardManager;")
        case "vibrator": return GuestObject("Landroid/os/Vibrator;")
        default:
            if name.contains("ConnectivityManager") {
                return GuestObject("Landroid/net/ConnectivityManager;")
            }
            if name.contains("WifiManager") {
                return GuestObject("Landroid/net/wifi/WifiManager;")
            }
            return GuestObject("Ljava/lang/Object;")
        }
    }

    static func parseColor(_ text: String) -> Int32 {
        let named: [String: UInt32] = ["black": 0xFF000000, "white": 0xFFFFFFFF,
            "red": 0xFFFF0000, "green": 0xFF008000, "blue": 0xFF0000FF,
            "yellow": 0xFFFFFF00, "cyan": 0xFF00FFFF, "magenta": 0xFFFF00FF,
            "gray": 0xFF888888, "transparent": 0]
        if let v = named[text.lowercased()] { return Int32(bitPattern: v) }
        var hex = text
        if hex.hasPrefix("#") { hex = String(hex.dropFirst()) }
        if hex.count == 6 { hex = "FF" + hex }
        return Int32(bitPattern: UInt32(hex, radix: 16) ?? 0xFF000000)
    }

    static func formatString(_ format: String, args: [Value]) -> String {
        // %s/%d/%f/%% básicos; los varargs llegan como Object[] en el último arg.
        var values: [Value] = []
        if args.count > 1 {
            if let els = args[1].asObject?.arrayElements { values = els }
            else { values = Array(args.dropFirst()) }
        }
        var out = ""
        var idx = 0
        var chars = Array(format)
        var i = 0
        while i < chars.count {
            if chars[i] == "%" && i + 1 < chars.count {
                let spec = chars[i + 1]
                if spec == "%" { out.append("%"); i += 2; continue }
                if "sdf".contains(spec) {
                    let v = idx < values.count ? values[idx] : Value.null
                    idx += 1
                    out += spec == "f" ? String(format: "%.2f", v.asDouble) : v.javaString
                    i += 2
                    continue
                }
            }
            out.append(chars[i]); i += 1
        }
        chars = []
        return out
    }

    static func math(_ name: String, _ args: [Value]) -> Value {
        let x = args.first?.asDouble ?? 0
        let y = args.count > 1 ? args[1].asDouble : 0
        switch name {
        case "abs":
            if let first = args.first {
                switch first {
                case .long: return .long(first.asLong == Int64.min ? Int64.min : abs(first.asLong))
                case .float: return .float(abs(first.asFloat))
                case .double: return .double(abs(first.asDouble))
                default: return .int(first.asInt == Int32.min ? Int32.min : abs(first.asInt))
                }
            }
            return .int(0)
        case "min", "max":
            if let first = args.first, case .long = first {
                return .long(name == "min" ? min(first.asLong, args[1].asLong)
                             : max(first.asLong, args[1].asLong))
            }
            if let first = args.first, case .double = first {
                return .double(name == "min" ? min(x, y) : max(x, y))
            }
            if let first = args.first, case .float = first {
                return .float(name == "min" ? min(first.asFloat, args[1].asFloat)
                              : max(first.asFloat, args[1].asFloat))
            }
            return .int(name == "min" ? min(args[0].asInt, args[1].asInt)
                        : max(args[0].asInt, args[1].asInt))
        case "random": return .double(Double.random(in: 0..<1))
        case "sqrt": return .double(x.squareRoot())
        case "pow": return .double(pow(x, y))
        case "floor": return .double(x.rounded(.down))
        case "ceil": return .double(x.rounded(.up))
        case "round":
            if let first = args.first, case .float = first {
                return .int(Int32(first.asFloat.rounded()))
            }
            return .long(Int64(x.rounded()))
        case "sin": return .double(sin(x))
        case "cos": return .double(cos(x))
        case "tan": return .double(tan(x))
        case "log": return .double(log(x))
        case "exp": return .double(exp(x))
        default: return .double(0)
        }
    }

    static func jsonValue(_ any: Any) -> Value {
        switch any {
        case let s as String: return GuestObject.stringValue(s)
        case let n as NSNumber: return .double(n.doubleValue)
        case let b as Bool: return .bool(b)
        case let dict as [String: Any]:
            let o = GuestObject("Lorg/json/JSONObject;")
            o.host = Box<[(Value, Value)]>(dict.map { (GuestObject.stringValue($0.key), jsonValue($0.value)) })
            return .object(o)
        case let arr as [Any]:
            let o = GuestObject("Lorg/json/JSONArray;")
            o.host = Box<[Value]>(arr.map { jsonValue($0) })
            return .object(o)
        default: return .null
        }
    }
    static func parseJSONObject(_ text: String) -> [(Value, Value)] {
        guard let data = text.data(using: .utf8),
              let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return [] }
        return dict.map { (GuestObject.stringValue($0.key), jsonValue($0.value)) }
    }
    static func parseJSONArray(_ text: String) -> [Value] {
        guard let data = text.data(using: .utf8),
              let arr = (try? JSONSerialization.jsonObject(with: data)) as? [Any]
        else { return [] }
        return arr.map { jsonValue($0) }
    }
}
