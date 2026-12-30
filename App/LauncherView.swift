import SwiftUI
import UIKit
import UniformTypeIdentifiers
import AVFoundation

// MARK: - Tema KitKat

enum KitKatTheme {
    static let accent = Color(red: 0.0, green: 0.6, blue: 0.55)
    static let background = Color(red: 0.07, green: 0.08, blue: 0.09)
    static let card = Color(red: 0.13, green: 0.15, blue: 0.16)
}

// MARK: - Sesión de una app guest en marcha

final class LaunchSession: Identifiable {
    let id = UUID()
    let title: String
    let bridge: HostBridgeImpl
    let runtime: KitKatRuntime

    init(title: String, bridge: HostBridgeImpl, runtime: KitKatRuntime) {
        self.title = title
        self.bridge = bridge
        self.runtime = runtime
    }
}

// MARK: - App importada

struct ImportedAppInfo: Identifiable {
    var id: String { url.path }
    let url: URL
    let fileName: String
    var detail: String = "Leyendo paquete…"
    var isValid: Bool = false
}

// MARK: - Pantalla principal

struct LauncherView: View {
    @StateObject private var hostBridge = HostBridgeImpl()

    @State private var session: LaunchSession?
    @State private var importedApps: [ImportedAppInfo] = []
    @State private var showingPicker = false
    @State private var errorMessage: String?
    @State private var launching = false

    // Pruebas de host
    @State private var wifiResult: String = "Sin probar todavía."
    @State private var wifiBusy = false
    @State private var cameraOn = false
    @State private var micOn = false
    @State private var micLevel: Float = 0
    @State private var micTimer: Timer?

