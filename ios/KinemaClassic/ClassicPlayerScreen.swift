// The player screen for iPadOS 15 and 16. A tap shows or hides the controls; a double tap on
// either side seeks 10 s; a pinch fills the screen.
import AVFoundation
import KinemaCore
import KinemaServices
import Perception
import SwiftUI

struct PlayerScreen: View {
    let request: PlayRequest

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: ClassicPlayerModel?
    @State private var seekFlash: Double?

    var body: some View {
        WithPerceptionTracking {
            ZStack {
                Color.black.ignoresSafeArea()
                if let model {
                    content(model)
                }
            }
            .statusBarHidden(true)
            .onAppear {
                guard model == nil else { return }
                let m = ClassicPlayerModel(app: app, request: request)
                m.onClose = { [dismiss] in dismiss() }
                model = m
                m.start()
            }
            .onDisappear { model?.close() }
            .onChange(of: scenePhase) { phase in
                if phase == .background { model?.backgrounded() }
            }
        }
    }

    private func content(_ model: ClassicPlayerModel) -> some View {
        GeometryReader { geo in
            WithPerceptionTracking {
                ZStack {
                    PlayerLayerView(player: model.player, fill: model.fill)
                        .ignoresSafeArea()

                    if let text = model.cueText {
                        Text(text)
                            .font(.system(size: subtitleSize(model, geo.size), weight: .semibold))
                            .foregroundColor(.white)
                            .multilineTextAlignment(.center)
                            .shadow(color: .black, radius: 2)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(Color.black.opacity(0.35).cornerRadius(6))
                            .frame(maxWidth: geo.size.width * 0.8)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                            .padding(.bottom, model.controls ? 110 : 36)
                            .allowsHitTesting(false)
                    }

                    gestures(model, size: geo.size)

                    if !model.ready && model.error == nil {
                        ProgressView().scaleEffect(1.6).tint(.white)
                    }

                    if let flash = seekFlash {
                        Image(systemName: flash < 0 ? "gobackward.10" : "goforward.10")
                            .font(.system(size: 40, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(28)
                            .background(Circle().fill(Color.black.opacity(0.45)))
                            .frame(maxWidth: .infinity, alignment: flash < 0 ? .leading : .trailing)
                            .padding(.horizontal, geo.size.width * 0.12)
                            .allowsHitTesting(false)
                    }

                    if let message = model.error {
                        ClassicMessage(title: "Can't play this", message: message, primary: "Close") { model.exit() }
                    } else if model.ended {
                        ClassicMessage(title: model.title, message: "Finished.", primary: "Close", secondary: "Watch again", next: model.next == nil ? nil : "Next episode") { model.exit() } onSecondary: {
                            model.watchAgain()
                        } onNext: {
                            if let n = model.next { model.goNext(n) }
                        }
                    } else {
                        if model.controls || !model.ready {
                            ClassicControls(model: model)
                                .transition(.opacity)
                        }
                        if model.upNext, let label = model.nextLabel, let next = model.next {
                            ClassicUpNext(label: label) { model.goNext(next) } dismiss: { model.dismissUpNext() }
                                .padding(32)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        }
                    }
                }
                .animation(.easeOut(duration: 0.2), value: model.controls)
                .task(id: model.interaction) { await model.scheduleHide() }
                .task(id: model.playing) { await model.scheduleHide() }
            }
        }
    }

    private func subtitleSize(_ model: ClassicPlayerModel, _ size: CGSize) -> CGFloat {
        CGFloat(model.prefs.subtitleSize.scale) * max(18, min(size.width, size.height) * 0.04)
    }

    /// Each half of the screen: a double tap seeks that way, a single tap shows or hides the controls.
    private func gestures(_ model: ClassicPlayerModel, size: CGSize) -> some View {
        HStack(spacing: 0) {
            side(model, back: true)
            side(model, back: false)
        }
        .ignoresSafeArea()
        .simultaneousGesture(
            MagnificationGesture().onEnded { value in
                if value > 1.08 { model.fill = true } else if value < 0.92 { model.fill = false }
            }
        )
    }

    private func side(_ model: ClassicPlayerModel, back: Bool) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                model.seekBy(back ? -ClassicTiming.seekStep : ClassicTiming.seekStep)
                withAnimation(.easeOut(duration: 0.1)) { seekFlash = back ? -1 : 1 }
                Task {
                    try? await Task.sleep(nanoseconds: 600_000_000)
                    withAnimation(.easeOut(duration: 0.25)) { seekFlash = nil }
                }
            }
            .onTapGesture {
                withAnimation(.easeOut(duration: 0.2)) { model.controls.toggle() }
                model.touch()
            }
    }
}

/// The video's picture, drawn by an AVPlayerLayer.
private struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer
    let fill: Bool

    final class LayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.backgroundColor = .black
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) {
        view.playerLayer.videoGravity = fill ? .resizeAspectFill : .resizeAspect
    }
}

/// Close, title, subtitles; play, pause and ±10 s in the middle; the time bar at the bottom.
private struct ClassicControls: View {
    let model: ClassicPlayerModel
    @State private var scrubbing: Double?

