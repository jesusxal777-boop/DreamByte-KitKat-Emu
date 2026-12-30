import SwiftUI
import UIKit
import Combine

// MARK: - Shell del sistema KitKat 4.4.4
//
// DreamByte KitKat Emu ya no es una lista de importador: es un shell de
// sistema estilo KitKat (inspirado en el launcher de la época, con
// recursos originales: degradados, formas y SF Symbols; sin arte ni
// logos de Google/CyanogenMod). Pantalla de arranque, barra de estado,
// launcher con buscador y cajón de apps, barra de navegación
// Atrás/Inicio/Recientes y apps del sistema nativas. Las apps guest
// (demo e importadas) corren dentro del shell con el intérprete Dalvik.
//
// Este runtime es el motor detrás de la entrada n.º 3 «CyanogenMod
// KitKat» del catálogo DreamByte ROM Vault de Luis (favoritas: Pixel
// Experience, HakiOS 27 y CyanogenMod KitKat): el shell/launcher es la
// forma en que esa entrada se presenta. NO arranca una imagen ROM real
// de CyanogenMod; interpreta apps Dalvik de la época.

// MARK: Apps del sistema

enum SystemAppID: String, CaseIterable {
    case ajustes
    case camara
    case grabadora
    case navegador
    case consola
    case archivos
    case instalar

    var name: String {
        switch self {
        case .ajustes: return "Ajustes"
        case .camara: return "Cámara"
        case .grabadora: return "Grabadora"
        case .navegador: return "Navegador"
        case .consola: return "Consola"
        case .archivos: return "Archivos"
        case .instalar: return "Instalar APK"
        }
    }

    var icon: String {
        switch self {
        case .ajustes: return "gearshape.fill"
        case .camara: return "camera.fill"
        case .grabadora: return "mic.fill"
        case .navegador: return "globe"
        case .consola: return "terminal.fill"
        case .archivos: return "folder.fill"
        case .instalar: return "square.and.arrow.down.fill"
        }
    }

    var color: Color {
        switch self {
        case .ajustes: return Color(red: 0.35, green: 0.45, blue: 0.55)
        case .camara: return Color(red: 0.15, green: 0.55, blue: 0.75)
        case .grabadora: return Color(red: 0.8, green: 0.25, blue: 0.3)
        case .navegador: return Color(red: 0.1, green: 0.6, blue: 0.55)
        case .consola: return Color(red: 0.2, green: 0.22, blue: 0.25)
        case .archivos: return Color(red: 0.85, green: 0.6, blue: 0.15)
        case .instalar: return Color(red: 0.35, green: 0.65, blue: 0.3)
        }
    }
}

// MARK: Entrada del launcher (sistema, demo o importada)

struct ShellAppEntry: Identifiable {
    enum Kind {
        case system(SystemAppID)
        case demo
        case imported(ImportedAppInfo)
    }

    let id: String
    let name: String
    let icon: String
    let color: Color
    let kind: Kind

    static func system(_ app: SystemAppID) -> ShellAppEntry {
        ShellAppEntry(id: "sys-\(app.rawValue)", name: app.name,
                      icon: app.icon, color: app.color, kind: .system(app))
    }

    static var demo: ShellAppEntry {
        ShellAppEntry(id: "demo", name: "Demo KitKat",
                      icon: "play.fill",
                      color: Color(red: 0.0, green: 0.6, blue: 0.55),
                      kind: .demo)
    }

    static func imported(_ app: ImportedAppInfo) -> ShellAppEntry {
        let base = (app.fileName as NSString).deletingPathExtension
        return ShellAppEntry(
            id: "apk-\(app.url.path)",
            name: base.isEmpty ? app.fileName : base,
            icon: app.isValid ? "app.fill" : "exclamationmark.triangle.fill",
            color: app.isValid
                ? Color(red: 0.45, green: 0.35, blue: 0.75)
                : Color(red: 0.8, green: 0.5, blue: 0.15),
            kind: .imported(app))
    }
}

// MARK: Recientes (persistidos en UserDefaults)

struct RecentEntry: Codable, Identifiable {
    var id: String
    var name: String
    var kind: String          // "system" | "demo" | "imported"
    var systemRaw: String?
    var fileName: String?

