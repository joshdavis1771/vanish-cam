import AppKit
import AVFoundation
import CoreImage
import Foundation
import SwiftUI

private let demoID = "vanish.demo"

struct CameraChoice: Identifiable {
    let id: String
    let name: String
}

final class Camera: ObservableObject {
    @Published private(set) var preview: CGImage?
    @Published private(set) var state = CaptureState()
    @Published private(set) var outputStatus = "Starting local feed…"
    @Published private(set) var cameraError: String?
    @Published private(set) var choices = [CameraChoice]()
    @Published var selectedID = ""
    @Published private(set) var shortcutAvailable = true
    @Published private(set) var shortcut = Shortcut()
    @Published var shortcutDraft = Shortcut()
    @Published var showShortcut = false
    @Published private(set) var shortcutError: String?
    @Published private(set) var copied = false
    @Published var showSetup = false

    private let engine: CaptureEngine
    private var permissionRequest = 0
    private var hotKey: HotKey?
    private let shortcutPreference = "vanishShortcut"
    private var copyReset: DispatchWorkItem?

    init() {
        let output = OutputServer()
        engine = CaptureEngine(output: output)
        engine.onImage = { [weak self] in self?.preview = $0 }
        engine.onState = { [weak self] in self?.state = $0 }
        engine.onError = { [weak self] in self?.cameraError = $0 }
        output.start { [weak self] status in
            DispatchQueue.main.async { self?.outputStatus = status }
        }
        refreshCameras()
        if CommandLine.arguments.contains("--demo") {
            selectedID = demoID
            start()
        }
    }

    func registerShortcut() {
        guard hotKey == nil else { return }
        if let data = UserDefaults.standard.data(forKey: shortcutPreference),
           let saved = try? JSONDecoder().decode(Shortcut.self, from: data), saved.isValid {
            shortcut = saved
        }
        let key = HotKey { [weak self] in
            guard let self, !self.showShortcut, !self.showSetup else { return }
            self.toggle()
        }
        shortcutAvailable = key.register(shortcut)
        hotKey = key
    }

    func editShortcut() {
        shortcutDraft = shortcut
        shortcutError = nil
        showShortcut = true
    }

    func resetShortcutDraft() {
        shortcutDraft = Shortcut()
        shortcutError = nil
    }

    func saveShortcut() {
        guard shortcutDraft.isValid else {
            shortcutError = "Choose Control, Option, or Command with a letter or number, or choose an F-key."
            return
        }
        guard let data = try? JSONEncoder().encode(shortcutDraft) else { return }
        guard hotKey?.register(shortcutDraft) == true else {
            shortcutError = "That shortcut is unavailable. Choose another combination."
            return
        }
        UserDefaults.standard.set(data, forKey: shortcutPreference)
        shortcut = shortcutDraft
        shortcutAvailable = true
        showShortcut = false
    }

    func copyAddress() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(OutputServer.address, forType: .string)
        copied = true
        copyReset?.cancel()
        let reset = DispatchWorkItem { [weak self] in self?.copied = false }
        copyReset = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: reset)
    }

    func refreshCameras() {
        let devices = Self.devices()
        choices = devices.map { CameraChoice(id: $0.uniqueID, name: $0.localizedName) }
        choices.append(CameraChoice(id: demoID, name: "Demo room"))
        if !choices.contains(where: { $0.id == selectedID }) {
            selectedID = AVCaptureDevice.default(for: .video)
                .flatMap { device in devices.first(where: { $0.uniqueID == device.uniqueID })?.uniqueID }
                ?? choices.first?.id ?? demoID
        }
    }

    func start() {
        permissionRequest += 1
        let request = permissionRequest
        let selection = selectedID
        let needsPermission = selection != demoID
        cameraError = nil
        guard needsPermission else {
            engine.start(device: nil)
            return
        }

        let connect = { [weak self] (allowed: Bool) in
            guard let self, self.permissionRequest == request else { return }
            guard allowed else {
                self.cameraError = "Allow Vanish Cam in System Settings → Privacy & Security → Camera, then try again."
                return
            }
            guard let device = Self.devices().first(where: { $0.uniqueID == selection }) else {
                self.refreshCameras()
                self.cameraError = "The selected camera disconnected. Choose an available camera and try again."
                return
            }
            self.engine.start(device: device)
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: connect(true)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { allowed in
                DispatchQueue.main.async { connect(allowed) }
            }
        default: connect(false)
        }
    }

    func stop() {
        permissionRequest += 1
        engine.stop()
    }

    func saveRoom() { engine.saveRoom() }
    func toggle() { engine.toggle() }

    private static func devices() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
                                         mediaType: .video, position: .unspecified).devices.filter {
            !$0.localizedName.localizedCaseInsensitiveContains("OBS Virtual Camera")
        }
    }
}

struct CaptureState: Equatable {
    var active = false
    var hasFrame = false
    var demo = false
    var hasRoom = false
    var hidden = false
    var transitioning = false
    var countdown: Int?
}

