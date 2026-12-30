import SwiftUI
import UIKit
import AVFoundation

// MARK: - Apps del sistema (nativas, con función real)
//
// Ajustes, Cámara, Grabadora, Navegador, Consola y Archivos son apps
// SwiftUI del shell que reutilizan el puente host (HostBridgeImpl):
// la misma cámara, micrófono y red reales que usan las apps guest.
// «Instalar APK» no es una pantalla: abre el selector de documentos.

struct SystemAppView: View {
    @ObservedObject var model: ShellViewModel
    let app: SystemAppID

    var body: some View {
        Group {
            switch app {
            case .ajustes:
                AjustesView(model: model)
            case .camara:
                CamaraView(model: model)
            case .grabadora:
                GrabadoraView(model: model)
            case .navegador:
                NavegadorView(model: model)
            case .consola:
                if let active = model.session {
                    ConsolaView(bridge: active.bridge,
                                sourceLabel: "Log de la app guest «\(active.title)»")
                } else {
                    ConsolaView(bridge: model.bridge,
                                sourceLabel: "Log del sistema (shell)")
                }
            case .archivos, .instalar:
                ArchivosView(model: model)
            }
        }
    }
}

// MARK: Andamiaje común (barra de acción estilo KitKat)

struct SystemAppScaffold<Content: View>: View {
    let app: SystemAppID
    let content: Content

    init(app: SystemAppID, @ViewBuilder content: () -> Content) {
        self.app = app
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9)
                        .fill(app.color)
                        .frame(width: 34, height: 34)
                    Image(systemName: app.icon)
                        .foregroundColor(.white)
                }
                Text(app.name)
                    .font(.headline)
                    .foregroundColor(.white)
                Spacer()
                Text("4.4.4")
                    .font(.caption)
                    .foregroundColor(KitKatTheme.accentLight)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(KitKatTheme.actionBar)
            Rectangle()
                .fill(KitKatTheme.accent)
                .frame(height: 2)

            ScrollView {
                content
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(KitKatTheme.background)
        }
    }
}

struct InfoRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .font(.subheadline)
                .foregroundColor(Color.white.opacity(0.65))
                .frame(width: 130, alignment: .leading)
            Text(value)
                .font(.subheadline)
                .foregroundColor(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 3)
    }
}

struct SectionTitle: View {
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(.caption)
            .fontWeight(.bold)
            .foregroundColor(KitKatTheme.accentLight)
            .padding(.top, 14)
            .padding(.bottom, 4)
    }
}

private func openIOSSettings() {
    if let url = URL(string: UIApplication.openSettingsURLString) {
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }
}

// MARK: - Ajustes

struct AjustesView: View {
    @ObservedObject var model: ShellViewModel
    @ObservedObject var bridge: HostBridgeImpl
    @State private var refreshTick = 0

    init(model: ShellViewModel) {
        self.model = model
        self.bridge = model.bridge
    }

