import SwiftUI

/// Punto de entrada de DreamByte KitKat Emu.
/// Intérprete Dalvik (Android 4.4.4 / API 19) sin JIT para iOS e iPadOS,
/// de DreamByte Studios. El núcleo (KitKatCore) se compila en el mismo
/// módulo que la app, por eso aquí no se importa ningún módulo propio.
@main
struct DreamByteKitKatEmuApp: App {
    var body: some Scene {
        WindowGroup {
            LauncherView()
                .preferredColorScheme(.dark)
        }
    }
}
