# DreamByte KitKat Emu

**Android 4.4.4 · API 19 · sin JIT** — un emulador experimental de apps
Android de la época KitKat para iOS e iPadOS, de **DreamByte Studios**.

No es una máquina virtual completa ni un Android entero: es un
**intérprete de bytecode Dalvik** escrito en Swift, acompañado de una
**capa de compatibilidad (shim) de la API de Android** que traduce las
llamadas de la app guest a servicios reales de iOS (SwiftUI, URLSession,
AVCaptureSession, AVAudioRecorder…).

## Por qué sin JIT

iOS no permite generar código ejecutable en tiempo de ejecución en apps
normales (sin jailbreak ni entitlements especiales). Por eso aquí **no
hay JIT**: cada instrucción Dalvik se interpreta en Swift. Eso hace que
funcione en un iPhone/iPad de serie, a cambio de ser mucho más lento que
un Android real. Está pensado para apps sencillas de la época, no para
juegos exigentes.

## Qué funciona

- Apps **Dalvik puro** de la época KitKat (API 19 y anteriores) que usen
  el subconjunto de API implementado.
- **Interfaz construida por código** (UI programática): `LinearLayout`,
  `FrameLayout`, `RelativeLayout`, `ScrollView`, `TextView`, `Button`,
  `EditText`, `CheckBox`, `Switch`, `ProgressBar`, `ImageView`, con
  textos, colores, tamaños, visibilidad, padding y gravity aproximados.
- Ciclo de vida básico de `Activity` (`onCreate`, `onBackPressed`, …),
  listeners de clic, `Toast` y `AlertDialog`.
- Importación de archivos **.apk** y **.dex** desde Archivos; se guardan
  en `Documentos/ImportedApps` y se listan con paquete, versión, minSdk
  y número de permisos leídos del manifiesto.
- Una **demo integrada** para probar el emulador sin importar nada.
- Consola tipo logcat dentro de cada app: ahí se ve qué API falta cuando
  algo no está implementado.

## Qué NO funciona (todavía)

- **Código nativo (.so)**: si el APK trae librerías nativas, se avisa en
  la consola y solo corre la parte Dalvik. Sin JIT no hay forma de
  ejecutar código ARM de Android dentro de iOS de serie.
- **Juegos OpenGL** y superficies gráficas complejas.
- **Google Play Services** y todo lo que dependa de él.
- **Layouts XML de `resources.arsc`**: `setContentView(int)` se registra
  en la consola como no soportado; la UI tiene que construirse por código.
- Cualquier API de Android no implementada: no crashea en silencio, se
  **registra en la consola** para poder ver qué falta.

## Puentes con el host (iOS real)

Las apps guest usan el hardware y la red reales del dispositivo:

- **Red / Wi-Fi**: las descargas salen por la conexión real de iOS
  (URLSession) y el estado de conexión se lee con `NWPathMonitor`.
  Ojo: iOS **no deja leer el SSID** de la red sin un entitlement
  especial, así que donde Android mostraría el nombre de la red se
  muestra una etiqueta genérica.
- **Cámara**: vista previa real con `AVCaptureSession` y
  `takePicture` devuelve el JPEG real capturado.
- **Micrófono**: grabación real con `AVAudioRecorder` y amplitud real
  estilo `MediaRecorder.getMaxAmplitude()`. `AudioRecord` (captura PCM
  cruda) devuelve silencio por ahora.
- La pantalla principal trae **pruebas del host** (Wi-Fi, cámara y
  micrófono) para comprobar estos puentes sin cargar ninguna app.

## Cómo importar un APK

1. Abre KitKat Emu y pulsa **Importar APK/DEX**.
2. Elige el archivo `.apk` o `.dex` en el selector de Archivos.
3. Aparecerá en la lista **Importadas** con su paquete, versión, minSdk
   y permisos. Tócalo para lanzarlo; desliza para borrarlo.