    var body: some View {
        SystemAppScaffold(app: .ajustes) {
            VStack(alignment: .leading, spacing: 0) {
                // refreshTick fuerza relectura de permisos tras pedirlos.
                let _ = refreshTick

                SectionTitle(text: "Acerca de")
                InfoRow(label: "Versión de Android", value: "4.4.4 (KitKat)")
                InfoRow(label: "Nivel de API", value: "19")
                InfoRow(label: "Compilación",
                        value: "DreamByte/kitkat-emu/kitkat:4.4.4/KTU84P/eng.dreambyte:user/release-keys")
                InfoRow(label: "Motor", value: "Dalvik interpretado · sin JIT")
                InfoRow(label: "Dispositivo host",
                        value: "\(UIDevice.current.model) · iOS \(UIDevice.current.systemVersion)")
                InfoRow(label: "Shell",
                        value: "Launcher y apps del sistema de DreamByte Studios")

                SectionTitle(text: "Red")
                HStack(spacing: 10) {
                    Image(systemName: bridge.networkConnected ? "wifi" : "wifi.slash")
                        .foregroundColor(bridge.networkConnected
                                         ? KitKatTheme.accentLight : Color.orange)
                    Text(bridge.networkConnected
                         ? "Wi-Fi del host conectado (red real de iOS)"
                         : "Sin conexión")
                        .font(.subheadline)
                        .foregroundColor(.white)
                }
                Text("iOS no deja leer el SSID sin un entitlement especial; "
                     + "las apps guest descargan por la conexión real del dispositivo.")
                    .font(.caption)
                    .foregroundColor(Color.white.opacity(0.6))
                    .padding(.top, 4)

                SectionTitle(text: "Permisos del host")
                permissionRow(
                    icon: "camera.fill",
                    title: "Cámara",
                    status: cameraPermissionText,
                    actionTitle: cameraActionTitle,
                    action: requestCamera)
                permissionRow(
                    icon: "mic.fill",
                    title: "Micrófono",
                    status: micPermissionText,
                    actionTitle: micActionTitle,
                    action: requestMic)

                SectionTitle(text: "Almacenamiento")
                InfoRow(label: "Apps importadas",
                        value: "\(model.importedApps.count)")
                InfoRow(label: "Espacio usado",
                        value: ByteCountFormatter.string(
                            fromByteCount: model.importedStorageBytes,
                            countStyle: .file)
                            + " en Documentos/ImportedApps")

                SectionTitle(text: "Compatibilidad")
                Text("Corren apps Dalvik puro de la época con UI por código. "
                     + "Layouts XML de resources.arsc, código nativo (.so) y "
                     + "juegos OpenGL no funcionan todavía: mira COMPATIBILIDAD.md "
                     + "en el repositorio y la Consola para ver qué API falta.")
                    .font(.footnote)
                    .foregroundColor(Color.white.opacity(0.75))

                Text("DreamByte Studios · Proyecto independiente, sin afiliación "
                     + "con Google ni CyanogenMod. No arranca una ROM real: "
                     + "interpreta apps Dalvik dentro de iOS.")
                    .font(.caption)
                    .foregroundColor(Color.white.opacity(0.5))
                    .padding(.top, 18)
            }
        }
        .onAppear {
            model.scanImportedApps()
        }
    }

    private func permissionRow(icon: String, title: String, status: String,
                               actionTitle: String?,
                               action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundColor(KitKatTheme.accentLight)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline)
                    .foregroundColor(.white)
                Text(status)
                    .font(.footnote)
                    .foregroundColor(Color.white.opacity(0.65))
            }
            Spacer()
            if let actionTitle = actionTitle {
                Button(actionTitle, action: action)
                    .font(.footnote)
                    .foregroundColor(KitKatTheme.accentLight)
            }
        }
        .padding(.vertical, 5)
    }

    private var cameraPermissionText: String {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return "Permiso concedido"
        case .denied, .restricted: return "Permiso denegado"
        case .notDetermined: return "Permiso sin pedir todavía"
        @unknown default: return "Estado de permiso desconocido"
        }
    }

    private var cameraActionTitle: String? {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return nil
        case .notDetermined: return "Pedir permiso"
        default: return "Abrir Ajustes de iOS"
        }
    }

    private func requestCamera() {
        if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
            AVCaptureDevice.requestAccess(for: .video) { _ in
                DispatchQueue.main.async { refreshTick += 1 }
            }
        } else {
            openIOSSettings()
        }
    }

    private var micPermissionText: String {
        switch AVAudioSession.sharedInstance().recordPermission {
        case .granted: return "Permiso concedido"
        case .denied: return "Permiso denegado"
        case .undetermined: return "Permiso sin pedir todavía"
        @unknown default: return "Estado de permiso desconocido"
        }
    }

    private var micActionTitle: String? {
        switch AVAudioSession.sharedInstance().recordPermission {
        case .granted: return nil
        case .undetermined: return "Pedir permiso"
        default: return "Abrir Ajustes de iOS"
        }
    }

    private func requestMic() {
        if AVAudioSession.sharedInstance().recordPermission == .undetermined {
            AVAudioSession.sharedInstance().requestRecordPermission { _ in
                DispatchQueue.main.async { refreshTick += 1 }
            }
        } else {
            openIOSSettings()
        }
    }
}

