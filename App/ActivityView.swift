import SwiftUI

// MARK: - Pantalla de una actividad guest
//
// Renderiza el árbol HostView que construye la app Android con vistas
// SwiftUI equivalentes. Vive dentro del shell KitKat (la barra de
// estado y la de navegación siguen visibles) y el código guest
// (onClick, onBackPressed, etc.) siempre se ejecuta en una cola de
// fondo, nunca en la principal.

/// Entrega el botón Atrás a la actividad guest si implementa
/// onBackPressed(). Devuelve true si el guest consumió el evento
/// (nos quedamos en la app); false si hay que salir al launcher.
func guestHandleBack(session: LaunchSession) -> Bool {
    let runtime = session.runtime
    guard let activity = runtime.currentActivity,
          runtime.hasMethod(className: activity.className,
                            name: "onBackPressed", proto: "()V") else {
        return false
    }
    DispatchQueue.global(qos: .userInitiated).async {
        _ = runtime.callMethod(activity, "onBackPressed", "()V", [])
    }
    return true
}

struct ActivityView: View {
    let session: LaunchSession
    /// Salida al launcher pedida por el shell (Inicio, Atrás sin
    /// onBackPressed o botón de cierre). Sin shell, se descarta la vista.
    var onExit: (() -> Void)?
    @ObservedObject var bridge: HostBridgeImpl
    @Environment(\.presentationMode) private var presentationMode
    @State private var showConsole = false

    init(session: LaunchSession, onExit: (() -> Void)? = nil) {
        self.session = session
        self.onExit = onExit
        self.bridge = session.bridge
    }

    private func exitToLauncher() {
        if let onExit = onExit {
            onExit()
        } else {
            presentationMode.wrappedValue.dismiss()
        }
    }

    var body: some View {
        ZStack {
            KitKatTheme.background
                .edgesIgnoringSafeArea(.all)

            VStack(spacing: 0) {
                topBar
                Divider()
                content
                if showConsole {
                    Divider()
                    consoleDrawer
                }
            }

            if bridge.cameraActive {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        CameraPreviewView(session: bridge.captureSession)
                            .frame(width: 150, height: 200)
                            .cornerRadius(12)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(KitKatTheme.accent, lineWidth: 2)
                            )
                            .padding()
                    }
                }
            }

            if let toast = bridge.toastMessage {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.subheadline)
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.85))
                        .cornerRadius(20)
                        .padding(.bottom, 36)
                }
                .transition(.opacity)
            }
        }
        .alert(isPresented: $bridge.alertPresented) {
            Alert(title: Text(bridge.alertTitle),
                  message: Text(bridge.alertMessage),
                  dismissButton: .default(Text(bridge.alertPositiveTitle)) {
                      bridge.handleAlertPositive()
                  })
        }
        .onDisappear {
            bridge.cameraStopPreview()
            bridge.micStop()
        }
    }

    // MARK: Barra superior

    private var topBar: some View {
        HStack(spacing: 14) {
            Button(action: handleBack) {
                Image(systemName: "chevron.left")
                    .font(.headline)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(session.title)
                    .font(.headline)
                    .lineLimit(1)
                Text("Android 4.4.4 · API 19 · sin JIT")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button(action: { showConsole.toggle() }) {
                Image(systemName: showConsole ? "terminal.fill" : "terminal")
            }
            Button(action: exitToLauncher) {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
            }
        }
        .foregroundColor(KitKatTheme.accent)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(KitKatTheme.card)
    }

    /// Botón atrás: si la actividad guest implementa onBackPressed(),
    /// se le entrega el evento y nos quedamos; si no, salimos.
    private func handleBack() {
        if !guestHandleBack(session: session) {
            exitToLauncher()
        }
    }

    // MARK: Contenido guest

    private var content: some View {
        Group {
            if let root = bridge.rootView {
                ScrollView {
                    HostViewRenderer(view: root, runtime: session.runtime)
                        .padding(12)
                        .frame(maxWidth: .infinity,
                               alignment: .topLeading)
                }
                // Reconstruye el árbol cuando el guest pide repintar.
                .id(bridge.renderVersion)
            } else {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Cargando actividad…")
                        .foregroundColor(.secondary)
                    Text("Si la app usa layouts XML (resources.arsc), "
                         + "revisa la consola: setContentView(int) no está soportado todavía.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Consola (logcat)

    private var consoleDrawer: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Consola")
                    .font(.caption)
                    .fontWeight(.bold)
                    .foregroundColor(KitKatTheme.accent)
                Spacer()
                Text("\(bridge.logs.count) líneas")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.black.opacity(0.6))

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(bridge.logs.enumerated()), id: \.offset) { index, line in
                            Text(line)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(color(forLogLine: line))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(index)
                        }
                    }
                    .padding(8)
                }
                .onChange(of: bridge.logs.count) { _ in
                    if let last = bridge.logs.indices.last {
                        proxy.scrollTo(last, anchor: .bottom)
                    }
                }
            }
        }
        .frame(height: 220)
        .background(Color.black.opacity(0.85))
    }

    private func color(forLogLine line: String) -> Color {
        if line.hasPrefix("E/") { return Color(red: 1.0, green: 0.45, blue: 0.4) }
        if line.hasPrefix("W/") { return Color(red: 1.0, green: 0.8, blue: 0.35) }
        return Color(white: 0.85)
    }
}