Consejo: busca apps antiguas, ligeras y sin código nativo. Si al abrirla
ves una pantalla vacía, abre la consola (icono de terminal) para ver si
usa layouts XML o alguna API no implementada.

## Instalación (IPA sin firmar)

El CI genera `DreamByteKitKatEmu-unsigned.ipa`, un IPA **sin firmar**.
Para instalarlo en un dispositivo real necesitas firmarlo con tu propio
certificado, por ejemplo con **AltStore** o **SideStore** (con una cuenta
gratuita de Apple la firma caduca a los 7 días y hay que refrescarla).
También puedes compilarlo tú mismo con Xcode y tu equipo de desarrollo.

## Compilar

Requisitos: Xcode 15 o superior (iOS 15 mínimo, iPhone e iPad).

```sh
# Tests del núcleo (intérprete, DEX, AXML…) en macOS
swift test

# Compilar la app sin firmar
xcodebuild -project DreamByteKitKatEmu.xcodeproj \
  -scheme DreamByteKitKatEmu \
  -configuration Release \
  -sdk iphoneos \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  build
```

En **GitHub Actions** (`.github/workflows/ios-build.yml`) cada push a
`main` verifica el DEX de la demo, corre `swift test`, compila la app y
sube el IPA sin firmar como artefacto
`DreamByteKitKatEmu-unsigned-ipa`.

## Qué hay dentro

- `Sources/KitKatCore/` — el núcleo, sin dependencias de UI:
  - `Types.swift` — valores Dalvik, objetos guest, árbol de vistas host
    y el protocolo `HostBridge`.
  - `ZipInflate.swift` — lectura del ZIP del APK e inflate.
  - `Axml.swift` — parser del `AndroidManifest.xml` binario.
  - `Dex.swift` — parser de archivos `.dex` (clases, métodos, bytecode).
  - `Loader.swift` — carga de APK/DEX (`ApkLoader`).
  - `Interpreter.swift` — el intérprete Dalvik (sin JIT).
  - `HostAPI.swift` — la API de Android simulada (Activity, View,
    widgets, Toast, red, cámara, micrófono…).
  - `DemoDex.swift` — la app demo integrada.
- `App/` — la app iOS en SwiftUI: lanzador, renderizador de vistas
  guest, consola y la implementación del puente host.
- `Tests/KitKatCoreTests/` — tests del núcleo con SwiftPM.

### Resumen de lo implementado

- **Opcodes Dalvik**: el conjunto habitual de un intérprete Dalvik
  (movimientos, constantes, aritmética entera/larga/flotante/doble,
  comparaciones, saltos, `switch`, invocaciones virtuales/estáticas/
  directas/de interfaz, acceso a campos y arrays, `new-instance`,
  excepciones con `try/catch`, etc.). Lo no implementado se registra en
  la consola en vez de fallar en silencio.
- **API Android**: `Activity` e `Intent` básicos, vistas y layouts
  programáticos, `Toast`, `AlertDialog`, `Log`, red por URL, estado de
  conexión, cámara (vista previa + foto JPEG), micrófono (grabación +
  amplitud), y las clases base de `java.lang`/`java.util` más usadas.

## Hoja de ruta

- Inflar layouts XML sencillos desde `resources.arsc`.
- Más API: `SharedPreferences`, archivos internos, `Handler`/`Looper`
  más completos, `ListView` básico.
- `AudioRecord` con PCM real desde el micrófono.
- Mejor rendimiento del intérprete (cachés de resolución de métodos,
  etc.), siempre sin JIT.
- Iconos de las apps importadas y más información del manifiesto.

## Aviso legal

Proyecto independiente de **DreamByte Studios**, sin afiliación,
patrocinio ni respaldo de Google. Los nombres Android y KitKat se usan
solo de forma descriptiva para indicar compatibilidad. Ejecuta únicamente
apps que tengas derecho a usar.