// MARK: - Cámara

struct CamaraView: View {
    @ObservedObject var model: ShellViewModel
    @ObservedObject var bridge: HostBridgeImpl
    @State private var lastPhoto: UIImage?
    @State private var status: String = "Vista previa de la cámara real del host."
    @State private var capturing = false

    init(model: ShellViewModel) {
        self.model = model
        self.bridge = model.bridge
    }

    var body: some View {
        SystemAppScaffold(app: .camara) {
            VStack(alignment: .leading, spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.black)
                    if bridge.cameraActive {
                        CameraPreviewView(session: bridge.captureSession)
                            .cornerRadius(12)
                    } else {
                        VStack(spacing: 10) {
                            ProgressView()
                                .accentColor(.white)
                            Text("Iniciando cámara… si iOS pide permiso, acéptalo.")
                                .font(.footnote)
                                .foregroundColor(Color.white.opacity(0.8))
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 20)
                        }
                    }
                }
                .frame(height: 340)

                HStack(spacing: 16) {
                    Button(action: capture) {
                        ZStack {
                            Circle()
                                .stroke(Color.white, lineWidth: 3)
                                .frame(width: 64, height: 64)
                            Circle()
                                .fill(capturing ? Color.gray : Color.white)
                                .frame(width: 52, height: 52)
                        }
                    }
                    .disabled(capturing)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Capturar foto")
                            .font(.headline)
                            .foregroundColor(.white)
                        Text(status)
                            .font(.footnote)
                            .foregroundColor(Color.white.opacity(0.7))
                    }
                    Spacer()
                    if let photo = lastPhoto {
                        Image(uiImage: photo)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 56, height: 56)
                            .cornerRadius(10)
                            .clipped()
                    }
                }
                Text("Las fotos se guardan como JPEG en Documentos/Fotos.")
                    .font(.caption)
                    .foregroundColor(Color.white.opacity(0.55))
            }
        }
        .onAppear {
            bridge.cameraStartPreview()
        }
        .onDisappear {
            bridge.cameraStopPreview()
        }
    }

    private func capture() {
        capturing = true
        status = "Capturando…"
        let bridge = self.bridge
        bridge.cameraTakePicture { data in
            DispatchQueue.main.async {
                capturing = false
                guard let data = data, let image = UIImage(data: data) else {
                    status = "No se pudo capturar (¿permiso de cámara?)."
                    return
                }
                lastPhoto = image
                if let name = saveJPEG(data) {
                    status = "Guardada en Documentos/Fotos/\(name)"
                    bridge.log(level: "I", tag: "KitKatShell",
                               message: "Foto guardada: Fotos/\(name) (\(data.count) bytes)")
                } else {
                    status = "Foto capturada, pero no se pudo guardar."
                }
            }
        }
    }

    private func saveJPEG(_ data: Data) -> String? {
        let documents = FileManager.default.urls(for: .documentDirectory,
                                                 in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let folder = documents.appendingPathComponent("Fotos", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder,
                                                 withIntermediateDirectories: true,
                                                 attributes: nil)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let name = "foto-\(formatter.string(from: Date())).jpg"
        do {
            try data.write(to: folder.appendingPathComponent(name))
            return name
        } catch {
            return nil
        }
    }
}

// MARK: - Grabadora

struct GrabadoraView: View {
    @ObservedObject var model: ShellViewModel
    @State private var recording = false
    @State private var level: Float = 0
    @State private var status: String = "Graba con el micrófono real del host."
    @State private var levelTimer: Timer?
    @State private var player: AVAudioPlayer?
    @State private var playing = false
    @State private var hasRecording = false

    private let fileName = "grabacion-shell.m4a"