    var icon: String {
        switch kind {
        case "system":
            return SystemAppID(rawValue: systemRaw ?? "")?.icon ?? "app.fill"
        case "demo":
            return "play.fill"
        default:
            return "app.fill"
        }
    }

    var color: Color {
        switch kind {
        case "system":
            return SystemAppID(rawValue: systemRaw ?? "")?.color ?? KitKatTheme.accent
        case "demo":
            return KitKatTheme.accent
        default:
            return Color(red: 0.45, green: 0.35, blue: 0.75)
        }
    }

    var subtitle: String {
        switch kind {
        case "system": return "App del sistema"
        case "demo": return "App guest integrada"
        default: return "App guest importada"
        }
    }
}

// MARK: Pantalla actual del shell

enum ShellScreen: Equatable {
    case home
    case drawer
    case system(SystemAppID)
    case guest
}

// MARK: - Modelo del shell
//
// Concentra el estado que antes vivía en la lista del importador:
// puente del sistema, apps importadas, sesión guest en marcha,
// importación, lanzamiento por el intérprete y navegación.

final class ShellViewModel: ObservableObject {
    /// Puente del sistema (estado de red, cámara/mic de las apps del
    /// sistema, log del shell). Cada app guest recibe el suyo propio.
    let bridge = HostBridgeImpl()

    @Published var booted = false
    @Published var screen: ShellScreen = .home
    @Published var showRecents = false
    @Published var importedApps: [ImportedAppInfo] = []
    @Published var session: LaunchSession?
    @Published var launching = false
    @Published var errorMessage: String?
    @Published var showingPicker = false
    @Published var recents: [RecentEntry] = []

    private static let recentsKey = "dreambyte.kitkat.recents"

    init() {
        loadRecents()
        scanImportedApps()
        bridge.log(level: "I", tag: "KitKatShell",
                   message: "DreamByte KitKat · Android 4.4.4 · API 19 · Dalvik interpretado, sin JIT")
    }

    // MARK: Catálogo de apps

    /// Todas las apps del cajón, en orden alfabético.
    var allEntries: [ShellAppEntry] {
        var entries = SystemAppID.allCases.map { ShellAppEntry.system($0) }
        entries.append(.demo)
        entries.append(contentsOf: importedApps.map { ShellAppEntry.imported($0) })
        return entries.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    /// Apps fijadas en la pantalla de inicio (la demo va fijada).
    var pinnedEntries: [ShellAppEntry] {
        [.demo,
         .system(.ajustes), .system(.camara), .system(.grabadora),
         .system(.navegador), .system(.consola), .system(.archivos),
         .system(.instalar)]
    }

    func filteredEntries(query: String) -> [ShellAppEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return allEntries }
        return allEntries.filter {
            $0.name.localizedCaseInsensitiveContains(trimmed)
        }
    }

    // MARK: Apertura de apps

    func open(_ entry: ShellAppEntry) {
        showRecents = false
        switch entry.kind {
        case .system(let app):
            if app == .instalar {
                showingPicker = true
            } else {
                screen = .system(app)
            }
            addRecent(RecentEntry(id: entry.id, name: entry.name,
                                  kind: "system", systemRaw: app.rawValue,
                                  fileName: nil))
        case .demo:
            addRecent(RecentEntry(id: entry.id, name: entry.name,
                                  kind: "demo", systemRaw: nil, fileName: nil))
            launchDemo()
        case .imported(let app):
            addRecent(RecentEntry(id: entry.id, name: entry.name,
                                  kind: "imported", systemRaw: nil,
                                  fileName: app.fileName))
            launchImported(app)
        }
    }

    func openRecent(_ recent: RecentEntry) {
        showRecents = false
        switch recent.kind {
        case "system":
            if let app = SystemAppID(rawValue: recent.systemRaw ?? "") {
                if app == .instalar {
                    showingPicker = true
                } else {
                    screen = .system(app)
                }
            }
        case "demo":
            launchDemo()
        default:
            if let fileName = recent.fileName,
               let app = importedApps.first(where: { $0.fileName == fileName }) {
                launchImported(app)
            } else {
                errorMessage = "Esa app ya no está instalada."
            }
        }
    }

    // MARK: Navegación (barra Atrás / Inicio / Recientes)

    func goHome() {
        showRecents = false
        screen = .home
    }

