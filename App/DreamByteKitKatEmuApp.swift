import SwiftUI

/// Punto de entrada de DreamByte KitKat Emu.
/// Shell de sistema + launcher estilo Android 4.4.4 (API 19) sobre un
/// intérprete Dalvik sin JIT para iOS e iPadOS, de DreamByte Studios.
/// El núcleo (KitKatCore) se compila en el mismo módulo que la app,
/// por eso aquí no se importa ningún módulo propio.
@main
struct DreamByteKitKatEmuApp: App {
    var body: some Scene {
        WindowGroup {
            ShellView()
                .preferredColorScheme(.dark)
        }
    }
}