    var body: some View {
        SystemAppScaffold(app: .grabadora) {
            VStack(alignment: .leading, spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(KitKatTheme.card)
                    VStack(spacing: 12) {
                        Image(systemName: recording ? "waveform" : "mic.fill")
                            .font(.system(size: 44))
                            .foregroundColor(recording
                                             ? Color.red : KitKatTheme.accentLight)
                        ProgressView(value: Double(level), total: 1.0)
                            .accentColor(recording ? Color.red : KitKatTheme.accent)
                            .padding(.horizontal, 24)
                        Text(recording
                             ? "Grabando… nivel \(Int(level * 100)) %"
                             : status)
                            .font(.footnote)
                            .foregroundColor(Color.white.opacity(0.8))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 16)
                    }
                    .padding(.vertical, 26)
                }

                HStack(spacing: 14) {
                    Button(action: toggleRecording) {
                        HStack(spacing: 8) {
                            Image(systemName: recording ? "stop.fill" : "record.circle")
                            Text(recording ? "Detener" : "Grabar")
                        }
                        .font(.headline)
                        .foregroundColor(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .background(recording ? Color.red : KitKatTheme.accent)
                        .cornerRadius(24)
                    }
                    Button(action: togglePlayback) {
                        HStack(spacing: 8) {
                            Image(systemName: playing ? "stop.fill" : "play.fill")
                            Text(playing ? "Parar" : "Reproducir")
                        }
                        .font(.headline)
                        .foregroundColor(hasRecording ? .white : Color.white.opacity(0.4))
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .background(KitKatTheme.card)
                        .cornerRadius(24)
                    }
                    .disabled(!hasRecording || recording)
                    Spacer()
                }

                Text("La última grabación se guarda en Documentos/\(fileName) "
                     + "y se puede reproducir aquí mismo.")
                    .font(.caption)
                    .foregroundColor(Color.white.opacity(0.55))
            }
        }
        .onAppear {
            hasRecording = FileManager.default.fileExists(
                atPath: recordingURL.path)
            if hasRecording {
                status = "Hay una grabación guardada lista para reproducir."
            }
        }
        .onDisappear {
            stopRecording()
            player?.stop()
            playing = false
        }
    }

    private var recordingURL: URL {
        let documents = FileManager.default.urls(for: .documentDirectory,
                                                 in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return documents.appendingPathComponent(fileName)
    }

    private func toggleRecording() {
        if recording {
            stopRecording()
            status = "Grabación guardada en Documentos/\(fileName)."
            hasRecording = true
            return
        }
        player?.stop()
        playing = false
        if model.bridge.micStart(fileName: fileName) {
            recording = true
            level = 0
            let bridge = model.bridge
            levelTimer?.invalidate()
            levelTimer = Timer.scheduledTimer(withTimeInterval: 0.1,
                                              repeats: true) { _ in
                level = Float(bridge.micAmplitude()) / 32767.0
            }
        } else {
            status = "No se pudo iniciar el micrófono. Si iOS acaba de pedir "
                + "permiso, acéptalo y vuelve a pulsar Grabar."
        }
    }

    private func stopRecording() {
        levelTimer?.invalidate()
        levelTimer = nil
        if recording {
            model.bridge.micStop()
        }
        recording = false
        level = 0
    }

    private func togglePlayback() {
        if playing {
            player?.stop()
            playing = false
            return
        }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback,
                                                            mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            let newPlayer = try AVAudioPlayer(contentsOf: recordingURL)
            player = newPlayer
            if newPlayer.play() {
                playing = true
                status = String(format: "Reproduciendo (%.1f s)…",
                                newPlayer.duration)
                let duration = newPlayer.duration
                DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.2) {
                    if player === newPlayer {
                        playing = false
                    }
                }
            }
        } catch {
            status = "No se pudo reproducir: \(error.localizedDescription)"
        }
    }
}

// MARK: - Navegador / Red

struct NavegadorView: View {
    @ObservedObject var model: ShellViewModel
    @ObservedObject var bridge: HostBridgeImpl
    @State private var urlText: String = "https://example.com"
    @State private var busy = false
    @State private var status: String = "Descarga por el Wi-Fi real del host."
    @State private var preview: String = ""

    init(model: ShellViewModel) {
        self.model = model
        self.bridge = model.bridge
    }