final class CaptureEngine: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private struct Animation {
        let start: Double
        let hiding: Bool
        let foreground: CGImage
        let silhouette: Teleport.Silhouette?
    }

    var onImage: ((CGImage) -> Void)?
    var onState: ((CaptureState) -> Void)?
    var onError: ((String?) -> Void)?

    private let queue = DispatchQueue(label: "Vanish.camera", qos: .userInteractive)
    private let output: OutputServer
    private let session = AVCaptureSession()
    private let video = AVCaptureVideoDataOutput()
    private let ci = CIContext(options: [.cacheIntermediates: false])
    private let standby = Teleport.standby()
    private var timer: DispatchSourceTimer?
    private var latest: CGImage?
    private var room: CGImage?
    private var savedAt: Double?
    private var animation: Animation?
    private var shown: CGImage?
    private var state = CaptureState()
    private var publishedState = CaptureState()
    private var observers = [NSObjectProtocol]()
    private let previewLock = NSLock()
    private var previewPending = false

    init(output: OutputServer) {
        self.output = output
        super.init()
        video.alwaysDiscardsLateVideoFrames = true
        video.setSampleBufferDelegate(self, queue: queue)
        video.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]

        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(33), leeway: .milliseconds(3))
        timer.setEventHandler { [weak self] in self?.render() }
        self.timer = timer
        timer.resume()

        for name in [AVCaptureSession.runtimeErrorNotification, AVCaptureSession.wasInterruptedNotification] {
            let observer = NotificationCenter.default.addObserver(forName: name, object: session, queue: nil) { [weak self] _ in
                guard let self else { return }
                self.queue.async {
                    guard self.state.active, !self.state.demo else { return }
                    self.reset()
                    self.report("The camera became unavailable. Reconnect it or close other camera apps, then try again.")
                }
            }
            observers.append(observer)
        }
    }

    deinit {
        timer?.cancel()
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    func start(device: AVCaptureDevice?) {
        queue.async {
            self.reset()
            guard let device else {
                self.state.active = true
                self.state.demo = true
                self.latest = Teleport.demoRoom(occupied: true)
                self.publish()
                return
            }
            do {
                let input = try AVCaptureDeviceInput(device: device)
                guard self.configure(input) else {
                    self.report("This camera couldn’t be configured. Try another camera.")
                    return
                }
                self.state.active = true
                self.publish()
                self.session.startRunning()
                if !self.session.isRunning {
                    self.reset()
                    self.report("The camera couldn’t start. Check whether another app is using it.")
                }
            } catch {
                self.report("Couldn’t open the camera. \(error.localizedDescription)")
            }
        }
    }

    private func configure(_ input: AVCaptureDeviceInput) -> Bool {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        for existing in session.inputs { session.removeInput(existing) }
        if session.outputs.isEmpty {
            guard session.canAddOutput(video) else { return false }
            session.addOutput(video)
        }
        guard session.canAddInput(input) else { return false }
        session.addInput(input)
        if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
        return true
    }

    func stop() { queue.async { self.reset() } }

    private func reset() {
        if session.isRunning { session.stopRunning() }
        latest = nil
        room = nil
        savedAt = nil
        animation = nil
        state = CaptureState()
        publish()
    }

    func saveRoom() {
        queue.async {
            guard self.state.active, self.latest != nil, self.animation == nil,
                  !self.state.hidden, self.savedAt == nil else { return }
            if self.state.demo {
                self.room = Teleport.demoRoom(occupied: false)
                self.state.hasRoom = self.room != nil
            } else {
                self.savedAt = ProcessInfo.processInfo.systemUptime + 4
                self.state.countdown = 4
            }
            self.publish()
        }
    }

    func toggle() {
        queue.async {
            guard self.state.active, let foreground = self.latest, let room = self.room,
                  self.savedAt == nil, self.animation == nil else { return }
            let silhouette = Teleport.difference(foreground, from: room)
            self.animation = Animation(start: ProcessInfo.processInfo.systemUptime,
                                       hiding: !self.state.hidden, foreground: foreground, silhouette: silhouette)
            self.state.transitioning = true
            self.publish()
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard state.active, !state.demo, let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let source = CIImage(cvPixelBuffer: pixelBuffer)
        let extent = source.extent
        let scale = max(CGFloat(Teleport.width) / extent.width, CGFloat(Teleport.height) / extent.height)
        let scaled = source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let crop = CGRect(x: scaled.extent.midX - Teleport.bounds.midX,
                          y: scaled.extent.midY - Teleport.bounds.midY,
                          width: Teleport.bounds.width, height: Teleport.bounds.height)
        latest = ci.createCGImage(scaled, from: crop)
    }

    private func render() {
        let now = ProcessInfo.processInfo.systemUptime
        if let savedAt {
            let left = Int(ceil(savedAt - now))
            if left > 0 {
                state.countdown = left
            } else {
                room = latest
                state.hasRoom = room != nil
                state.countdown = nil
                self.savedAt = nil
            }
        }

        let image: CGImage?
        if let animation, let room {
            let progress = min(1, (now - animation.start) / Teleport.duration)
            if progress >= 1 {
                self.animation = nil
                state.hidden = animation.hiding
                state.transitioning = false
                image = state.hidden ? room : latest
            } else {
                let amount = animation.hiding ? progress : 1 - progress
                image = Teleport.transition(live: animation.foreground, plate: room,
                                            silhouette: animation.silhouette, amount: amount)
            }
        } else {
            image = state.hidden ? room : (latest ?? standby)
        }
        state.hasFrame = latest != nil
        publish()
        guard let image else { return }
        output.offer(image)
        guard image !== shown else { return }
        previewLock.lock()
        guard !previewPending else {
            previewLock.unlock()
            return
        }
        previewPending = true
        previewLock.unlock()
        shown = image
        DispatchQueue.main.async {
            self.onImage?(image)
            self.previewLock.lock()
            self.previewPending = false
            self.previewLock.unlock()
        }
    }

    private func publish() {
        guard publishedState != state else { return }
        publishedState = state
        let newState = state
        DispatchQueue.main.async { self.onState?(newState) }
    }

    private func report(_ message: String) {
        DispatchQueue.main.async { self.onError?(message) }
    }
}
