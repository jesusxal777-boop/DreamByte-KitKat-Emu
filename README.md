# DreamByte KitKat Emu

**Android 4.4.4 · API 19 · sin JIT** — un emulador experimental de apps
Android de la época KitKat para iOS e iPadOS, de **DreamByte Studios**.

No es una máquina virtual completa ni un Android entero: es un
**intérprete de bytecode Dalvik** escrito en Swift, acompañado de una
**capa de compatibilidad (shim) de la API de Android** que traduce las
llamadas de la app guest a servicios reales de iOS (SwiftUI, URLSession,
AVCaptureSession, AVAudioRecorder…).

Encima del intérprete hay un **shell de sistema + launcher estilo
KitKat 4.4.4**: pantalla de arranque, pantalla de inicio con buscador,
widget de reloj, dock y cajón de aplicaciones, barra de estado y barra
de navegación (Atrás / Inicio / Recientes), y apps del sistema nativas.
Es el motor detrás de la entrada n.º 3, **«CyanogenMod KitKat»**, del
catálogo **DreamByte ROM Vault** de Luis (favoritas: Pixel Experience,
HakiOS 27 y CyanogenMod KitKat): el shell/launcher es la forma en que
esa entrada se presenta. Ojo, **no arranca una imagen ROM real de
CyanogenMod**; interpreta apps Dalvik de la época dentro de iOS. El
aspecto es inspirado en la época (Trebuchet/CM11) pero con recursos
originales: degradados, formas y SF Symbols, sin arte ni logos de
Google o CyanogenMod.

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

## Shell de sistema y launcher

Al abrir la app se ve una breve **pantalla de arranque**
(«DreamByte KitKat · Android 4.4.4») y después el **launcher**:

- **Barra de estado** con reloj real, icono Wi-Fi según la conexión
  real del host y batería real del dispositivo.
- **Buscador DreamByte** que filtra las apps instaladas al escribir;
  tocar un resultado la abre.
- **Widget de reloj** con hora y fecha reales en español, rejilla de
  apps fijadas (la demo va fijada) y **dock** con Cámara, Grabadora,
  botón de cajón, Navegador y Ajustes.
- **Cajón de aplicaciones**: todas las apps (del sistema, demo e
  importadas) en orden alfabético, con su propio buscador.
- **Barra de navegación** estilo KitKat, siempre visible, también
  sobre las apps guest: **Atrás** (cierra el cajón, vuelve de una app
  del sistema o entrega `onBackPressed()` a la app guest y, si no lo
  implementa, sale al launcher), **Inicio** y **Recientes** (apps
  abiertas hace poco, persistidas entre sesiones; tocar una la reabre
  o la reanuda si sigue en marcha).
- Las **apps guest** (demo e importadas) se abren dentro del shell,
  con barra de estado y navegación visibles, y corren por el
  intérprete exactamente igual que antes.
- **Instalar APK** es una app/acción del cajón (y de Archivos), ya no
  la pantalla principal.

### Apps del sistema (nativas, con función real)

Reutilizan el mismo puente host que las apps guest:

- **Ajustes** — Acerca de (Android 4.4.4, API 19, cadena de
  compilación estilo fingerprint, «Dalvik interpretado · sin JIT»),
  estado Wi-Fi del host, permisos de cámara/micrófono con botones para
  pedirlos o abrir los Ajustes de iOS, y espacio de las apps
  importadas.
- **Cámara** — vista previa real, botón de captura que guarda el JPEG
  en `Documentos/Fotos` y miniatura de la última foto.
- **Grabadora** — grabar/detener con nivel en vivo y reproducir la
  última grabación.
- **Navegador** — campo de URL y descarga por el Wi-Fi real del host,
  con estado HTTP, bytes y vista previa del texto.
- **Consola** — el registro del intérprete/shell (logcat): ahí se ve
  qué API falta.
- **Archivos** — instalador y lista de APK importados con paquete,
  versión, permisos y aviso de librerías nativas; abrir y desinstalar.

## Compatibilidad

Resumen por niveles (detalle y plan de fase 2 en
[COMPATIBILIDAD.md](COMPATIBILIDAD.md)):

- **Corre hoy**: apps Dalvik puro de la época con UI construida por
  código y el subconjunto de API implementado; multidex ya soportado;
  red, cámara y micrófono reales del host.
- **Parcial**: layouts XML de `resources.arsc` (`setContentView(int)`
  aún no infla), recursos drawable/string, `ListView`/adaptadores,
  persistencia (`SharedPreferences` sin persistir del todo, sin
  SQLite real), servicios/notificaciones/sensores con shim básico y
  rendimiento de intérprete sin JIT.
- **No corre**: código nativo (.so) y juegos OpenGL pesados — sin JIT
  ni traducción binaria no se puede ejecutar código ARM de Android en
  iOS de serie —, Google Play Services y apps que exigen API > 19.
  Tampoco arranca ninguna ROM real (ver la nota de ROM Vault arriba).

La fase 2 ataca primero `resources.arsc` + inflación de layouts XML
binarios y recursos, después más API puenteada al host
(`SharedPreferences` persistido, SQLite, `ContentProvider`,
`BroadcastReceiver`, `Service`, notificaciones locales, sensores con
CoreMotion, ubicación con CoreLocation, vibrador, portapapeles,
batería) y se guía por un corpus de APK open-source reales de la
época: se registran las API que faltan y se implementan por
frecuencia. Todo eso está concretado en
[COMPATIBILIDAD.md](COMPATIBILIDAD.md).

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
- Las **apps del sistema** del shell (Cámara, Grabadora, Navegador,
  Ajustes) permiten comprobar estos puentes sin cargar ninguna app
  guest.

## Cómo importar un APK

1. Abre KitKat Emu y, en el launcher, toca **Instalar APK** (rejilla de
   inicio, cajón de aplicaciones o la app **Archivos**).
2. Elige el archivo `.apk` o `.dex` en el selector de Archivos.
3. Aparecerá como una app más en el **cajón de aplicaciones** y en
   **Archivos** con su paquete, versión, minSdk y permisos. Tócala
   para lanzarla; en Archivos puedes desinstalarla.

Consejo: busca apps antiguas, ligeras y sin código nativo. Si al abrirla
ves una pantalla vacía, abre la **Consola** para ver si usa layouts XML
o alguna API no implementada.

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
- `App/` — la app iOS en SwiftUI: shell de sistema
  (`SystemShell.swift`: arranque, barra de estado/navegación,
  Recientes y modelo del shell), launcher y cajón de apps
  (`LauncherView.swift`), apps del sistema (`SystemApps.swift`),
  renderizador de vistas guest (`ActivityView.swift`) y la
  implementación del puente host (`HostBridgeImpl.swift`).
- `COMPATIBILIDAD.md` — niveles de compatibilidad y plan de fase 2.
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

El plan completo y ordenado está en
[COMPATIBILIDAD.md](COMPATIBILIDAD.md) (fase 2). En resumen:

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
