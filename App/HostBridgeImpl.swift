import Foundation
import SwiftUI
import UIKit
import AVFoundation
import Network

// MARK: - Puente host (iOS) para el runtime KitKat
//
// Implementa el protocolo HostBridge del núcleo usando servicios reales
// de iOS: red (URLSession + NWPathMonitor), cámara (AVCaptureSession) y
// micrófono (AVAudioRecorder). Los métodos pueden llamarse desde la cola
// de fondo donde corre el código guest; todo el estado publicado se
// actualiza en la cola principal.

final class HostBridgeImpl: NSObject, ObservableObject, HostBridge {

    // MARK: Estado publicado para SwiftUI

    @Published var rootView: HostView?
    @Published var renderVersion: Int = 0
    @Published var toastMessage: String?
    @Published var cameraActive: Bool = false
    @Published var logs: [String] = []
    @Published var networkConnected: Bool = false
    @Published var micLevel: Float = 0

    // Estado de la alerta (AlertDialog guest)
    @Published var alertPresented: Bool = false
    @Published var alertTitle: String = ""
    @Published var alertMessage: String = ""
    @Published var alertPositiveTitle: String = "Aceptar"
    private var alertCallback: (() -> Void)?

    // MARK: Red

    private let pathMonitor = NWPathMonitor()
    private let pathQueue = DispatchQueue(label: "com.dreambyte.kitkatemu.pathmonitor")

    // MARK: Cámara

    let captureSession = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.dreambyte.kitkatemu.camera")
    private let photoOutput = AVCapturePhotoOutput()
    private var sessionConfigured = false
    private var photoDelegate: PhotoCaptureDelegate?

    // MARK: Micrófono

    private var recorder: AVAudioRecorder?
    private(set) var micRecording = false

    // MARK: Toast

    private var toastWorkItem: DispatchWorkItem?

