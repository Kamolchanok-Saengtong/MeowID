import AVFoundation
import Observation
import os

/// Decides what the window shows. The camera runs only between `open` and `close`.
@MainActor
@Observable
final class CameraModel {
    enum Status {
        case off, waitingForPermission, denied, failed
        /// No saved face yet (or it can't be read any more).
        case needsFace
        case learning, scanning
        case learned, welcome, stranger
        /// Nobody was recognized in time, so the camera is off again.
        case timedOut
        /// Reached only through Touch ID.
        case settings
    }

    /// Seconds before an unfinished scan gives up and turns the camera off.
    static let patience = 10.0
    /// How long the tick shows before the locked app opens. The island says hello meanwhile.
    static let welcomeTime = 0.9

    private(set) var status: Status = .off
    /// The locked app waiting behind this window, if any.
    private(set) var waitingApp: LockableApp?
    @ObservationIgnored var onRelease: (LockableApp) -> Void = { _ in }
    /// True while the pink cover is up after the Mac started.
    private(set) var isGreeting = false
    /// Takes the cover away: recognized, skipped, or it couldn't scan at all.
    @ObservationIgnored var onGreeted: () -> Void = {}
    @ObservationIgnored var onWelcome: () -> Void = {}
    @ObservationIgnored var onLearned: () -> Void = {}
    @ObservationIgnored private var timer: Task<Void, Never>?
    private(set) var reading: FaceReading?
    private(set) var xray: XRayImage?
    private(set) var progress = 0
    private(set) var score: Double?
    private(set) var learnStep: LearnSession.Step?
    private(set) var needsBlink = false
    private(set) var finishedAt: Date?
    var name: String { didSet { defaults.set(name, forKey: "name") } }
    /// The score needed to count as the owner. Changes only on the setup and
    /// settings screens, and is stored by `saveSettings`.
    var strictness = KnownFace.defaultStrictness

    @ObservationIgnored private var known: KnownFace?
    @ObservationIgnored private let memory: FaceMemory
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let log = Logger(subsystem: "com.facepeek.app", category: "face")
    @ObservationIgnored private(set) lazy var camera = CameraService { [weak self] update in
        Task { @MainActor in self?.apply(update) }
    }
    @ObservationIgnored private var isOpen = false
    private var missedBlink = false

    init(memory: FaceMemory = .standard, defaults: UserDefaults = .standard) {
        self.memory = memory
        self.defaults = defaults
        name = defaults.string(forKey: "name") ?? "friend"
    }

    var isCameraOn: Bool {
        [.learning, .scanning, .learned, .welcome, .stranger, .settings].contains(status)
    }

    var heartCount: Int { status == .learning || status == .learned ? LearnSession.Step.allCases.count : ScanSession.samplesNeeded }

    var message: String {
        switch status {
        case .off: "camera is off"
        case .waitingForPermission: "please click Allow"
        case .denied: "i can't use the camera"
        case .failed: "something went wrong"
        case .needsFace: memory.exists ? "please teach me again" : "teach me your face"
        case .learned: "got it! how strict am i?"
        case .settings: "settings"
        case .timedOut: missedBlink ? "i didn't see a blink" : "nobody there?"
        case .welcome: waitingApp.map { "opening \($0.name)..." } ?? "it's really you!"
        case .stranger: "who are you?"
        case .learning:
            reading == nil ? "show me your face"
                : reading?.problem == .tooFar ? "come a little closer"
                : (learnStep ?? .straight).instruction
        case .scanning:
            switch (reading, reading?.problem) {
            case (nil, _): waitingApp.map { "\($0.name) is locked" } ?? "show me your face"
            case (_, .tooFar): "come a little closer"
            case (_, .turnedAway): "look at the camera"
            default: needsBlink ? "now blink!" : "scanning... hold still"
            }
        }
    }

    /// The cover only appears when a scan can really work.
    var canGreet: Bool { AVCaptureDevice.authorizationStatus(for: .video) == .authorized && (try? memory.load()) != nil }

    func open(unlocking app: LockableApp? = nil, greeting: Bool = false) {
        if let app { waitingApp = app }
        if greeting { isGreeting = true }
        if isOpen {
            // Opening the locked app again restarts a scan that already ended.
            if let app, status == .welcome, let finishedAt, -finishedAt.timeIntervalSinceNow < 5 {
                // Recognized a moment ago, so there is no need to scan twice.
                after(max(0, Self.welcomeTime + finishedAt.timeIntervalSinceNow)) { [weak self] in self?.onRelease(app) }
            } else if app != nil || greeting, [.timedOut, .stranger, .welcome, .settings].contains(status) {
                scan()
            }
            return
        }
        isOpen = true
        status = .waitingForPermission
        Task {
            let allowed = await AVCaptureDevice.requestAccess(for: .video)
            // The window may have been closed while macOS was asking.
            guard isOpen else { return }
            guard allowed else {
                status = .denied
                if isGreeting { onGreeted() }
                return
            }
            loadFace()
            if known == nil {
                reset(to: .needsFace)
                if isGreeting { onGreeted() }
            } else {
                scan()
            }
        }
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        camera.stop()
        known = nil
        waitingApp = nil
        isGreeting = false
        reset(to: .off)
    }

