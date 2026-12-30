# Compatibilidad — DreamByte KitKat Emu

Estado honesto de qué corre hoy con el intérprete Dalvik sin JIT, qué
corre a medias y qué no corre, más el plan concreto de la fase 2.

> **Contexto DreamByte ROM Vault.** Este runtime es el motor detrás de
> la entrada n.º 3, **«CyanogenMod KitKat»**, del catálogo DreamByte
> ROM Vault de Luis (sus 3 favoritas: 1. Pixel Experience, 2. HakiOS
> 27, 3. CyanogenMod KitKat 4.4.4). El shell de sistema y el launcher
> estilo KitKat de esta app son la forma en que esa entrada se
> presenta y se usa. **No arranca una imagen ROM real de CyanogenMod**
> ni de Android: no hay kernel, ni partición `/system`, ni binarios
> nativos. Es un intérprete de bytecode Dalvik con una capa de
> compatibilidad (shim) de la API de Android 4.4.4 / API 19 que
> traduce las llamadas de la app guest a servicios reales de iOS.

## Nivel 1 — Qué corre hoy

- **Apps Dalvik puro de la época KitKat** (API 19 y anteriores) que
  construyan su interfaz **por código** y usen el subconjunto de API
  implementado en `Sources/KitKatCore/HostAPI.swift`.
- **Multidex**: ya está hecho. El cargador lee `classes.dex`,
  `classes2.dex`, `classes3.dex`… en orden numérico y el runtime
  resuelve clases entre todos ellos.
- **Interfaz programática**: `LinearLayout`, `FrameLayout`,
  `RelativeLayout`, `ScrollView`/`HorizontalScrollView`, `TextView`,
  `Button`, `EditText`, `CheckBox`, `Switch`, `ToggleButton`,
  `RadioButton`, `ProgressBar`, `ImageView` (marcador visual), con
  textos, colores, tamaños, visibilidad, padding y gravity aproximados.
- **Ciclo de vida básico** de `Activity` (`onCreate`,
  `onBackPressed`, …), listeners de clic, `Intent` básico, `Toast` y
  `AlertDialog`.
- **Java base**: las clases de `java.lang` y `java.util` más usadas
  (cadenas, colecciones, matemáticas, excepciones con `try/catch`) y
  E/S básica (`java.io` sobre memoria/archivos del sandbox).
- **Puentes con el host real**:
  - Red por la conexión real de iOS (URLSession) y estado de conexión
    con `NWPathMonitor` (`ConnectivityManager`/`NetworkInfo` básicos).
  - Cámara real: vista previa con `AVCaptureSession` y `takePicture`
    devuelve el JPEG real capturado.
  - Micrófono real: grabación con `AVAudioRecorder` y amplitud real
    estilo `MediaRecorder.getMaxAmplitude()`.
- **Importación** de `.apk` y `.dex` desde Archivos, con lectura del
  manifiesto binario (paquete, versión, minSdk/targetSdk, permisos,
  actividad lanzable) y aviso si el APK trae librerías nativas.
- **Shell de sistema**: arranque, launcher con buscador y cajón de
  apps, barra de estado/navegación, Recientes y apps del sistema
  nativas (Ajustes, Cámara, Grabadora, Navegador, Consola, Archivos).
  Esto es presentación y servicios del shell, no compatibilidad guest.

Lo que no está implementado **no crashea en silencio**: se registra en
la consola (app Consola del shell y consola dentro de cada app guest)
para ver exactamente qué API falta.

## Nivel 2 — Parcial / aproximado

- **Layouts XML**: `setContentView(int)` y `LayoutInflater` se
  registran como no soportados; la pantalla queda vacía o incompleta
  si la app depende de `resources.arsc`. Es la limitación práctica
  más importante hoy (ver fase 2).
- **Recursos**: `Resources`/`AssetManager` existen como shim mínimo;
  cadenas, drawables y dimensiones de `resources.arsc` no se resuelven
  de verdad todavía.
- **Vistas avanzadas**: `ListView`/`AdapterView` y adaptadores son
  básicos; `SurfaceView`/`TextureView`/`GLSurfaceView`/`VideoView` se
  muestran como marcador (la vista previa de cámara sí aparece).
  `WebView` no renderiza páginas reales.
- **Persistencia**: `SharedPreferences` existe como shim, pero aún no
  persiste de forma completa entre sesiones por paquete;
  `ContentResolver`/`ContentProvider` son mínimos y no hay SQLite real.
- **Servicios y fondo**: `Service`, `BroadcastReceiver` y
  `NotificationManager` tienen shim básico; no hay ejecución en
  segundo plano real como en Android.
