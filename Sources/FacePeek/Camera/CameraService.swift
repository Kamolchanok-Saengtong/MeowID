import AVFoundation
import CoreImage
import os

/// What one checked camera frame told us.
struct ScanUpdate: Sendable {
    enum Outcome: Sendable {
        case recognized(score: Double)
        case learned(KnownFace)
    }

    var reading: FaceReading?
    var xray: XRayImage?
    /// How many hearts to fill.
    var progress = 0
    /// Similarity of the newest look at the face, when comparing.
    var score: Double?
    var learnStep: LearnSession.Step?
    /// The face matches; only a blink is missing.
    var needsBlink = false
    /// Set once, on the frame that finishes the job.
    var outcome: Outcome?
}

/// Owns the webcam and scans the closest face. Frames are looked at in memory
/// and thrown away; nothing is saved. All work happens on `queue`, which makes
/// this safe to share.
final class CameraService: NSObject, @unchecked Sendable {
    enum Job: Sendable {
        case recognize(ScanSession, KnownFace, BlinkDetector = BlinkDetector())
        case learn(LearnSession)
    }
    enum CameraError: Error { case noCamera, cannotUseCamera }

    static let secondsBetweenChecks = 0.1
    /// Blinks are quick, so look more often while recognizing.
    static let secondsBetweenBlinkChecks = 0.05
    /// Spacing the samples out gives slightly different looks at the face.
    static let secondsBetweenSamples = 0.25

    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "FacePeek.camera")
    private let onUpdate: @Sendable (ScanUpdate) -> Void
    private let log = Logger(subsystem: "com.facepeek.app", category: "camera")
    private var isConfigured = false
    private var lastCheck = -Double.infinity
    private var lastSample = -Double.infinity

    // These exist only while scanning, so their memory is freed afterwards.
    private var job: Job?
    private var hasBlinked = false
    private var narrowest = 1.0
    private var encoder: FaceEncoder?
    private var context: CIContext?

    init(onUpdate: @escaping @Sendable (ScanUpdate) -> Void) {
        self.onUpdate = onUpdate
    }

    func start(_ job: Job, onFailure: @escaping @Sendable () -> Void) {
        queue.async { [self] in
            do {
                if !isConfigured { try configure() }
                try begin(job)
                if !session.isRunning {
                    session.startRunning()
                    log.notice("camera on")
                }
            } catch {
                log.error("camera failed: \(String(describing: error), privacy: .public)")
                onFailure()
            }
        }
    }

    func skipLearnStep() {
        queue.async { [self] in
            guard case .learn(var learn) = job else { return }
            learn.skip()
            job = .learn(learn)
        }
    }

    func stop() {
        queue.async { [self] in
            if case .recognize = job {
                log.notice("stopped before a match, eyes narrowed to \(self.narrowest, format: .fixed(precision: 2), privacy: .public)")
            }
            endJob()
            guard session.isRunning else { return }
            session.stopRunning()
            log.notice("camera off")
        }
    }

    private func begin(_ newJob: Job) throws {
        encoder = try FaceEncoder.bundled()
        context = CIContext(options: [.cacheIntermediates: false])
        job = newJob
        hasBlinked = false
        narrowest = 1
    }

    private func endJob() {
        job = nil
        encoder = nil
        context = nil
    }

    private func configure() throws {
        // Prefer the Mac's own camera, so a nearby iPhone isn't picked by surprise.
        let builtIn = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera], mediaType: .video, position: .unspecified
        ).devices.first
        guard let camera = builtIn ?? AVCaptureDevice.default(for: .video) else { throw CameraError.noCamera }
        let input = try AVCaptureDeviceInput(device: camera)
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)

        session.beginConfiguration()
        defer { session.commitConfiguration() }
        guard session.canAddInput(input), session.canAddOutput(output) else { throw CameraError.cannotUseCamera }
        if session.canSetSessionPreset(.vga640x480) { session.sessionPreset = .vga640x480 }
        session.addInput(input)
        session.addOutput(output)
        isConfigured = true
    }

    private func interval(for job: Job) -> Double {
        if case .recognize = job { Self.secondsBetweenBlinkChecks } else { Self.secondsBetweenChecks }
    }

    private func check(_ frame: CVPixelBuffer, time: Double) throws {
        guard let job, let encoder, let context else { return }
        let reading = try FaceReader.read(frame)
        var update = ScanUpdate(reading: reading)
        let sampleIsDue = abs(time - lastSample) >= Self.secondsBetweenSamples

        func embedding(_ reading: FaceReading) throws -> Embedding? {
            guard let face = FaceAligner.align(frame, points: reading.points, using: context) else { return nil }
            lastSample = time
            return try encoder.embedding(for: face)
        }

        switch job {
        case .recognize(var scan, let known, var blink):
            if let reading, reading.problem == nil {
                update.xray = XRayRenderer.render(frame, using: context)
                let blinked = blink.add(openness: reading.eyeOpenness, angles: reading.angles, time: time)
                // Always look at the face right after a blink: the one who
                // blinked must be the owner, not someone holding a photo.
                if sampleIsDue || blinked, let face = try embedding(reading) {
                    let score = known.score(face)
                    update.score = score
                    scan.add(face)
                    if blinked && score >= known.strictness { hasBlinked = true }
                }
            } else {
                scan.miss()
                blink = BlinkDetector()
                hasBlinked = false
            }
            update.progress = scan.samples.count
            if let result = scan.result {
                let score = known.score(result)
                let matches = score >= known.strictness
                update.needsBlink = matches && !hasBlinked
                if !update.needsBlink {
                    update.outcome = .recognized(score: score)
                    log.notice("compared, score \(score, format: .fixed(precision: 3), privacy: .public), eyes narrowed to \(blink.narrowest, format: .fixed(precision: 2), privacy: .public)")
                }
            }
            narrowest = blink.narrowest
            self.job = .recognize(scan, known, blink)
        case .learn(var learn):
            if let reading, reading.problem != .tooFar {
                update.xray = XRayRenderer.render(frame, using: context)
                learn.countCheck()
                if sampleIsDue, learn.accepts(reading.angles), let face = try embedding(reading) {
                    learn.add(face, angles: reading.angles)
                }
            }
            if case .learn(let before) = job, before.stepIndex != learn.stepIndex, let angles = reading?.angles {
                log.notice("angle \(learn.stepIndex) done: turn \(angles.yaw, format: .fixed(precision: 2), privacy: .public) nod \(angles.pitch, format: .fixed(precision: 2), privacy: .public) tilt \(angles.roll, format: .fixed(precision: 2), privacy: .public)")
            }
            update.progress = learn.stepIndex
            update.learnStep = learn.step
            if let known = learn.result {
                update.outcome = .learned(known)
                log.notice("learned \(known.angles.count) angles")
            }
            self.job = .learn(learn)
        }
        onUpdate(update)
        if update.outcome != nil { endJob() }
    }
}

extension CameraService: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
        guard let job, abs(time - lastCheck) >= interval(for: job),
              let frame = CMSampleBufferGetImageBuffer(sample) else { return }
        lastCheck = time
        do {
            try autoreleasepool { try check(frame, time: time) }
        } catch {
            log.error("face check failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
