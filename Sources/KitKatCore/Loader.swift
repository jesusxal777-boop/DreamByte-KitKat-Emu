import Foundation

// Carga de un APK (ZIP con manifiesto binario y uno o más DEX) o de un
// DEX suelto, listo para que el intérprete lo ejecute.

public struct ApkPackage {
    public var manifest: ManifestInfo?
    public var dexFiles: [DexFile]
    public var nativeLibraries: [String]     // Rutas lib/**/*.so dentro del APK.
    public var launcherActivity: String?     // Descriptor "Lcom/ejemplo/Main;".
    public var activityClasses: [String]     // Descriptores de subclases de Activity.
    public var isRawDex: Bool

    public init(manifest: ManifestInfo? = nil,
                dexFiles: [DexFile] = [],
                nativeLibraries: [String] = [],
                launcherActivity: String? = nil,
                activityClasses: [String] = [],
                isRawDex: Bool = false) {
        self.manifest = manifest
        self.dexFiles = dexFiles
        self.nativeLibraries = nativeLibraries
        self.launcherActivity = launcherActivity
        self.activityClasses = activityClasses
        self.isRawDex = isRawDex
    }
}

public enum ApkLoader {
    public static func load(data: Data) throws -> ApkPackage {
        guard !data.isEmpty else {
            throw KitKatError.mensaje("El archivo está vacío: no es un APK ni un DEX")
        }
        // DEX suelto: empieza por "dex\n".
        if data.count >= 4, data.prefix(4).elementsEqual([0x64, 0x65, 0x78, 0x0A]) {
            let dex = try DexFile(data: data)
            let actividades = buscarActividades(en: [dex])
            return ApkPackage(manifest: nil,
                              dexFiles: [dex],
                              nativeLibraries: [],
                              launcherActivity: actividades.first,
                              activityClasses: actividades,
                              isRawDex: true)
        }

        let entradas: [ZipEntry]
        do {
            entradas = try ZipReader.read(data)
        } catch let error as KitKatError {
            throw KitKatError.mensaje("No es un APK válido: \(error.errorDescription ?? "ZIP no legible")")
        }

        guard let entradaManifiesto = entradas.first(where: { $0.name == "AndroidManifest.xml" }) else {
            throw KitKatError.mensaje("No es un APK válido: falta AndroidManifest.xml")
        }
        let manifiesto: ManifestInfo
        do {
            manifiesto = try AxmlParser.parse(entradaManifiesto.data)
        } catch let error as KitKatError {
            throw KitKatError.mensaje("AndroidManifest.xml no válido: \(error.errorDescription ?? "AXML no legible")")
        }

        // classes.dex, classes2.dex, classes3.dex... en orden numérico.
        var entradasDex: [(orden: Int, entrada: ZipEntry)] = []
        var nombresVistos = Set<String>()
        for entrada in entradas {
            guard let orden = ordenDex(entrada.name), !nombresVistos.contains(entrada.name) else { continue }
            nombresVistos.insert(entrada.name)
            entradasDex.append((orden, entrada))
        }
        guard !entradasDex.isEmpty else {
            throw KitKatError.mensaje("No es un APK válido: falta classes.dex")
        }
        entradasDex.sort { $0.orden < $1.orden }

        var dexFiles: [DexFile] = []
        for (_, entrada) in entradasDex {
            do {
                dexFiles.append(try DexFile(data: entrada.data))
            } catch let error as KitKatError {
                throw KitKatError.mensaje("\(entrada.name) no válido: \(error.errorDescription ?? "DEX no legible")")
            }
        }

        let bibliotecasNativas = entradas
            .map { $0.name }
            .filter { $0.hasPrefix("lib/") && $0.hasSuffix(".so") }
            .sorted()

        let actividades = buscarActividades(en: dexFiles)
        // Lanzadora del manifiesto; si no declara ninguna, la primera
        // subclase de Activity encontrada en el DEX.
        let lanzadora = manifiesto.launcherActivity.map { Descriptor.ofDotted($0) }
            ?? actividades.first

        return ApkPackage(manifest: manifiesto,
                          dexFiles: dexFiles,
                          nativeLibraries: bibliotecasNativas,
                          launcherActivity: lanzadora,
                          activityClasses: actividades,
                          isRawDex: false)
    }

    /// Orden de un DEX multidex: classes.dex = 1, classes2.dex = 2, etc.
    /// Devuelve nil si el nombre no es un DEX de la raíz del APK.
    private static func ordenDex(_ nombre: String) -> Int? {
        guard !nombre.contains("/"), nombre.hasPrefix("classes"), nombre.hasSuffix(".dex") else {
            return nil
        }
        let medio = nombre.dropFirst("classes".count).dropLast(".dex".count)
        if medio.isEmpty { return 1 }
        guard medio.allSatisfy({ $0.isNumber }), let numero = Int(medio), numero >= 1 else {
            return nil
        }
        return numero
    }

    /// Descriptores de clases cuya cadena de superclases (dentro del DEX)
    /// llega a Landroid/app/Activity; o a algo con "Activity" en el nombre
    /// (AppCompatActivity, FragmentActivity y similares).
    private static func buscarActividades(en dexFiles: [DexFile]) -> [String] {
        var clasesPorNombre: [String: DexClass] = [:]
        for dex in dexFiles {
            for (nombre, clase) in dex.classes where clasesPorNombre[nombre] == nil {
                clasesPorNombre[nombre] = clase
            }
        }
        var actividades: [String] = []
        for dex in dexFiles {
            // Orden alfabético: resultado determinista entre ejecuciones.
            for nombre in dex.classes.keys.sorted() {
                guard !actividades.contains(nombre),
                      let clase = dex.classes[nombre],
                      esActividad(clase, clasesPorNombre: clasesPorNombre) else { continue }
                actividades.append(nombre)
            }
        }
        return actividades
    }

    private static func esActividad(_ clase: DexClass,
                                    clasesPorNombre: [String: DexClass]) -> Bool {
        var visitadas = Set<String>()
        var actual: DexClass? = clase
        while let nodo = actual {
            guard visitadas.insert(nodo.name).inserted,
                  let superclase = nodo.superclass else { return false }
            if superclase == "Landroid/app/Activity;" || superclase.contains("Activity") {
                return true
            }
            actual = clasesPorNombre[superclase]
        }
        return false
    }
}