    var body: some View {
        NavigationView {
            List {
                headerSection
                appsSection
                importedSection
                hostTestsSection
                footerSection
            }
            .listStyle(InsetGroupedListStyle())
            .navigationTitle("KitKat Emu")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                scanImportedApps()
            }
            .onDisappear {
                stopMicTest()
                if cameraOn {
                    hostBridge.cameraStopPreview()
                    cameraOn = false
                }
            }
            .sheet(isPresented: $showingPicker) {
                DocumentPicker { url in
                    importFile(at: url)
                }
            }
            .fullScreenCover(item: $session) { active in
                ActivityView(session: active)
            }
            .alert(isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Alert(title: Text("KitKat Emu"),
                      message: Text(errorMessage ?? ""),
                      dismissButton: .default(Text("Aceptar")))
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .accentColor(KitKatTheme.accent)
    }

    // MARK: Secciones

    private var headerSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Text("DreamByte KitKat Emu")
                    .font(.title2)
                    .fontWeight(.bold)
                    .foregroundColor(.white)
                Text("Android 4.4.4 · API 19 · sin JIT")
                    .font(.subheadline)
                    .foregroundColor(Color(red: 0.65, green: 0.95, blue: 0.9))
                Text("Intérprete Dalvik con puente a los servicios reales de iOS. "
                     + "Sin JIT: funciona en iOS/iPadOS de serie, sin jailbreak.")
                    .font(.footnote)
                    .foregroundColor(Color(white: 0.85))
            }
            .padding(.vertical, 8)
            .listRowBackground(KitKatTheme.accent)
        }
    }

    private var appsSection: some View {
        Section(header: Text("Aplicaciones")) {
            Button(action: launchDemo) {
                HStack(spacing: 12) {
                    Image(systemName: "play.circle.fill")
                        .font(.title2)
                        .foregroundColor(KitKatTheme.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Demo KitKat (integrada)")
                            .foregroundColor(.primary)
                        Text("App de ejemplo compilada en el emulador")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    if launching {
                        ProgressView()
                    }
                }
            }
            .disabled(launching)

            Button(action: { showingPicker = true }) {
                HStack(spacing: 12) {
                    Image(systemName: "square.and.arrow.down")
                        .font(.title2)
                        .foregroundColor(KitKatTheme.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Importar APK/DEX")
                            .foregroundColor(.primary)
                        Text("Se guarda en Documentos/ImportedApps")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
    }

    private var importedSection: some View {
        Section(header: Text("Importadas")) {
            if importedApps.isEmpty {
                Text("Todavía no hay apps importadas. Importa un .apk o un .dex "
                     + "de la época KitKat (Dalvik puro, sin código nativo).")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            } else {
                ForEach(importedApps) { app in
                    Button(action: { launchImported(app) }) {
                        HStack(spacing: 12) {
                            Image(systemName: app.isValid ? "app.fill" : "exclamationmark.triangle")
                                .foregroundColor(app.isValid ? KitKatTheme.accent : .orange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(app.fileName)
                                    .foregroundColor(.primary)
                                    .lineLimit(1)
                                Text(app.detail)
                                    .font(.footnote)
                                    .foregroundColor(.secondary)
                                    .lineLimit(2)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.footnote)
                                .foregroundColor(.secondary)
                        }
                    }
                    .disabled(launching)
                }
                .onDelete(perform: deleteImported)
            }
        }
    }

    private var hostTestsSection: some View {
        Section(header: Text("Pruebas del host (iOS real)")) {
            wifiRow
            cameraRow
            micRow
        }
    }

    private var wifiRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: hostBridge.networkConnected
                      ? "wifi" : "wifi.slash")
                    .foregroundColor(hostBridge.networkConnected
                                     ? KitKatTheme.accent : .orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Wi-Fi del host")
                    Text(hostBridge.networkConnected
                         ? "Conectado (red real de iOS)"
                         : "Sin conexión")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button(wifiBusy ? "Probando…" : "Probar") {
                    runWifiTest()
                }
                .disabled(wifiBusy)
            }
            Text(wifiResult)
                .font(.footnote)
                .foregroundColor(.secondary)
            Text("Nota: iOS no deja leer el SSID sin un entitlement especial; "
                 + "la conexión que usan las apps guest es la real del dispositivo.")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 4)
    }

    private var cameraRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: "camera.fill")
                    .foregroundColor(KitKatTheme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Cámara del host")
                    Text(cameraPermissionText)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button(cameraOn ? "Apagar" : "Encender") {
                    toggleCameraTest()
                }
            }
            if cameraOn {
                if hostBridge.cameraActive {
                    CameraPreviewView(session: hostBridge.captureSession)
                        .frame(height: 220)
                        .cornerRadius(10)
                } else {
                    HStack {
                        ProgressView()
                        Text("Iniciando cámara…")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var micRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: "mic.fill")
                    .foregroundColor(KitKatTheme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Micrófono del host")
                    Text(micPermissionText)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button(micOn ? "Detener" : "Grabar") {
                    toggleMicTest()
                }
            }
            if micOn {
                ProgressView(value: Double(micLevel), total: 1.0)
                    .accentColor(KitKatTheme.accent)
                Text("Nivel: \(Int(micLevel * 100)) % · se guarda en Documentos/prueba-host.m4a")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private var footerSection: some View {
        Section {
            Text("DreamByte Studios · Proyecto independiente, sin afiliación con Google. "
                 + "Las apps con código nativo (.so), OpenGL o Google Play Services no funcionarán; "
                 + "mira la consola dentro de cada app para ver qué falta.")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    // MARK: Textos de permisos

    private var cameraPermissionText: String {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return "Permiso concedido"
        case .denied, .restricted: return "Permiso denegado (actívalo en Ajustes)"
        case .notDetermined: return "Permiso sin pedir todavía"
        @unknown default: return "Estado de permiso desconocido"
        }
    }

    private var micPermissionText: String {
        switch AVAudioSession.sharedInstance().recordPermission {
        case .granted: return "Permiso concedido"
        case .denied: return "Permiso denegado (actívalo en Ajustes)"
        case .undetermined: return "Permiso sin pedir todavía"
        @unknown default: return "Estado de permiso desconocido"
        }
    }

    // MARK: Pruebas del host

    private func runWifiTest() {
        wifiBusy = true
        wifiResult = "Descargando https://example.com …"
        let bridge = hostBridge
        DispatchQueue.global(qos: .userInitiated).async {
            let (status, data) = bridge.fetchSync(url: "https://example.com",
                                                  method: "GET")
            DispatchQueue.main.async {
                wifiBusy = false
                if status == 0 {
                    wifiResult = "Sin respuesta (¿hay conexión?)."
                } else {
                    wifiResult = "HTTP \(status) · \(data.count) bytes recibidos."
                }
            }
        }
    }

    private func toggleCameraTest() {
        if cameraOn {
            hostBridge.cameraStopPreview()
            cameraOn = false
        } else {
            cameraOn = true
            hostBridge.cameraStartPreview()
        }
    }

    private func toggleMicTest() {
        if micOn {
            stopMicTest()
            return
        }
        if hostBridge.micStart(fileName: "prueba-host.m4a") {
            micOn = true
            micLevel = 0
            let bridge = hostBridge
            micTimer?.invalidate()
            micTimer = Timer.scheduledTimer(withTimeInterval: 0.1,
                                            repeats: true) { _ in
                let amplitude = bridge.micAmplitude()
                micLevel = Float(amplitude) / 32767.0
            }
        } else {
            errorMessage = "No se pudo iniciar el micrófono. Si iOS acaba de "
                + "pedir permiso, acéptalo y vuelve a pulsar Grabar."
        }
    }

    private func stopMicTest() {
        micTimer?.invalidate()
        micTimer = nil
        if micOn {
            hostBridge.micStop()
        }
        micOn = false
        micLevel = 0
    }

    // MARK: Importación y escaneo

    private var importedAppsDirectory: URL {
        let documents = FileManager.default.urls(for: .documentDirectory,
                                                 in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let directory = documents.appendingPathComponent("ImportedApps",
                                                         isDirectory: true)
        try? FileManager.default.createDirectory(at: directory,
                                                 withIntermediateDirectories: true,
                                                 attributes: nil)
        return directory
    }

    private func scanImportedApps() {
        let directory = importedAppsDirectory
        DispatchQueue.global(qos: .userInitiated).async {
            let files = (try? FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles])) ?? []
            let candidates = files
                .filter { ["apk", "dex"].contains($0.pathExtension.lowercased()) }
                .sorted { $0.lastPathComponent.lowercased()
                    < $1.lastPathComponent.lowercased() }

            var infos: [ImportedAppInfo] = []
            for url in candidates {
                var info = ImportedAppInfo(url: url,
                                           fileName: url.lastPathComponent)
                if let data = try? Data(contentsOf: url),
                   let package = try? ApkLoader.load(data: data) {
                    info.isValid = true
                    if let manifest = package.manifest {
                        info.detail = "\(manifest.packageName) · v\(manifest.versionName) "
                            + "(\(manifest.versionCode)) · minSdk \(manifest.minSdk) "
                            + "· \(manifest.permissions.count) permisos"
                    } else if package.isRawDex {
                        info.detail = "DEX suelto · \(package.dexFiles.count) archivo(s) dex"
                    } else {
                        info.detail = "APK sin manifiesto legible · "
                            + "\(package.dexFiles.count) archivo(s) dex"
                    }
                    if !package.nativeLibraries.isEmpty {
                        info.detail += " · ⚠ \(package.nativeLibraries.count) librería(s) nativa(s)"
                    }
                } else {
                    info.detail = "No se pudo leer como APK/DEX"
                }
                infos.append(info)
            }
            DispatchQueue.main.async {
                importedApps = infos
            }
        }
    }

    private func importFile(at source: URL) {
        let destination = importedAppsDirectory
            .appendingPathComponent(source.lastPathComponent)
        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: source, to: destination)
            scanImportedApps()
        } catch {
            errorMessage = "No se pudo importar el archivo: \(error.localizedDescription)"
        }
    }

    private func deleteImported(at offsets: IndexSet) {
        for index in offsets {
            try? FileManager.default.removeItem(at: importedApps[index].url)
        }
        importedApps.remove(atOffsets: offsets)
    }

    // MARK: Lanzamiento de apps guest

    private func launchDemo() {
        launch(data: DemoDex.data,
               title: "Demo KitKat",
               preferredActivity: DemoDex.mainActivityClass)
    }

    private func launchImported(_ app: ImportedAppInfo) {
        launching = true
        let url = app.url
        let title = app.fileName
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let data = try Data(contentsOf: url)
                DispatchQueue.main.async {
                    launch(data: data, title: title, preferredActivity: nil)
                }
            } catch {
                DispatchQueue.main.async {
                    launching = false
                    errorMessage = "No se pudo leer el archivo: \(error.localizedDescription)"
                }
            }
        }
    }

    /// Carga el paquete fuera de la cola principal, crea runtime + puente,
    /// presenta la actividad y ejecuta el código guest en fondo.
    private func launch(data: Data, title: String, preferredActivity: String?) {
        launching = true
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let package = try ApkLoader.load(data: data)
                let activity = preferredActivity
                    ?? package.launcherActivity
                    ?? package.activityClasses.first
                guard let activityClass = activity else {
                    DispatchQueue.main.async {
                        launching = false
                        errorMessage = "No se encontró una actividad lanzable en este paquete."
                    }
                    return
                }

                let bridge = HostBridgeImpl()
                if let manifest = package.manifest {
                    bridge.log(level: "I", tag: "KitKatEmu",
                               message: "\(manifest.packageName) v\(manifest.versionName) "
                                   + "· minSdk \(manifest.minSdk) · targetSdk \(manifest.targetSdk)")
                }
                if !package.nativeLibraries.isEmpty {
                    bridge.log(level: "W", tag: "KitKatEmu",
                               message: "Este APK trae librerías nativas "
                                   + "(\(package.nativeLibraries.joined(separator: ", "))). "
                                   + "El código nativo (.so) no se puede ejecutar sin JIT; "
                                   + "solo correrá la parte Dalvik.")
                }
                bridge.log(level: "I", tag: "KitKatEmu",
                           message: "Lanzando \(Descriptor.dotted(activityClass))")

                let runtime = KitKatRuntime(dexFiles: package.dexFiles,
                                            bridge: bridge)
                if let manifest = package.manifest, !manifest.packageName.isEmpty {
                    runtime.packageName = manifest.packageName
                }
                let newSession = LaunchSession(title: title,
                                               bridge: bridge,
                                               runtime: runtime)
                DispatchQueue.main.async {
                    launching = false
                    session = newSession
                    // El código guest nunca corre en la cola principal.
                    DispatchQueue.global(qos: .userInitiated).async {
                        runtime.launchActivity(className: activityClass,
                                               intent: nil)
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    launching = false
                    errorMessage = (error as? LocalizedError)?.errorDescription
                        ?? error.localizedDescription
                }
            }
        }
    }
}

// MARK: - Selector de documentos (APK/DEX)

struct DocumentPicker: UIViewControllerRepresentable {
    let onPick: (URL) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        var types: [UTType] = []
        if let apk = UTType(filenameExtension: "apk") {
            types.append(apk)
        }
        if let dex = UTType(filenameExtension: "dex") {
            types.append(dex)
        }
        types.append(.data)
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types,
                                                    asCopy: true)
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController,
                                context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void

        init(onPick: @escaping (URL) -> Void) {
            self.onPick = onPick
        }

        func documentPicker(_ controller: UIDocumentPickerViewController,
                            didPickDocumentsAt urls: [URL]) {
            if let url = urls.first {
                onPick(url)
            }
        }
    }
}
