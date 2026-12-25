import SwiftUI

struct CameraView: View {
    let model: CameraModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 10) {
            screen
                .frame(width: 240, height: 180)
                .overlay(alignment: .top) { if isChoosing { settings } }
                .clipShape(PixelBox(step: 4))
                .padding(4)
                .background(PixelBox(step: 4).fill(Theme.pink))
            ScanPanel(message: model.message, isHappy: model.status == .welcome || model.status == .learned,
                      hearts: model.heartCount, filled: model.progress, score: model.finishedAt == nil ? nil : model.score,
                      threshold: model.strictness)
            actions
        }
        .padding([.horizontal, .bottom], 14)
        .background(Theme.background)
    }

    /// Shown right after teaching, or later behind Touch ID.
    private var isChoosing: Bool { model.status == .learned || model.status == .settings }

    private var settings: some View {
        @Bindable var model = model
        return VStack(spacing: 6) {
            HStack(spacing: 8) {
                Text("name")
                TextField("name", text: $model.name).textFieldStyle(.plain).foregroundStyle(Theme.text)
                    .padding(4).background(PixelBox(step: 2).fill(Theme.background))
            }
            HStack(spacing: 8) {
                Text("strict")
                Slider(value: $model.strictness, in: KnownFace.strictnessRange).controlSize(.small).tint(Theme.rose)
                Text(model.strictness, format: .number.precision(.fractionLength(2))).foregroundStyle(Theme.text)
            }
        }
        .font(Theme.font(11))
        .foregroundStyle(Theme.faint)
        .padding(10)
        .background(Theme.panel.opacity(0.94))
    }

    @ViewBuilder private var screen: some View {
        ZStack {
            Theme.panel
            if model.isCameraOn {
                CameraPreview(session: model.camera.session)
                TimelineView(.animation(minimumInterval: 1 / 24, paused: reduceMotion)) { timeline in
                    ScanOverlay(reading: model.reading, xray: model.xray,
                                time: timeline.date.timeIntervalSinceReferenceDate,
                                sinceDone: model.finishedAt.map { max(0, timeline.date.timeIntervalSince($0)) },
                                ending: ending, askForBlink: model.needsBlink, still: reduceMotion)
                }
            } else {
                PixelSprite(rows: [.denied, .failed, .timedOut].contains(model.status) ? PixelArt.catSad : PixelArt.cat, pixel: 5)
            }
        }
    }

    private var ending: ScanOverlay.Ending {
        switch model.status {
        case .welcome: .welcome
        case .stranger: .stranger
        default: .learned
        }
    }

    /// Always takes the same space, so the window never jumps.
    private var actions: some View {
        HStack(spacing: 8) {
            switch model.status {
            case .needsFace, .failed: if !model.isGreeting { Button("teach my face") { model.learn() } }
            case .learning: Button("skip this one") { model.skipLearnStep() }.disabled(model.learnStep == .straight)
            case .learned: Button("save and try it") { model.saveSettingsAndScan() }
            case .stranger, .welcome:
                if (model.waitingApp == nil && !model.isGreeting) || model.status == .stranger { Button("scan again") { model.scan() } }
                if model.waitingApp == nil, !model.isGreeting { Button("settings") { model.openSettings() } }
            case .settings:
                Button("save") { model.saveSettingsAndScan() }
                Button("teach again") { model.learn() }
            case .denied:
                Button("camera settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!)
                }
            case .timedOut: Button("try again") { model.scan() }
            default: EmptyView()
            }
            if model.waitingApp != nil || model.isGreeting, ![.welcome, .learning, .learned, .settings].contains(model.status) {
                Button(model.isGreeting ? "touch id" : "use touch id") { model.unlockWithTouchID() }
            }
            if model.isGreeting { Button("skip") { model.onGreeted() }.keyboardShortcut(.cancelAction) }
        }
        .buttonStyle(PixelButtonStyle())
        .frame(width: 248, height: 28)
    }
}

/// The message, the hearts that fill up, and the score once a scan ends.
struct ScanPanel: View {
    let message: String
    let isHappy: Bool
    let hearts: Int
    let filled: Int
    let score: Double?
    let threshold: Double

    var body: some View {
        VStack(spacing: 7) {
            Text(message)
                .font(Theme.font(13, .bold))
                .foregroundStyle(isHappy ? Theme.rose : Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            HStack(spacing: 6) {
                ForEach(0..<hearts, id: \.self) { i in
                    PixelSprite(rows: i < filled ? PixelArt.heart : PixelArt.emptyHeart, pixel: 2)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("\(filled) of \(hearts) done")
            Text(score.map { String(format: "score %.2f / needs %.2f", $0, threshold) } ?? "no pictures are saved")
                .font(Theme.font(10))
                .foregroundStyle(Theme.faint)
        }
        .frame(width: 248)
    }
}