    func goBack() {
        if showRecents {
            showRecents = false
            return
        }
        switch screen {
        case .drawer, .system:
            screen = .home
        case .guest:
            // Si la actividad guest implementa onBackPressed(), recibe
            // el evento y nos quedamos; si no, salimos al launcher
            // (la sesión queda viva para Recientes, como en Android).
            if let active = session, guestHandleBack(session: active) {
                return
            }
            screen = .home
        case .home:
            break
        }
    }

    func toggleRecents() {
        showRecents.toggle()
    }

    func clearRecents() {
        recents = []
        saveRecents()
    }

    private func addRecent(_ entry: RecentEntry) {
        recents.removeAll { $0.id == entry.id }
        recents.insert(entry, at: 0)
        if recents.count > 12 {
            recents = Array(recents.prefix(12))
        }
        saveRecents()
    }

    private func loadRecents() {
        guard let data = UserDefaults.standard.data(forKey: Self.recentsKey),
              let decoded = try? JSONDecoder().decode([RecentEntry].self, from: data)
        else { return }
        recents = decoded
    }

    private func saveRecents() {
        if let data = try? JSONEncoder().encode(recents) {
            UserDefaults.standard.set(data, forKey: Self.recentsKey)
        }
    }

    // MARK: Importación y escaneo (lógica original del importador)

    var importedAppsDirectory: URL {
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

    var importedStorageBytes: Int64 {
        importedApps.reduce(0) { $0 + $1.sizeBytes }
    }

    func scanImportedApps() {
        let directory = importedAppsDirectory
        DispatchQueue.global(qos: .userInitiated).async {
            let files = (try? FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.fileSizeKey],
                options: [.skipsHiddenFiles])) ?? []
            let candidates = files
                .filter { ["apk", "dex"].contains($0.pathExtension.lowercased()) }
                .sorted { $0.lastPathComponent.lowercased()
                    < $1.lastPathComponent.lowercased() }

            var infos: [ImportedAppInfo] = []
            for url in candidates {
                var info = ImportedAppInfo(url: url,
                                           fileName: url.lastPathComponent)
                if let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
                   let size = values.fileSize {
                    info.sizeBytes = Int64(size)
                }
                if let data = try? Data(contentsOf: url),
                   let package = try? ApkLoader.load(data: data) {
                    info.isValid = true
                    info.nativeCount = package.nativeLibraries.count
                    if let manifest = package.manifest {
                        info.packageName = manifest.packageName
                        info.versionName = manifest.versionName
                        info.versionCode = manifest.versionCode
                        info.minSdk = manifest.minSdk
                        info.permissions = manifest.permissions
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
            DispatchQueue.main.async { [weak self] in
                self?.importedApps = infos
            }
        }
    }

    func importFile(at source: URL) {
        let destination = importedAppsDirectory
            .appendingPathComponent(source.lastPathComponent)
        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: source, to: destination)
            bridge.log(level: "I", tag: "KitKatShell",
                       message: "APK importado: \(source.lastPathComponent)")
            scanImportedApps()
        } catch {
            errorMessage = "No se pudo importar el archivo: \(error.localizedDescription)"
        }
    }

    func deleteImported(_ app: ImportedAppInfo) {
        try? FileManager.default.removeItem(at: app.url)
        importedApps.removeAll { $0.url == app.url }
        bridge.log(level: "I", tag: "KitKatShell",
                   message: "App desinstalada: \(app.fileName)")
    }

    // MARK: Lanzamiento de apps guest (intérprete, cola de fondo)

    func launchDemo() {
        if let active = session, active.title == "Demo KitKat" {
            screen = .guest
            return
        }
        launch(data: DemoDex.data,
               title: "Demo KitKat",
               preferredActivity: DemoDex.mainActivityClass)
    }

