import SwiftUI
import UIKit
import UniformTypeIdentifiers
import Combine

// MARK: - Tema KitKat

enum KitKatTheme {
    static let accent = Color(red: 0.0, green: 0.6, blue: 0.55)
    static let accentLight = Color(red: 0.65, green: 0.95, blue: 0.9)
    static let background = Color(red: 0.07, green: 0.08, blue: 0.09)
    static let card = Color(red: 0.13, green: 0.15, blue: 0.16)
    /// Barra de acción estilo KitKat (oscura con acento turquesa).
    static let actionBar = Color(red: 0.09, green: 0.11, blue: 0.12)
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
    var packageName: String = ""
    var versionName: String = ""
    var versionCode: Int = 0
    var minSdk: Int = 0
    var permissions: [String] = []
    var nativeCount: Int = 0
    var sizeBytes: Int64 = 0
}

// MARK: - Icono de app del launcher

struct AppIconView: View {
    let entry: ShellAppEntry
    var iconSize: CGFloat = 58
    var showLabel: Bool = true

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: iconSize * 0.26)
                    .fill(LinearGradient(
                        gradient: Gradient(colors: [
                            entry.color,
                            entry.color.opacity(0.6)
                        ]),
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing))
                    .frame(width: iconSize, height: iconSize)
                    .shadow(color: Color.black.opacity(0.35),
                            radius: 4, x: 0, y: 2)
                Image(systemName: entry.icon)
                    .font(.system(size: iconSize * 0.42))
                    .foregroundColor(.white)
            }
            if showLabel {
                Text(entry.name)
                    .font(.caption)
                    .foregroundColor(.white)
                    .shadow(color: Color.black.opacity(0.6), radius: 2, x: 0, y: 1)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(height: 30, alignment: .top)
            }
        }
    }
}

// MARK: - Barra de búsqueda DreamByte

struct AppSearchBar: View {
    @Binding var query: String
    var placeholder: String = "Buscar aplicaciones"

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundColor(KitKatTheme.accentLight)
            TextField(placeholder, text: $query)
                .foregroundColor(.white)
                .accentColor(KitKatTheme.accentLight)
                .autocapitalization(.none)
                .disableAutocorrection(true)
            if !query.isEmpty {
                Button(action: { query = "" }) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(Color.white.opacity(0.7))
                }
            } else {
                Image(systemName: "mic.fill")
                    .foregroundColor(Color.white.opacity(0.55))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(Color.black.opacity(0.38))
        .cornerRadius(24)
        .overlay(
            RoundedRectangle(cornerRadius: 24)
                .stroke(Color.white.opacity(0.22), lineWidth: 1)
        )
    }
}

// MARK: - Widget de reloj

struct ClockWidgetView: View {
    @State private var now = Date()
    private let clockTimer = Timer.publish(every: 1, on: .main, in: .common)
        .autoconnect()

    var body: some View {
        VStack(spacing: 2) {
            Text(timeText)
                .font(.system(size: 64, weight: .ultraLight))
                .foregroundColor(.white)
                .shadow(color: Color.black.opacity(0.45), radius: 4, x: 0, y: 2)
            Text(dateText)
                .font(.subheadline)
                .foregroundColor(Color.white.opacity(0.92))
                .shadow(color: Color.black.opacity(0.45), radius: 3, x: 0, y: 1)
            Text("Android 4.4.4 · DreamByte KitKat")
                .font(.caption)
                .foregroundColor(KitKatTheme.accentLight)
                .padding(.top, 2)
        }
        .onReceive(clockTimer) { date in
            now = date
        }
    }

    private var timeText: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: now)
    }

    private var dateText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "es_ES")
        formatter.dateFormat = "EEEE d 'de' MMMM"
        let text = formatter.string(from: now)
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

// MARK: - Rejilla de apps

struct AppGridView: View {
    let entries: [ShellAppEntry]
    let onOpen: (ShellAppEntry) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 14)],
                  spacing: 18) {
            ForEach(entries) { entry in
                Button(action: { onOpen(entry) }) {
                    AppIconView(entry: entry)
                }
            }
        }
    }
}

// MARK: - Pantalla de inicio del launcher

struct LauncherView: View {
    @ObservedObject var model: ShellViewModel
    @State private var query: String = ""

    var body: some View {
        VStack(spacing: 0) {
            AppSearchBar(query: $query)
                .padding(.horizontal, 16)
                .padding(.top, 12)

            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                homeContent
            } else {
                searchResults
            }

            dock
        }
    }

    private var homeContent: some View {
        ScrollView {
            VStack(spacing: 22) {
                ClockWidgetView()
                    .padding(.top, 26)
                AppGridView(entries: model.pinnedEntries) { entry in
                    model.open(entry)
                }
                .padding(.horizontal, 18)
                Text("Toca el botón central del dock para abrir todas las aplicaciones. "
                     + "Las apps guest corren con el intérprete Dalvik, sin JIT.")
                    .font(.caption)
                    .foregroundColor(Color.white.opacity(0.75))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
                    .padding(.bottom, 16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var searchResults: some View {
        let results = model.filteredEntries(query: query)
        return Group {
            if results.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.largeTitle)
                        .foregroundColor(Color.white.opacity(0.55))
                    Text("Sin resultados para «\(query)»")
                        .foregroundColor(.white)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    AppGridView(entries: results) { entry in
                        query = ""
                        model.open(entry)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 20)
                    .padding(.bottom, 16)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    /// Dock estilo KitKat: Cámara, Grabadora, cajón, Navegador, Ajustes.
    private var dock: some View {
        HStack(spacing: 0) {
            dockButton(.system(.camara))
            dockButton(.system(.grabadora))
            Button(action: { model.screen = .drawer }) {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.16))
                        .frame(width: 56, height: 56)
                    Image(systemName: "square.grid.3x3.fill")
                        .font(.title3)
                        .foregroundColor(.white)
                }
                .frame(maxWidth: .infinity)
            }
            dockButton(.system(.navegador))
            dockButton(.system(.ajustes))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .background(Color.black.opacity(0.42))
    }

    private func dockButton(_ entry: ShellAppEntry) -> some View {
        Button(action: { model.open(entry) }) {
            AppIconView(entry: entry, iconSize: 50, showLabel: false)
                .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Cajón de aplicaciones

struct AppDrawerView: View {
    @ObservedObject var model: ShellViewModel
    @State private var query: String = ""

    var body: some View {
        ZStack {
            Color.black.opacity(0.55)
                .edgesIgnoringSafeArea(.all)
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Text("Aplicaciones")
                        .font(.title3)
                        .fontWeight(.semibold)
                        .foregroundColor(.white)
                    Spacer()
                    Text("\(model.allEntries.count) apps")
                        .font(.footnote)
                        .foregroundColor(Color.white.opacity(0.7))
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 10)

                AppSearchBar(query: $query)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 14)

                let results = model.filteredEntries(query: query)
                if results.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "tray")
                            .font(.largeTitle)
                            .foregroundColor(Color.white.opacity(0.55))
                        Text("Sin resultados para «\(query)»")
                            .foregroundColor(.white)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        AppGridView(entries: results) { entry in
                            model.open(entry)
                        }
                        .padding(.horizontal, 18)
                        .padding(.bottom, 20)
                    }
                }
            }
        }
        .onAppear {
            model.scanImportedApps()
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