// MARK: - Renderizador recursivo de HostView

struct HostViewRenderer: View {
    let view: HostView
    let runtime: KitKatRuntime

    var body: some View {
        AnyView(render(view))
    }

    private func dispatchClick(_ target: HostView) {
        let runtime = self.runtime
        DispatchQueue.global(qos: .userInitiated).async {
            runtime.dispatchClick(view: target)
        }
    }

    @ViewBuilder
    private func render(_ view: HostView) -> some View {
        if view.visibility == 8 {
            // GONE: no ocupa espacio.
            EmptyView()
        } else {
            decorated(view)
                .opacity(view.visibility == 4 ? 0 : 1)
        }
    }

    @ViewBuilder
    private func decorated(_ view: HostView) -> some View {
        let base = baseView(view)
        if let bg = view.bgColor {
            base
                .padding(CGFloat(max(0, view.padding)))
                .background(HostViewRenderer.color(argb: bg))
                .cornerRadius(4)
        } else if view.padding > 0 {
            base.padding(CGFloat(view.padding))
        } else {
            base
        }
    }

    @ViewBuilder
    private func baseView(_ view: HostView) -> some View {
        switch view.kind {
        case "LinearLayout":
            if view.orientation == 1 {
                VStack(alignment: horizontalAlignment(view.gravity),
                       spacing: 8) {
                    ForEach(Array(view.children.enumerated()),
                            id: \.offset) { _, child in
                        HostViewRenderer(view: child, runtime: runtime)
                    }
                }
                .frame(maxWidth: .infinity,
                       alignment: frameAlignment(view.gravity))
            } else {
                HStack(alignment: verticalAlignment(view.gravity),
                       spacing: 8) {
                    ForEach(Array(view.children.enumerated()),
                            id: \.offset) { _, child in
                        HostViewRenderer(view: child, runtime: runtime)
                    }
                }
                .frame(maxWidth: .infinity,
                       alignment: frameAlignment(view.gravity))
            }

        case "FrameLayout", "RelativeLayout":
            ZStack(alignment: frameAlignment(view.gravity)) {
                ForEach(Array(view.children.enumerated()),
                        id: \.offset) { _, child in
                    HostViewRenderer(view: child, runtime: runtime)
                }
            }
            .frame(maxWidth: .infinity,
                   alignment: frameAlignment(view.gravity))

        case "ScrollView", "HorizontalScrollView":
            ScrollView(view.kind == "HorizontalScrollView"
                       ? .horizontal : .vertical) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(view.children.enumerated()),
                            id: \.offset) { _, child in
                        HostViewRenderer(view: child, runtime: runtime)
                    }
                }
            }

        case "TextView":
            Text(view.text)
                .font(.system(size: CGFloat(max(8, view.textSize))))
                .foregroundColor(textColor(view))
                .multilineTextAlignment(textAlignment(view.gravity))
                .frame(maxWidth: .infinity,
                       alignment: frameAlignment(view.gravity))

        case "Button":
            Button(action: { dispatchClick(view) }) {
                Text(view.text.isEmpty ? "Botón" : view.text)
                    .font(.system(size: CGFloat(max(8, view.textSize))))
                    .foregroundColor(view.textColor != nil
                                     ? textColor(view) : .white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity)
                    .background(view.bgColor != nil
                                ? HostViewRenderer.color(argb: view.bgColor!)
                                : KitKatTheme.accent)
                    .cornerRadius(6)
            }

        case "EditText":
            HostEditText(view: view)

        case "CheckBox", "Switch", "ToggleButton", "RadioButton":
            Toggle(isOn: Binding(
                get: { view.checked },
                set: { newValue in
                    view.checked = newValue
                    dispatchClick(view)
                }
            )) {
                Text(view.text)
                    .font(.system(size: CGFloat(max(8, view.textSize))))
                    .foregroundColor(textColor(view))
            }
            .accentColor(KitKatTheme.accent)

        case "ProgressBar":
            VStack(alignment: .leading, spacing: 4) {
                if !view.text.isEmpty {
                    Text(view.text)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                ProgressView(value: Double(max(0, view.progress)),
                             total: Double(max(1, view.maxProgress)))
                    .accentColor(KitKatTheme.accent)
            }

        case "ImageView":
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(KitKatTheme.card)
                    .frame(height: 140)
                VStack(spacing: 6) {
                    Image(systemName: "photo")
                        .font(.title)
                        .foregroundColor(KitKatTheme.accent)
                    Text(view.text.isEmpty ? "ImageView" : view.text)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }

        case "SurfaceView", "TextureView", "GLSurfaceView", "VideoView":
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.black)
                    .frame(height: 200)
                VStack(spacing: 6) {
                    Image(systemName: "video")
                        .font(.title)
                        .foregroundColor(KitKatTheme.accent)
                    Text(view.text.isEmpty
                         ? "\(view.kind) (la vista previa de cámara aparece abajo a la derecha)"
                         : view.text)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)
                }
            }

        default:
            if view.children.isEmpty {
                Text(view.text.isEmpty ? view.kind : view.text)
                    .font(.system(size: CGFloat(max(8, view.textSize))))
                    .foregroundColor(textColor(view))
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(view.children.enumerated()),
                            id: \.offset) { _, child in
                        HostViewRenderer(view: child, runtime: runtime)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: Ayudas de estilo

    private func textColor(_ view: HostView) -> Color {
        if let argb = view.textColor {
            return HostViewRenderer.color(argb: argb)
        }
        return .primary
    }

    static func color(argb: Int32) -> Color {
        let value = UInt32(bitPattern: argb)
        let alpha = Double((value >> 24) & 0xFF) / 255.0
        let red = Double((value >> 16) & 0xFF) / 255.0
        let green = Double((value >> 8) & 0xFF) / 255.0
        let blue = Double(value & 0xFF) / 255.0
        // En Android, un alfa 0 suele significar "sin especificar":
        // lo tratamos como opaco para que el color se vea.
        return Color(red: red, green: green, blue: blue,
                     opacity: alpha == 0 ? 1.0 : alpha)
    }

    // Gravity de Android (aproximado):
    // 1 CENTER_HORIZONTAL, 3 LEFT, 5 RIGHT, 16 CENTER_VERTICAL,
    // 17 CENTER, 48 TOP, 80 BOTTOM.
    private func horizontalAlignment(_ gravity: Int32) -> HorizontalAlignment {
        if gravity & 0x07 == 5 { return .trailing }
        if gravity & 0x07 == 1 || gravity == 17 { return .center }
        return .leading
    }

    private func verticalAlignment(_ gravity: Int32) -> VerticalAlignment {
        if gravity & 0x70 == 80 { return .bottom }
        if gravity & 0x70 == 16 || gravity == 17 { return .center }
        return .top
    }

    private func frameAlignment(_ gravity: Int32) -> Alignment {
        let horizontal: HorizontalAlignment = horizontalAlignment(gravity)
        let vertical: VerticalAlignment = verticalAlignment(gravity)
        switch (horizontal, vertical) {
        case (.center, .center): return .center
        case (.trailing, .center): return .trailing
        case (.leading, .center): return .leading
        case (.center, .bottom): return .bottom
        case (.trailing, .bottom): return .bottomTrailing
        case (.leading, .bottom): return .bottomLeading
        case (.center, .top): return .top
        case (.trailing, .top): return .topTrailing
        default: return .topLeading
        }
    }

    private func textAlignment(_ gravity: Int32) -> TextAlignment {
        if gravity & 0x07 == 5 { return .trailing }
        if gravity & 0x07 == 1 || gravity == 17 { return .center }
        return .leading
    }
}

// MARK: - EditText con estado local sincronizado

private struct HostEditText: View {
    let view: HostView
    @State private var text: String

    init(view: HostView) {
        self.view = view
        self._text = State(initialValue: view.editValue)
    }

    var body: some View {
        TextField(view.hint.isEmpty ? "Escribe aquí" : view.hint,
                  text: $text)
            .font(.system(size: CGFloat(max(8, view.textSize))))
            .textFieldStyle(RoundedBorderTextFieldStyle())
            .autocapitalization(.none)
            .disableAutocorrection(true)
            .onChange(of: text) { newValue in
                view.editValue = newValue
            }
    }
}