    func launchImported(_ app: ImportedAppInfo) {
        if let active = session, active.title == app.fileName {
            screen = .guest
            return
        }
        launching = true
        let url = app.url
        let title = app.fileName
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let data = try Data(contentsOf: url)
                DispatchQueue.main.async {
                    self?.launch(data: data, title: title, preferredActivity: nil)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.launching = false
                    self?.errorMessage = "No se pudo leer el archivo: \(error.localizedDescription)"
                }
            }
        }
    }

    /// Carga el paquete fuera de la cola principal, crea runtime + puente,
    /// muestra la actividad dentro del shell y ejecuta el código guest
    /// en fondo. (Misma lógica que el antiguo importador.)
    private func launch(data: Data, title: String, preferredActivity: String?) {
        launching = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let package = try ApkLoader.load(data: data)
                let activity = preferredActivity
                    ?? package.launcherActivity
                    ?? package.activityClasses.first
                guard let activityClass = activity else {
                    DispatchQueue.main.async {
                        self?.launching = false
                        self?.errorMessage = "No se encontró una actividad lanzable en este paquete."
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
                    guard let self = self else { return }
                    self.launching = false
                    self.session = newSession
                    self.screen = .guest
                    self.bridge.log(level: "I", tag: "KitKatShell",
                                    message: "App guest en marcha: \(title)")
                    // El código guest nunca corre en la cola principal.
                    DispatchQueue.global(qos: .userInitiated).async {
                        runtime.launchActivity(className: activityClass,
                                               intent: nil)
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self?.launching = false
                    self?.errorMessage = (error as? LocalizedError)?.errorDescription
                        ?? error.localizedDescription
                }
            }
        }
    }
}

// MARK: - Vista raíz del shell

struct ShellView: View {
    @StateObject private var model = ShellViewModel()

    var body: some View {
        ZStack {
            WallpaperView()
                .edgesIgnoringSafeArea(.all)

            if model.booted {
                VStack(spacing: 0) {
                    StatusBarView(bridge: model.bridge)
                    ZStack {
                        content
                        if model.showRecents {
                            RecentsView(model: model)
                                .transition(.opacity)
                        }
                        if model.launching {
                            launchingOverlay
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    NavBarView(model: model)
                }
                .transition(.opacity)
            } else {
                BootView()
                    .transition(.opacity)
            }
        }
        .onAppear {
            UIDevice.current.isBatteryMonitoringEnabled = true
            model.scanImportedApps()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                withAnimation(.easeInOut(duration: 0.35)) {
                    model.booted = true
                }
            }
        }
        .sheet(isPresented: $model.showingPicker) {
            DocumentPicker { url in
                model.importFile(at: url)
            }
        }
        .alert(isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Alert(title: Text("KitKat Emu"),
                  message: Text(model.errorMessage ?? ""),
                  dismissButton: .default(Text("Aceptar")))
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.screen {
        case .home:
            LauncherView(model: model)
        case .drawer:
            AppDrawerView(model: model)
        case .system(let app):
            SystemAppView(model: model, app: app)
        case .guest:
            if let active = model.session {
                ActivityView(session: active, onExit: { model.goHome() })
            } else {
                LauncherView(model: model)
            }
        }
    }

    private var launchingOverlay: some View {
        ZStack {
            Color.black.opacity(0.45)
            VStack(spacing: 12) {
                ProgressView()
                    .accentColor(.white)
                Text("Lanzando aplicación…")
                    .font(.subheadline)
                    .foregroundColor(.white)
            }
            .padding(24)
            .background(Color.black.opacity(0.75))
            .cornerRadius(14)
        }
    }
}

// MARK: - Pantalla de arranque (original)

struct BootView: View {
    @State private var appeared = false

    var body: some View {
        ZStack {
            LinearGradient(
                gradient: Gradient(colors: [
                    Color(red: 0.02, green: 0.05, blue: 0.07),
                    Color(red: 0.0, green: 0.25, blue: 0.28),
                    Color(red: 0.05, green: 0.08, blue: 0.16)
                ]),
                startPoint: .topLeading,
                endPoint: .bottomTrailing)
                .edgesIgnoringSafeArea(.all)

            VStack(spacing: 18) {
                Spacer()
                ZStack {
                    Circle()
                        .stroke(KitKatTheme.accent.opacity(0.35), lineWidth: 2)
                        .frame(width: 150, height: 150)
                    Circle()
                        .stroke(KitKatTheme.accent.opacity(0.6), lineWidth: 2)
                        .frame(width: 112, height: 112)
                    RoundedRectangle(cornerRadius: 26)
                        .fill(LinearGradient(
                            gradient: Gradient(colors: [
                                Color(red: 0.0, green: 0.75, blue: 0.68),
                                Color(red: 0.0, green: 0.45, blue: 0.55)
                            ]),
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing))
                        .frame(width: 78, height: 78)
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 38))
                        .foregroundColor(.white)
                }
                .scaleEffect(appeared ? 1.0 : 0.85)
                .opacity(appeared ? 1.0 : 0.0)

                VStack(spacing: 6) {
                    Text("DreamByte KitKat")
                        .font(.system(size: 30, weight: .light))
                        .foregroundColor(.white)
                    Text("Android 4.4.4 · API 19")
                        .font(.subheadline)
                        .foregroundColor(Color(red: 0.65, green: 0.95, blue: 0.9))
                    Text("Dalvik interpretado · sin JIT")
                        .font(.footnote)
                        .foregroundColor(Color.white.opacity(0.65))
                }
                .opacity(appeared ? 1.0 : 0.0)

                ProgressView()
                    .accentColor(KitKatTheme.accent)
                    .padding(.top, 10)

                Spacer()
                Text("DreamByte Studios")
                    .font(.footnote)
                    .foregroundColor(Color.white.opacity(0.5))
                    .padding(.bottom, 28)
            }
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.7)) {
                appeared = true
            }
        }
    }
}