    var body: some View {
        SystemAppScaffold(app: .navegador) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: bridge.networkConnected ? "wifi" : "wifi.slash")
                        .foregroundColor(bridge.networkConnected
                                         ? KitKatTheme.accentLight : Color.orange)
                    Text(bridge.networkConnected
                         ? "Conectado (red real de iOS)"
                         : "Sin conexión")
                        .font(.subheadline)
                        .foregroundColor(.white)
                    Spacer()
                }

                HStack(spacing: 10) {
                    TextField("https://ejemplo.com", text: $urlText)
                        .foregroundColor(.white)
                        .accentColor(KitKatTheme.accentLight)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .keyboardType(.URL)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(KitKatTheme.card)
                        .cornerRadius(10)
                    Button(busy ? "…" : "Ir") {
                        fetch()
                    }
                    .font(.headline)
                    .foregroundColor(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(KitKatTheme.accent)
                    .cornerRadius(10)
                    .disabled(busy)
                }

                Text(status)
                    .font(.footnote)
                    .foregroundColor(Color.white.opacity(0.75))

                if !preview.isEmpty {
                    Text(preview)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(Color.white.opacity(0.85))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(Color.black.opacity(0.6))
                        .cornerRadius(10)
                }

                Text("Es un visor de red sencillo (estado, bytes y texto), "
                     + "no un navegador completo: sirve para comprobar el puente "
                     + "de red que usan las apps guest.")
                    .font(.caption)
                    .foregroundColor(Color.white.opacity(0.55))
            }
        }
    }

    private func fetch() {
        var target = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !target.contains("://") {
            target = "https://" + target
            urlText = target
        }
        busy = true
        status = "Descargando \(target) …"
        preview = ""
        let bridge = self.bridge
        DispatchQueue.global(qos: .userInitiated).async {
            let (code, data) = bridge.fetchSync(url: target, method: "GET")
            DispatchQueue.main.async {
                busy = false
                if code == 0 {
                    status = "Sin respuesta (¿hay conexión?)."
                } else {
                    status = "HTTP \(code) · \(data.count) bytes recibidos."
                    if let text = String(data: data, encoding: .utf8) {
                        preview = String(text.prefix(3000))
                    } else {
                        preview = "(contenido binario, no se puede mostrar como texto)"
                    }
                }
            }
        }
    }
}

// MARK: - Consola

struct ConsolaView: View {
    @ObservedObject var bridge: HostBridgeImpl
    let sourceLabel: String

    var body: some View {
        SystemAppScaffold(app: .consola) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(sourceLabel)
                        .font(.footnote)
                        .foregroundColor(Color.white.opacity(0.75))
                    Spacer()
                    Text("\(bridge.logs.count) líneas")
                        .font(.caption)
                        .foregroundColor(Color.white.opacity(0.55))
                    Button("Limpiar") {
                        bridge.logs = []
                    }
                    .font(.footnote)
                    .foregroundColor(KitKatTheme.accentLight)
                }

                if bridge.logs.isEmpty {
                    Text("Sin registros todavía. Abre una app guest y vuelve: "
                         + "aquí se ve qué API de Android falta cuando algo "
                         + "no está implementado.")
                        .font(.footnote)
                        .foregroundColor(Color.white.opacity(0.7))
                        .padding(.top, 8)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 2) {
                                ForEach(Array(bridge.logs.enumerated()),
                                        id: \.offset) { index, line in
                                    Text(line)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(color(forLogLine: line))
                                        .frame(maxWidth: .infinity,
                                               alignment: .leading)
                                        .id(index)
                                }
                            }
                            .padding(10)
                        }
                        .frame(height: 460)
                        .background(Color.black.opacity(0.85))
                        .cornerRadius(10)
                        .onChange(of: bridge.logs.count) { _ in
                            if let last = bridge.logs.indices.last {
                                proxy.scrollTo(last, anchor: .bottom)
                            }
                        }
                        .onAppear {
                            if let last = bridge.logs.indices.last {
                                proxy.scrollTo(last, anchor: .bottom)
                            }
                        }
                    }
                }
            }
        }
    }

    private func color(forLogLine line: String) -> Color {
        if line.hasPrefix("E/") { return Color(red: 1.0, green: 0.45, blue: 0.4) }
        if line.hasPrefix("W/") { return Color(red: 1.0, green: 0.8, blue: 0.35) }
        return Color(white: 0.88)
    }
}