    override init() {
        super.init()
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let connected = path.status == .satisfied
            DispatchQueue.main.async {
                self?.networkConnected = connected
            }
        }
        pathMonitor.start(queue: pathQueue)
    }

    deinit {
        pathMonitor.cancel()
    }

    // MARK: - Utilidades

    private func onMain(_ block: @escaping () -> Void) {
        if Thread.isMainThread {
            block()
        } else {
            DispatchQueue.main.async(execute: block)
        }
    }

    // MARK: - HostBridge: registro y UI

    func log(level: String, tag: String, message: String) {
        let line = "\(level)/\(tag): \(message)"
        onMain { [weak self] in
            guard let self = self else { return }
            self.logs.append(line)
            if self.logs.count > 500 {
                self.logs.removeFirst(self.logs.count - 500)
            }
        }
    }

    func toast(_ message: String, long: Bool) {
        onMain { [weak self] in
            guard let self = self else { return }
            self.toastWorkItem?.cancel()
            self.toastMessage = message
            let seconds: Double = long ? 3.5 : 2.0
            let item = DispatchWorkItem { [weak self] in
                self?.toastMessage = nil
            }
            self.toastWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
        }
    }

    func setContentView(_ root: HostView?) {
        onMain { [weak self] in
            self?.rootView = root
            self?.renderVersion += 1
        }
    }

    func presentAlert(title: String, message: String, positiveTitle: String?,
                      onPositive: (() -> Void)?) {
        onMain { [weak self] in
            guard let self = self else { return }
            self.alertTitle = title
            self.alertMessage = message
            self.alertPositiveTitle = positiveTitle ?? "Aceptar"
            self.alertCallback = onPositive
            self.alertPresented = true
        }
    }

    /// Llamado por la UI al pulsar el botón positivo de la alerta.
    /// El callback es código guest: se ejecuta fuera de la cola principal.
    func handleAlertPositive() {
        let callback = alertCallback
        alertCallback = nil
        if let callback = callback {
            DispatchQueue.global(qos: .userInitiated).async {
                callback()
            }
        }
    }

    func openURL(_ url: String) {
        guard let target = URL(string: url) else {
            log(level: "W", tag: "KitKatEmu", message: "URL no válida: \(url)")
            return
        }
        onMain {
            UIApplication.shared.open(target, options: [:], completionHandler: nil)
        }
    }

    func requestRender() {
        onMain { [weak self] in
            self?.renderVersion += 1
        }
    }

    // MARK: - HostBridge: red real del host

    func isNetworkConnected() -> Bool {
        return networkConnected
    }

    /// Descarga síncrona: bloquea el hilo llamante (la cola guest).
    /// Devuelve (código HTTP, datos); en error, (0, datos vacíos).
    func fetchSync(url: String, method: String) -> (Int, Data) {
        guard let target = URL(string: url) else {
            return (0, Data())
        }
        var request = URLRequest(url: target)
        request.httpMethod = method.isEmpty ? "GET" : method
        request.timeoutInterval = 20

        let semaphore = DispatchSemaphore(value: 0)
        var status = 0
        var payload = Data()

        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            if let http = response as? HTTPURLResponse {
                status = http.statusCode
            }
            if let data = data {
                payload = data
            }
            if error != nil {
                status = 0
                payload = Data()
            }
            semaphore.signal()
        }
        task.resume()
        if semaphore.wait(timeout: .now() + 21) == .timedOut {
            task.cancel()
            return (0, Data())
        }
        return (status, payload)
    }

    // MARK: - HostBridge: cámara real (AVCaptureSession)

    func cameraStartPreview() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            startSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                guard let self = self else { return }
                if granted {
                    self.startSession()
                } else {
                    self.log(level: "W", tag: "KitKatEmu",
                             message: "Permiso de cámara denegado por el usuario.")
                    self.toast("Sin permiso de cámara", long: false)
                }
            }
        default:
            log(level: "W", tag: "KitKatEmu",
                message: "Permiso de cámara denegado; actívalo en Ajustes.")
            toast("Sin permiso de cámara", long: false)
        }
    }

    private func startSession() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            if !self.sessionConfigured {
                self.configureSession()
            }
            if self.sessionConfigured && !self.captureSession.isRunning {
                self.captureSession.startRunning()
            }
            let running = self.captureSession.isRunning
            DispatchQueue.main.async {
                self.cameraActive = running
            }
        }
    }

    /// Debe llamarse en sessionQueue.
    private func configureSession() {
        captureSession.beginConfiguration()
        captureSession.sessionPreset = .photo
        defer { captureSession.commitConfiguration() }

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera,
                                                   for: .video, position: .back)
                ?? AVCaptureDevice.default(for: .video) else {
            log(level: "E", tag: "KitKatEmu", message: "No se encontró ninguna cámara.")
            return
        }
        do {
            let input = try AVCaptureDeviceInput(device: device)
            if captureSession.canAddInput(input) {
                captureSession.addInput(input)
            }
        } catch {
            log(level: "E", tag: "KitKatEmu",
                message: "No se pudo abrir la cámara: \(error.localizedDescription)")
            return
        }
        if captureSession.canAddOutput(photoOutput) {
            captureSession.addOutput(photoOutput)
        }
        sessionConfigured = true
    }

    func cameraStopPreview() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            if self.captureSession.isRunning {
                self.captureSession.stopRunning()
            }
            DispatchQueue.main.async {
                self.cameraActive = false
            }
        }
    }

    func cameraTakePicture(completion: @escaping (Data?) -> Void) {
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
            log(level: "W", tag: "KitKatEmu",
                message: "takePicture sin permiso de cámara.")
            completion(nil)
            return
        }
        sessionQueue.async { [weak self] in
            guard let self = self else {
                completion(nil)
                return
            }
            if !self.sessionConfigured {
                self.configureSession()
            }
            guard self.sessionConfigured else {
                completion(nil)
                return
            }
            if !self.captureSession.isRunning {
                self.captureSession.startRunning()
                DispatchQueue.main.async {
                    self.cameraActive = self.captureSession.isRunning
                }
            }
            let settings = AVCapturePhotoSettings()
            let delegate = PhotoCaptureDelegate { [weak self] data in
                completion(data)
                self?.photoDelegate = nil
            }
            self.photoDelegate = delegate
            self.photoOutput.capturePhoto(with: settings, delegate: delegate)
        }
    }

    // MARK: - HostBridge: micrófono real (AVAudioRecorder)

    @discardableResult
    func micStart(fileName: String) -> Bool {
        let session = AVAudioSession.sharedInstance()
        switch session.recordPermission {
        case .granted:
            break
        case .undetermined:
            session.requestRecordPermission { [weak self] granted in
                if !granted {
                    self?.log(level: "W", tag: "KitKatEmu",
                              message: "Permiso de micrófono denegado por el usuario.")
                }
            }
            log(level: "W", tag: "KitKatEmu",
                message: "Pidiendo permiso de micrófono; vuelve a intentarlo.")
            return false
        default:
            log(level: "W", tag: "KitKatEmu",
                message: "Permiso de micrófono denegado; actívalo en Ajustes.")
            return false
        }

        do {
            try session.setCategory(.playAndRecord, mode: .default,
                                    options: [.defaultToSpeaker])
            try session.setActive(true)
        } catch {
            log(level: "E", tag: "KitKatEmu",
                message: "No se pudo activar el audio: \(error.localizedDescription)")
            return false
        }

        let documents = FileManager.default.urls(for: .documentDirectory,
                                                 in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let safeName = fileName.isEmpty ? "grabacion.m4a" : fileName
        let url = documents.appendingPathComponent(safeName)

        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44100.0,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue
        ]
        do {
            let newRecorder = try AVAudioRecorder(url: url, settings: settings)
            newRecorder.isMeteringEnabled = true
            guard newRecorder.record() else {
                log(level: "E", tag: "KitKatEmu",
                    message: "AVAudioRecorder no pudo empezar a grabar.")
                return false
            }
            recorder = newRecorder
            micRecording = true
            log(level: "I", tag: "KitKatEmu",
                message: "Grabando micrófono en \(safeName)")
            return true
        } catch {
            log(level: "E", tag: "KitKatEmu",
                message: "No se pudo grabar: \(error.localizedDescription)")
            return false
        }
    }

    func micStop() {
        recorder?.stop()
        recorder = nil
        micRecording = false
        onMain { [weak self] in
            self?.micLevel = 0
        }
        try? AVAudioSession.sharedInstance().setActive(false,
                                                       options: .notifyOthersOnDeactivation)
    }

    /// Amplitud estilo MediaRecorder.getMaxAmplitude(): 0...32767.
    func micAmplitude() -> Int32 {
        guard let recorder = recorder, recorder.isRecording else {
            return 0
        }
        recorder.updateMeters()
        let decibels = recorder.averagePower(forChannel: 0)
        let amplitude: Int32
        if decibels <= -160 {
            amplitude = 0
        } else {
            let linear = pow(10.0, Double(decibels) / 20.0)
            amplitude = Int32(min(32767.0, max(0.0, linear * 32767.0)))
        }
        let level = Float(amplitude) / 32767.0
        onMain { [weak self] in
            self?.micLevel = level
        }
        return amplitude
    }
}

// MARK: - Delegado de captura fotográfica

private final class PhotoCaptureDelegate: NSObject, AVCapturePhotoCaptureDelegate {
    private let completion: (Data?) -> Void

    init(completion: @escaping (Data?) -> Void) {
        self.completion = completion
    }

    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishProcessingPhoto photo: AVCapturePhoto,
                     error: Error?) {
        if error != nil {
            completion(nil)
            return
        }
        completion(photo.fileDataRepresentation())
    }
}

// MARK: - Vista previa de cámara para SwiftUI

struct CameraPreviewView: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewUIView {
        let view = PreviewUIView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        view.backgroundColor = .black
        return view
    }

    func updateUIView(_ uiView: PreviewUIView, context: Context) {
        if uiView.previewLayer.session !== session {
            uiView.previewLayer.session = session
        }
    }

    final class PreviewUIView: UIView {
        override class var layerClass: AnyClass {
            return AVCaptureVideoPreviewLayer.self
        }

        var previewLayer: AVCaptureVideoPreviewLayer {
            return layer as! AVCaptureVideoPreviewLayer
        }
    }
}