    var body: some View {
        WithPerceptionTracking {
            ZStack {
                LinearGradient(colors: [.black.opacity(0.6), .clear, .clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                VStack {
                    HStack(spacing: 16) {
                        ClassicButton(symbol: "xmark", label: "Close") { model.exit() }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.title).font(.headline).foregroundColor(.white).lineLimit(1)
                            if let line = model.episodeLine {
                                Text(line).font(.subheadline).foregroundColor(.white.opacity(0.75)).lineLimit(1)
                            }
                        }
                        Spacer()
                        if !model.subtitleChoices.isEmpty { subtitles }
                        ClassicButton(symbol: model.fill ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                                      label: model.fill ? "Fit to screen" : "Fill screen") { model.fill.toggle(); model.touch() }
                    }
                    Spacer()
                    if model.ready {
                        HStack(spacing: 56) {
                            ClassicButton(symbol: "gobackward.10", label: "Back 10 seconds", size: 28) { model.seekBy(-ClassicTiming.seekStep) }
                            ClassicButton(symbol: model.playing ? "pause.fill" : "play.fill", label: model.playing ? "Pause" : "Play", size: 40) { model.togglePause() }
                            ClassicButton(symbol: "goforward.10", label: "Forward 10 seconds", size: 28) { model.seekBy(ClassicTiming.seekStep) }
                        }
                    }
                    Spacer()
                    if model.duration > 0 { timeBar }
                }
                .padding(.horizontal, 28).padding(.vertical, 20)
            }
        }
    }

    private var subtitles: some View {
        Menu {
            Button { model.chooseSubtitle(nil) } label: {
                if model.subtitle == nil { Label("Off", systemImage: "checkmark") } else { Text("Off") }
            }
            ForEach(model.subtitleChoices, id: \.id) { s in
                WithPerceptionTracking {
                    Button { model.chooseSubtitle(s) } label: {
                        let name = [s.language.flatMap(languageName) ?? s.name, s.forced ? "Forced" : nil, s.hearingImpaired ? "SDH" : nil].compactMap { $0 }.joined(separator: " · ")
                        if model.subtitle == s { Label(name, systemImage: "checkmark") } else { Text(name) }
                    }
                }
            }
        } label: {
            Image(systemName: model.subtitle == nil ? "captions.bubble" : "captions.bubble.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 48, height: 48)
                .background(Circle().fill(Color.black.opacity(0.35)))
        }
        .accessibilityLabel("Subtitles")
    }

    private var timeBar: some View {
        HStack(spacing: 14) {
            Text(classicTime(scrubbing ?? model.position)).monospacedDigit()
            Slider(value: Binding(get: { scrubbing ?? model.position }, set: { scrubbing = $0; model.touch() }),
                   in: 0...max(model.duration, 1)) { editing in
                if !editing, let to = scrubbing {
                    model.seek(to: to)
                    scrubbing = nil
                }
            }
            .tint(Palette.accent)
            Text("-" + classicTime(model.duration - (scrubbing ?? model.position))).monospacedDigit()
        }
        .font(.footnote.weight(.semibold))
        .foregroundColor(.white)
    }
}

private struct ClassicButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = 20
    let action: () -> Void

    var body: some View {
        WithPerceptionTracking {
            Button(action: action) {
                Image(systemName: symbol)
                    .font(.system(size: size, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: size * 2.4, height: size * 2.4)
                    .background(Circle().fill(Color.black.opacity(0.35)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
        }
    }
}

private struct ClassicUpNext: View {
    let label: String
    let play: () -> Void
    let dismiss: () -> Void

    var body: some View {
        WithPerceptionTracking {
            VStack(alignment: .leading, spacing: 12) {
                Text("Up next").font(.subheadline.weight(.semibold)).foregroundColor(.white.opacity(0.75))
                Text(label).font(.headline).foregroundColor(.white).lineLimit(2)
                HStack(spacing: 12) {
                    Button("Play now", action: play).buttonStyle(.borderedProminent).tint(Palette.accent)
                    Button("Watch credits", action: dismiss).buttonStyle(.bordered).tint(.white)
                }
            }
            .padding(20)
            .frame(maxWidth: 360, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18).fill(.ultraThinMaterial))
        }
    }
}

private struct ClassicMessage: View {
    let title: String
    let message: String
    let primary: String
    var secondary: String?
    var next: String?
    let onPrimary: () -> Void
    var onSecondary: () -> Void = {}
    var onNext: () -> Void = {}

    var body: some View {
        WithPerceptionTracking {
            ZStack {
                Color.black.opacity(0.75).ignoresSafeArea()
                VStack(spacing: 16) {
                    Text(title).font(.title2.weight(.bold)).foregroundColor(.white).multilineTextAlignment(.center)
                    Text(message).font(.body).foregroundColor(.white.opacity(0.8)).multilineTextAlignment(.center).frame(maxWidth: 480)
                    HStack(spacing: 12) {
                        if let next { Button(next, action: onNext).buttonStyle(.borderedProminent).tint(Palette.accent) }
                        if let secondary { Button(secondary, action: onSecondary).buttonStyle(.bordered).tint(.white) }
                        Button(primary, action: onPrimary).buttonStyle(.bordered).tint(.white)
                    }
                    .padding(.top, 8)
                }
                .padding(32)
            }
        }
    }
}