- **Sensores y sistema**: `SensorManager`, `PowerManager`,
  `Vibrator`, `ClipboardManager`, `AudioManager`, `WifiManager`
  (sin SSID: iOS no lo expone sin entitlement especial) responden con
  valores aproximados o genéricos.
- **`AudioRecord`**: captura PCM cruda devuelve silencio por ahora
  (la grabación a archivo con `MediaRecorder` sí es real).
- **Rendimiento**: interpretar Dalvik en Swift sin JIT es mucho más
  lento que un Android real. Apps sencillas van bien; cualquier cosa
  con bucles pesados, animaciones constantes o mucho dibujo se notará.

## Nivel 3 — Qué no corre

- **Código nativo (.so)**: si el APK trae librerías nativas ARM, se
  avisa en la consola y solo corre la parte Dalvik. Sin JIT ni
  traducción binaria no hay forma de ejecutar código ARM de Android
  dentro de iOS de serie, y **eso no va a cambiar** en este proyecto:
  es un límite de la plataforma, no un pendiente de la lista.
- **Juegos OpenGL / gráficos pesados**: dependen de código nativo y/o
  de renderizado que el intérprete no puede sostener. Fuera de alcance.
- **Google Play Services** y todo lo que dependa de él (cuentas,
  mapas, mensajería push de Google, etc.).
- **Apps que exigen API > 19** o comportamientos de Android moderno
  (permisos en tiempo de ejecución, etc.): el objetivo es la época
  KitKat, no Android actual.
- **ROMs completas**: no se arranca ninguna imagen de CyanogenMod ni
  de Android (ver la nota de ROM Vault arriba).

## Plan de fase 2 (concreto, por orden)

1. **Recursos e inflación de layouts** — el salto de compatibilidad
   más grande:
   - Parser de `resources.arsc` (tabla de recursos, cadenas, estilos
     básicos, dimensiones y colores).
   - Inflación de layout XML binario: `setContentView(int)`,
     `findViewById`, atributos comunes (`layout_width/height`,
     `text`, `textSize`, `textColor`, `background`, `padding`,
     `gravity`, `orientation`, `visibility`, `hint`, `id`…).
   - Recursos `drawable` (PNG/JPG del APK y selectores simples) y
     `string` resueltos desde la tabla, para `TextView`/`ImageView`/
     `Button` y `getString(int)`.
2. **Más API de framework, puenteada al host**:
   - `SharedPreferences` **persistido** por paquete (en
     `Documentos/<paquete>/`), con `Editor.apply/commit` reales.
   - **SQLite** vía el SQLite del host para `SQLiteOpenHelper` básico
     (crear tabla, insertar, consultar con cursor sencillo).
   - `ContentProvider` básico (consultas sobre datos propios) y
     `BroadcastReceiver` para intents internos y del sistema
     emulados (arranque, batería, conectividad).
   - `Service` en primer plano dentro del proceso y
     `NotificationManager` → **notificaciones locales de iOS**.
   - `SensorManager` → **CoreMotion** (acelerómetro/giroscopio),
     `LocationManager` → **CoreLocation**, `Vibrator` → hápticos de
     iOS, `ClipboardManager` → portapapeles de iOS, `PowerManager` →
     estado de batería real de `UIDevice`.
   - `AudioRecord` con PCM real desde el micrófono.
   - `Handler`/`Looper` más completos y `ListView` con adaptadores
     reales, que son lo que más piden las apps de la época.
3. **Rendimiento del intérprete** (siempre sin JIT): cachés de
   resolución de métodos/campos, despacho más barato y menos
   asignaciones en el bucle caliente.
4. **Corpus de pruebas de compatibilidad**:
   - Reunir un conjunto fijo de **APK open-source reales de la época
     KitKat** (apps ligeras, sin código nativo, con licencia libre)
     como corpus de regresión.
   - Ejecutar cada una, **registrar las API que faltan** desde la
     consola y contar frecuencia.
   - Implementar las API **por frecuencia** en el corpus, no por
     intuición, y anotar en este documento qué nivel alcanza cada app
     del corpus (corre / parcial / no corre) en cada fase.

## Cómo saber en qué nivel está una app concreta

1. Instálala con **Instalar APK** (cajón de apps o Archivos).
2. En **Archivos** mira su paquete, versión, minSdk, permisos y si
   trae librerías nativas (⚠ = nivel 3 para esa parte).
3. Ábrela y revisa la **Consola**: ahí aparece, línea a línea, qué
   API falta o qué recurso no se pudo inflar. Esa es la fuente de
   verdad, no la pantalla vacía.
