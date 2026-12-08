import Foundation
@preconcurrency import AVFoundation
import CoreMedia
import CoreVideo
import Combine

// All capture state is confined to one serial queue; UI updates are delivered on main.
final class MotionCamera: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    @Published private(set) var status = "Camera off"
    @Published private(set) var ready = false
    @Published private(set) var motion = 0.0
    @Published private(set) var lastMotion = Date.distantPast

    private let queue = DispatchQueue(label: "PhoenixFrame.camera", qos: .userInitiated)
    private let session = AVCaptureSession()
    private var configured = false
    private var wanted = false
    private var threshold = 0.065
    private var previous = [UInt8]()
    private var lastSample = 0.0
    private var ignoreUntil = 0.0
    private var generation = 0
    private var observers = [NSObjectProtocol]()

    override init() {
        super.init()
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: nil) { [weak self] _ in
            guard let self else { return }
            self.queue.async {
                if self.wanted { self.publish("Camera interrupted — keep app in foreground", ready: false) }
            }
        })
        observers.append(center.addObserver(forName: AVCaptureSession.interruptionEndedNotification, object: session, queue: nil) { [weak self] _ in
            guard let self else { return }
            self.queue.async { if self.wanted { self.configureAndRun() } }
        })
        observers.append(center.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil) { [weak self] _ in
            guard let self else { return }
            self.queue.async {
                if self.wanted { self.publish("Camera error — stop and restart frame", ready: false) }
            }
        })
    }

    deinit { observers.forEach { NotificationCenter.default.removeObserver($0) } }

    func start(sensitivity: Double) {
        queue.async {
            self.threshold = sensitivity
            guard !self.wanted else { return }
            self.wanted = true
            self.generation += 1
            let token = self.generation
            self.publish("Starting camera…", ready: false)
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized: self.configureAndRun()
            case .notDetermined:
                AVCaptureDevice.requestAccess(for: .video) { granted in
                    self.queue.async {
                        guard self.wanted, self.generation == token else { return }
                        if granted { self.configureAndRun() }
                        else { self.publish("Camera permission denied — enable in Settings", ready: false) }
                    }
                }
            default: self.publish("Camera permission denied — enable in Settings", ready: false)
            }
        }
    }

    func stop() {
        queue.async {
            self.wanted = false
            self.generation += 1
            if self.session.isRunning { self.session.stopRunning() }
            self.previous.removeAll()
            self.publish("Camera off", ready: false)
        }
    }

    func suppressMotion(for seconds: Double) {
        queue.async {
            self.ignoreUntil = ProcessInfo.processInfo.systemUptime + seconds
            self.previous.removeAll()
        }
    }

    private func publish(_ message: String, ready: Bool) {
        DispatchQueue.main.async {
            self.status = message
            self.ready = ready
            if !ready { self.motion = 0 }
        }
    }

    private func configureAndRun() {
        guard wanted else { return }
        if !configured {
            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
                  let input = try? AVCaptureDeviceInput(device: device) else {
                publish("Front camera unavailable", ready: false); return
            }
            let output = AVCaptureVideoDataOutput()
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: queue)
            session.beginConfiguration()
            if session.canSetSessionPreset(.medium) { session.sessionPreset = .medium }
            guard session.canAddInput(input) else {
                session.commitConfiguration(); publish("Cannot add camera input", ready: false); return
            }
            session.addInput(input)
            guard session.canAddOutput(output) else {
                session.removeInput(input); session.commitConfiguration()
                publish("Cannot add camera output", ready: false); return
            }
            session.addOutput(output)
            session.commitConfiguration()
            configured = true
        }
        previous.removeAll()
        lastSample = 0
        ignoreUntil = ProcessInfo.processInfo.systemUptime + 1.0
        if !session.isRunning { session.startRunning() }
        publish(session.isRunning ? "Camera ready" : "Camera failed to start", ready: session.isRunning)
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = ProcessInfo.processInfo.systemUptime
        guard wanted, now - lastSample >= 0.20 else { return }
        lastSample = now
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer), CVPixelBufferGetPlaneCount(buffer) > 0,
              CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) else { return }
        let w = CVPixelBufferGetWidthOfPlane(buffer, 0)
        let h = CVPixelBufferGetHeightOfPlane(buffer, 0)
        let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        guard w > 0, h > 0 else { return }
        let pixels = base.assumingMemoryBound(to: UInt8.self)
        var frame = [UInt8]()
        frame.reserveCapacity(768)
        for y in 0..<24 {
            for x in 0..<32 { frame.append(pixels[(y * h / 24) * stride + x * w / 32]) }
        }
        defer { previous = frame }
        guard previous.count == frame.count, now >= ignoreUntil else { return }
        // Median signed shift compensates for global exposure changes.
        let score = MotionMath.score(current: frame, previous: previous)
        let detected = score >= threshold
        DispatchQueue.main.async {
            self.motion = score
            if detected { self.lastMotion = Date() }
        }
    }
}