// MARK: - Fondo de pantalla del launcher (original)

struct WallpaperView: View {
    var body: some View {
        ZStack {
            LinearGradient(
                gradient: Gradient(colors: [
                    Color(red: 0.0, green: 0.42, blue: 0.45),
                    Color(red: 0.05, green: 0.3, blue: 0.5),
                    Color(red: 0.16, green: 0.14, blue: 0.38),
                    Color(red: 0.04, green: 0.05, blue: 0.12)
                ]),
                startPoint: .topLeading,
                endPoint: .bottomTrailing)

            // Formas suaves originales, estilo KitKat sin copiar arte.
            Circle()
                .fill(Color(red: 0.2, green: 0.9, blue: 0.8).opacity(0.28))
                .frame(width: 340, height: 340)
                .blur(radius: 60)
                .offset(x: -140, y: -260)
            Circle()
                .fill(Color(red: 0.45, green: 0.3, blue: 0.95).opacity(0.3))
                .frame(width: 380, height: 380)
                .blur(radius: 70)
                .offset(x: 160, y: 120)
            Circle()
                .fill(Color(red: 0.95, green: 0.55, blue: 0.25).opacity(0.16))
                .frame(width: 260, height: 260)
                .blur(radius: 60)
                .offset(x: -170, y: 300)
            RoundedRectangle(cornerRadius: 90)
                .fill(Color.white.opacity(0.05))
                .frame(width: 520, height: 180)
                .rotationEffect(.degrees(-24))
                .offset(x: 60, y: -120)
        }
    }
}

// MARK: - Barra de estado

struct StatusBarView: View {
    @ObservedObject var bridge: HostBridgeImpl
    @State private var now = Date()
    private let clockTimer = Timer.publish(every: 1, on: .main, in: .common)
        .autoconnect()

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(KitKatTheme.accent)
                .frame(width: 8, height: 8)
            Text("DreamByte")
                .font(.caption)
                .fontWeight(.semibold)
            Spacer()
            Image(systemName: bridge.networkConnected ? "wifi" : "wifi.slash")
                .font(.caption)
                .foregroundColor(bridge.networkConnected
                                 ? .white : Color.orange)
            batteryView
            Text(clockText)
                .font(.caption)
                .fontWeight(.semibold)
        }
        .foregroundColor(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Color.black.opacity(0.55))
        .onReceive(clockTimer) { date in
            now = date
        }
    }

    private var clockText: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: now)
    }

    /// Batería real del host (UIDevice); en simulador no hay dato y se
    /// muestra el contorno lleno sin porcentaje.
    private var batteryView: some View {
        let level = UIDevice.current.batteryLevel
        let fraction = level < 0 ? 1.0 : Double(level)
        return HStack(spacing: 4) {
            if level >= 0 {
                Text("\(Int(fraction * 100)) %")
                    .font(.caption2)
            }
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3)
                    .stroke(Color.white.opacity(0.8), lineWidth: 1)
                    .frame(width: 24, height: 12)
                RoundedRectangle(cornerRadius: 2)
                    .fill(fraction <= 0.2
                          ? Color.orange : Color.white)
                    .frame(width: max(2, 20 * CGFloat(fraction)), height: 8)
                    .padding(.leading, 2)
            }
            RoundedRectangle(cornerRadius: 1)
                .fill(Color.white.opacity(0.8))
                .frame(width: 2, height: 6)
        }
    }
}