    func scan() {
        guard isOpen, let known else { return }
        reset(to: .scanning)
        camera.start(.recognize(ScanSession(), known), onFailure: failed)
        giveUpLater()
    }

    /// Always needs Touch ID, even with no saved face. Otherwise someone could
    /// delete the saved file and teach FacePeek their own face.
    func learn() {
        Task {
            guard await isOwner(reason: "teach FacePeek a face") else { return }
            reset(to: .learning)
            learnStep = .straight
            camera.start(.learn(LearnSession()), onFailure: failed)
        }
    }

    func openSettings() {
        guard known != nil else { return }
        Task {
            guard await isOwner(reason: "change FacePeek's settings") else { return }
            reset(to: .settings)
        }
    }

    func saveSettingsAndScan() {
        guard status == .learned || status == .settings, var face = known else { return }
        face.setStrictness(strictness)
        if face != known {
            do {
                try memory.save(face)
                known = face
            } catch {
                log.error("saving failed: \(String(describing: error), privacy: .public)")
                fail()
                return
            }
        }
        scan()
    }

    /// The backup, so the owner is never locked out of their own apps.
    func unlockWithTouchID() {
        guard let app = waitingApp else {
            guard isGreeting else { return }
            Task {
                if await isOwner(reason: "say hello"), isGreeting {
                    onWelcome()
                    onGreeted()
                }
            }
            return
        }
        Task {
            if await isOwner(reason: "open \(app.name)"), waitingApp == app {
                onWelcome()
                onRelease(app)
            }
        }
    }

    private func after(_ seconds: Double, _ action: @escaping @MainActor () -> Void) {
        timer?.cancel()
        timer = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { action() }
        }
    }

    private func giveUpLater() {
        after(Self.patience) { [weak self] in
            guard let self, status == .scanning || status == .stranger else { return }
            camera.stop()
            let waited = needsBlink
            reset(to: .timedOut)
            missedBlink = waited
        }
    }

    private func isOwner(reason: String) async -> Bool {
        guard isOpen else { return false }
        return await OwnerCheck.confirm(reason) && isOpen
    }

    func skipLearnStep() { camera.skipLearnStep() }

    private var failed: @Sendable () -> Void {
        { [weak self] in Task { @MainActor in self?.fail() } }
    }

    private func fail() {
        if isOpen { reset(to: .failed) }
    }

    private func loadFace() {
        guard memory.exists else { return }
        do {
            known = try memory.load()
            strictness = known?.strictness ?? KnownFace.defaultStrictness
        } catch {
            log.notice("saved face can't be read: \(String(describing: error), privacy: .public)")
        }
    }

    private func reset(to newStatus: Status) {
        timer?.cancel()
        status = newStatus
        reading = nil
        xray = nil
        progress = 0
        score = nil
        learnStep = nil
        needsBlink = false
        missedBlink = false
        finishedAt = nil
    }

    private func apply(_ update: ScanUpdate) {
        guard isOpen, status == .scanning || status == .learning else { return }
        reading = update.reading
        xray = update.xray
        progress = update.progress
        if let newest = update.score { score = newest }
        learnStep = update.learnStep
        if update.needsBlink != needsBlink {
            needsBlink = update.needsBlink
            // A fresh 10 seconds to blink.
            if needsBlink { giveUpLater() }
        }
        switch update.outcome {
        case .recognized(let final):
            score = final
            finish(final >= (known?.strictness ?? 1) ? .welcome : .stranger)
        case .learned(let face):
            do {
                try memory.save(face)
                known = face
                strictness = face.strictness
                finish(.learned)
                onLearned()
            } catch {
                log.error("saving failed: \(String(describing: error), privacy: .public)")
                fail()
            }
        case nil:
            break
        }
    }

    private func finish(_ result: Status) {
        status = result
        finishedAt = Date()
        timer?.cancel()
        if result == .stranger { giveUpLater() }
        if result == .welcome { onWelcome() }
        if result == .welcome, let app = waitingApp {
            // Leave a moment to enjoy the tick.
            after(Self.welcomeTime) { [weak self] in self?.onRelease(app) }
        } else if result == .welcome, isGreeting {
            after(Self.welcomeTime) { [weak self] in self?.onGreeted() }
        }
    }
}