// MARK: - Archivos / Instalador

struct ArchivosView: View {
    @ObservedObject var model: ShellViewModel

    var body: some View {
        SystemAppScaffold(app: .archivos) {
            VStack(alignment: .leading, spacing: 14) {
                Button(action: { model.showingPicker = true }) {
                    HStack(spacing: 12) {
                        Image(systemName: "square.and.arrow.down.fill")
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Instalar APK")
                                .font(.headline)
                            Text("Elige un .apk o .dex de la época KitKat; se guarda "
                                 + "en Documentos/ImportedApps")
                                .font(.footnote)
                                .foregroundColor(Color.white.opacity(0.85))
                        }
                        Spacer()
                    }
                    .foregroundColor(.white)
                    .padding(14)
                    .background(KitKatTheme.accent)
                    .cornerRadius(14)
                }

                SectionTitle(text: "Aplicaciones importadas")

                if model.importedApps.isEmpty {
                    Text("Todavía no hay apps importadas. Busca apps antiguas, "
                         + "ligeras y sin código nativo (.so): son las que mejor "
                         + "corren con el intérprete.")
                        .font(.footnote)
                        .foregroundColor(Color.white.opacity(0.7))
                } else {
                    ForEach(model.importedApps) { app in
                        importedRow(app)
                    }
                }
            }
        }
        .onAppear {
            model.scanImportedApps()
        }
    }

    private func importedRow(_ app: ImportedAppInfo) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(app.isValid
                              ? Color(red: 0.45, green: 0.35, blue: 0.75)
                              : Color(red: 0.8, green: 0.5, blue: 0.15))
                        .frame(width: 48, height: 48)
                    Image(systemName: app.isValid
                          ? "app.fill" : "exclamationmark.triangle.fill")
                        .foregroundColor(.white)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.fileName)
                        .font(.headline)
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Text(app.detail)
                        .font(.footnote)
                        .foregroundColor(Color.white.opacity(0.7))
                        .lineLimit(2)
                    Text(ByteCountFormatter.string(fromByteCount: app.sizeBytes,
                                                   countStyle: .file))
                        .font(.caption)
                        .foregroundColor(Color.white.opacity(0.5))
                }
                Spacer()
            }

            if !app.permissions.isEmpty {
                Text("Permisos: " + app.permissions
                        .map { $0.replacingOccurrences(of: "android.permission.",
                                                       with: "") }
                        .joined(separator: ", "))
                    .font(.caption)
                    .foregroundColor(Color.white.opacity(0.6))
            }
            if app.nativeCount > 0 {
                Text("⚠ Trae \(app.nativeCount) librería(s) nativa(s) (.so): "
                     + "esa parte no se puede ejecutar sin JIT.")
                    .font(.caption)
                    .foregroundColor(Color.orange)
            }

            HStack(spacing: 12) {
                Button(action: { model.open(.imported(app)) }) {
                    HStack(spacing: 6) {
                        Image(systemName: "play.fill")
                        Text("Abrir")
                    }
                    .font(.subheadline)
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(app.isValid ? KitKatTheme.accent : Color.gray)
                    .cornerRadius(18)
                }
                .disabled(!app.isValid || model.launching)

                Button(action: { model.deleteImported(app) }) {
                    HStack(spacing: 6) {
                        Image(systemName: "trash")
                        Text("Desinstalar")
                    }
                    .font(.subheadline)
                    .foregroundColor(Color.red.opacity(0.9))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(KitKatTheme.card)
                    .cornerRadius(18)
                }
                Spacer()
            }
        }
        .padding(14)
        .background(KitKatTheme.card)
        .cornerRadius(14)
    }
}