// MARK: - Barra de navegación (Atrás / Inicio / Recientes)

struct NavBarView: View {
    @ObservedObject var model: ShellViewModel

    var body: some View {
        HStack(spacing: 0) {
            navButton(action: { model.goBack() }) {
                // Triángulo de retroceso estilo KitKat (forma original).
                Path { path in
                    path.move(to: CGPoint(x: 16, y: 4))
                    path.addLine(to: CGPoint(x: 5, y: 12))
                    path.addLine(to: CGPoint(x: 16, y: 20))
                    path.closeSubpath()
                }
                .stroke(Color.white.opacity(0.9), lineWidth: 1.8)
                .frame(width: 24, height: 24)
            }
            navButton(action: { model.goHome() }) {
                Circle()
                    .stroke(model.screen == .home && !model.showRecents
                            ? KitKatTheme.accent : Color.white.opacity(0.9),
                            lineWidth: 1.8)
                    .frame(width: 20, height: 20)
            }
            navButton(action: {
                withAnimation(.easeInOut(duration: 0.2)) {
                    model.toggleRecents()
                }
            }) {
                ZStack {
                    RoundedRectangle(cornerRadius: 2)
                        .stroke(Color.white.opacity(0.55), lineWidth: 1.6)
                        .frame(width: 16, height: 16)
                        .offset(x: 4, y: -4)
                    RoundedRectangle(cornerRadius: 2)
                        .stroke(model.showRecents
                                ? KitKatTheme.accent : Color.white.opacity(0.9),
                                lineWidth: 1.8)
                        .frame(width: 16, height: 16)
                        .offset(x: -4, y: 4)
                }
                .frame(width: 24, height: 24)
            }
        }
        .frame(height: 54)
        .background(Color.black.opacity(0.72))
    }

    private func navButton<Content: View>(action: @escaping () -> Void,
                                          @ViewBuilder content: () -> Content) -> some View {
        Button(action: action) {
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
    }
}

// MARK: - Recientes

struct RecentsView: View {
    @ObservedObject var model: ShellViewModel

    var body: some View {
        ZStack {
            Color.black.opacity(0.78)
                .edgesIgnoringSafeArea(.all)
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Recientes")
                        .font(.title3)
                        .fontWeight(.semibold)
                        .foregroundColor(.white)
                    Spacer()
                    if !model.recents.isEmpty {
                        Button("Borrar todo") {
                            model.clearRecents()
                        }
                        .font(.footnote)
                        .foregroundColor(Color(red: 0.65, green: 0.95, blue: 0.9))
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 16)

                if model.recents.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "square.on.square")
                            .font(.largeTitle)
                            .foregroundColor(Color.white.opacity(0.5))
                        Text("Todavía no has abierto ninguna app.")
                            .foregroundColor(Color.white.opacity(0.75))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        VStack(spacing: 10) {
                            ForEach(model.recents) { recent in
                                Button(action: { model.openRecent(recent) }) {
                                    HStack(spacing: 14) {
                                        ZStack {
                                            RoundedRectangle(cornerRadius: 12)
                                                .fill(LinearGradient(
                                                    gradient: Gradient(colors: [
                                                        recent.color,
                                                        recent.color.opacity(0.65)
                                                    ]),
                                                    startPoint: .topLeading,
                                                    endPoint: .bottomTrailing))
                                                .frame(width: 50, height: 50)
                                            Image(systemName: recent.icon)
                                                .font(.title3)
                                                .foregroundColor(.white)
                                        }
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(recent.name)
                                                .foregroundColor(.white)
                                                .lineLimit(1)
                                            Text(recent.subtitle)
                                                .font(.footnote)
                                                .foregroundColor(Color.white.opacity(0.65))
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.footnote)
                                            .foregroundColor(Color.white.opacity(0.5))
                                    }
                                    .padding(12)
                                    .background(Color.white.opacity(0.1))
                                    .cornerRadius(14)
                                }
                            }
                        }
                        .padding(.horizontal, 18)
                        .padding(.bottom, 18)
                    }
                }
            }
        }
    }
}
