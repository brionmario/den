import AetherEngine
import KinemaCore
import SwiftUI
import Perception

/// Round icon button on the video.
struct PlayerIconButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = 22
    let action: () -> Void

    var body: some View {
        WithPerceptionTracking {
            Button(action: action) {
                Image(systemName: symbol)
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: size * 2.2, height: size * 2.2)
                    .contentShape(Circle())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(label)
        }
    }
}

/**
 * The controls over the video: close, title and episode at the top with the
 * actions on the right; play/pause and ±10 s in the middle; the scrubber,
 * times and "Ends at" along the bottom.
 */
struct PlayerControls: View {
    @Bindable var model: PlayerModel
    let pip: PictureInPicture
    /// The top edge of the bottom bar, so subtitles can sit above it.
    @Binding var bottomBar: CGFloat

    @State private var scrubbing: Double?
    /// Where the Speed button is in its row: its panel points there.
    @State private var speedFrame = CGRect.zero
    @State private var thumbnail: CGImage?
    @State private var thumbTask: Task<Void, Never>?

    var body: some View {
        WithPerceptionTracking {
            ZStack {
                LinearGradient(colors: [.black.opacity(0.65), .clear, .clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                VStack(spacing: 0) {
                    top
                    Spacer()
                    bottom
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 16)

                center
            }
            .transition(.opacity)
        }
    }

    private var top: some View {
        HStack(alignment: .center, spacing: 8) {
            PlayerIconButton(symbol: "xmark", label: "Close", size: 18) { model.exit() }
            Button { model.openInfo() } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.target.title.name)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if let line = playerEpisodeLine(model.target, model.detail) {
                        Text(line).font(.subheadline).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
                    }
                }
            }
            .buttonStyle(.plain)
            Spacer()
            AirPlayButton().frame(width: 44, height: 44)
            if pip.possible {
                PlayerIconButton(symbol: pip.active ? "pip.exit" : "pip.enter", label: "Picture in Picture", size: 18) { pip.toggle() }
            }
        }
    }

    /// Speed and how fast it plays now; opens the list of speeds above it.
    private func speedPill(_ style: PlayerActionPill.Style) -> some View {
        PlayerActionPill(symbol: "gauge.with.dots.needle.67percent", label: "Speed", value: speedLabel(model.speed), style: style, active: model.showSpeed) {
            model.showSpeed = true
            model.touch()
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("actions")) } action: { speedFrame = $0 }
    }

    private var center: some View {
        HStack(spacing: 56) {
            PlayerIconButton(symbol: "gobackward.10", label: "Back 10 seconds", size: 30) { model.seekBy(-PlayerTiming.seekStep) }
            Group {
                if model.phase == .loading || model.phase == .rebuffering || model.phase == .seeking || isStalled {
                    ProgressView().controlSize(.large).tint(.white).frame(width: 88, height: 88)
                } else {
                    PlayerIconButton(symbol: model.playing ? "pause.fill" : "play.fill", label: model.playing ? "Pause" : "Play", size: 40) { model.togglePause() }
                }
            }
            PlayerIconButton(symbol: "goforward.10", label: "Forward 10 seconds", size: 30) { model.seekBy(PlayerTiming.seekStep) }
        }
    }

    private var isStalled: Bool {
        if case .stalled = model.phase { return true }
        return false
    }

    private var bottom: some View {
        VStack(spacing: 12) {
            if let skip = model.active, skip.kind != .credits, model.overlay == .controls {
                HStack {
                    PlayerSkipPill(label: skip.kind.skipLabel) { model.skip(skip) }
                    Spacer()
                }
            }
            scrubber
            HStack {
                Text(playerTime(scrubbing ?? model.position))
                Spacer()
                Text(([model.endsAt] + ["-" + playerTime(max(0, model.duration - (scrubbing ?? model.position)))]).compactMap { $0 }.joined(separator: "  ·  "))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.white.opacity(0.85))
            // The fullest row that fits: with what is set now, then names alone, then icons.
            ViewThatFits(in: .horizontal) {
                actions(.full)
                actions(.named)
                actions(.icon)
            }
            // On the row, not the button: the row is drawn in three versions, and each would open its own.
            .coordinateSpace(.named("actions"))
            .popover(isPresented: $model.showSpeed, attachmentAnchor: .rect(.rect(speedFrame)), arrowEdge: .bottom) {
                WithPerceptionTracking {
                    PlayerSpeedPanel(model: model)
                        .presentationCompactAdaptation(.popover)
                        .presentationBackground(Palette.panel)
                }
            }
        }
        .background(GeometryReader { geo in
            WithPerceptionTracking {
                Color.clear.onAppear { bottomBar = geo.frame(in: .global).minY }
                    .onChange(of: geo.frame(in: .global).minY) { _, y in bottomBar = y }
            }
        })
    }

    private func actions(_ style: PlayerActionPill.Style) -> some View {
        HStack(spacing: 10) {
            PlayerActionPill(symbol: "captions.bubble", label: "Subtitles", value: model.subtitleNow, style: style) {
                model.showTracks = true
                model.touch()
            }
            speedPill(style)
            if model.hasSources {
                PlayerActionPill(symbol: "list.bullet.rectangle", label: "Sources", value: model.qualityNow, style: style) { model.toSources() }
            }
            if model.target.title.kind == .series {
                PlayerActionPill(symbol: "list.bullet", label: "Episodes", style: style) { model.toTitle() }
            }
            Spacer(minLength: 0)
            if let next = model.next {
                PlayerActionPill(symbol: "forward.end.fill", label: "Next episode", style: style) { model.goNext(next) }
            }
        }
    }

    private var scrubber: some View {
        GeometryReader { geo in
            WithPerceptionTracking {
                let duration = max(model.duration, 0.001)
                let shown = scrubbing ?? model.position
                let fraction = min(max(shown / duration, 0), 1)
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.25)).frame(height: scrubbing == nil ? 5 : 8)
                    Capsule().fill(Palette.accent).frame(width: geo.size.width * fraction, height: scrubbing == nil ? 5 : 8)
                    Circle().fill(.white).frame(width: scrubbing == nil ? 14 : 22)
                        .offset(x: geo.size.width * fraction - (scrubbing == nil ? 7 : 11))
                    if let seconds = scrubbing {
                        preview(seconds)
                            .offset(x: min(max(geo.size.width * fraction - 90, 0), geo.size.width - 180), y: -86)
                    }
                }
                .frame(height: 28)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let at = min(max(value.location.x / geo.size.width, 0), 1) * duration
                            scrubbing = at
                            model.touch()
                            requestThumbnail(at)
                        }
                        .onEnded { _ in
                            if let at = scrubbing { model.seek(to: at) }
                            scrubbing = nil
                            thumbnail = nil
                        }
                )
                .animation(.easeOut(duration: 0.12), value: scrubbing == nil)
            }
        }
        .frame(height: 28)
    }

    @ViewBuilder
    private func preview(_ seconds: Double) -> some View {
        VStack(spacing: 4) {
            if let thumbnail {
                Image(decorative: thumbnail, scale: 1).resizable().aspectRatio(contentMode: .fit)
                    .frame(width: 180).clipShape(RoundedRectangle(cornerRadius: 6))
            }
            Text(playerTime(seconds)).font(.caption.monospacedDigit().weight(.semibold)).foregroundStyle(.white)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(.black.opacity(0.7), in: Capsule())
        }
        .frame(width: 180)
        .allowsHitTesting(false)
    }

    /// One still at a time; a newer position replaces a request still waiting.
    private func requestThumbnail(_ seconds: Double) {
        guard model.engine.supportsCacheBackedStills else { return }
        thumbTask?.cancel()
        let engine = model.engine
        thumbTask = Task {
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            let image = await engine.scrubThumbnail(atSeconds: seconds)
            guard !Task.isCancelled, scrubbing != nil else { return }
            if let image { thumbnail = image }
        }
    }
}

/// A labelled action under the scrubber, with what is set now beside its name. White while its menu is open.
struct PlayerActionPill: View {
    enum Style { case full, named, icon }

    let symbol: String
    let label: String
    var value: String? = nil
    var style: Style = .full
    var active = false
    let action: () -> Void

    var body: some View {
        WithPerceptionTracking {
            Button(action: action) {
                HStack(spacing: 8) {
                    Image(systemName: symbol).font(.system(size: 16, weight: .semibold))
                    if style != .icon { Text(label).font(.subheadline.weight(.semibold)).lineLimit(1).fixedSize() }
                    if style == .full, let value {
                        Text(value).font(.subheadline.monospacedDigit())
                            .foregroundStyle(active ? Palette.accentOnLight : .white.opacity(0.7))
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
                .foregroundStyle(active ? Palette.background : .white)
                .padding(.horizontal, style == .icon ? 0 : 16)
                .frame(minWidth: style == .icon ? 48 : nil, minHeight: 44, maxHeight: 44)
                .modifier(ControlGround(active: active))
                .contentShape(Capsule())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(label)
            .accessibilityValue(value ?? "")
        }
    }
}

/// Speed in steps of 0.05: − and + either side of it, a slider, and quick choices that pick and close.
struct PlayerSpeedPanel: View {
    let model: PlayerModel

    private let low = PlayerTiming.speedRange.lowerBound, high = PlayerTiming.speedRange.upperBound
    /// The thumb's radius: the track starts and ends this far in, so its centre can reach both ends.
    private let inset: CGFloat = 13

    var body: some View {
        WithPerceptionTracking {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Playback speed").font(.headline).foregroundStyle(Palette.text)
                    Spacer()
                    Text("Sound keeps its pitch").font(.footnote).foregroundStyle(Palette.muted)
                }
                HStack(spacing: 12) {
                    stepButton("minus", "Slower", -1, enabled: model.speed > low)
                    Text(speedLabel(model.speed))
                        .font(.title3.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Palette.text)
                        .frame(maxWidth: .infinity)
                        .contentTransition(.numericText())
                    stepButton("plus", "Faster", 1, enabled: model.speed < high)
                }
                VStack(spacing: 4) {
                    track
                    stops
                }
                .padding(.horizontal, 4)
            }
            .padding(EdgeInsets(top: 16, leading: 16, bottom: 12, trailing: 16))
            .frame(minWidth: 280, idealWidth: 380, maxWidth: 380)
        }
    }

    private func fraction(_ speed: Float) -> CGFloat { CGFloat((speed - low) / (high - low)) }

    private func x(_ speed: Float, in width: CGFloat) -> CGFloat { inset + fraction(speed) * (width - 2 * inset) }

    /// A slider that stops every 0.05, marked at 0.5×, Normal, 1.5× and 2×. Drag or tap along it.
    private var track: some View {
        GeometryReader { geo in
            WithPerceptionTracking {
                let w = geo.size.width, at = x(model.speed, in: w)
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.outline).frame(height: 4).padding(.horizontal, inset)
                    Capsule().fill(Palette.accent).frame(width: max(at - inset, 0), height: 4).offset(x: inset)
                    ForEach(PlayerTiming.speedChoices, id: \.self) { s in
                        WithPerceptionTracking {
                            Rectangle().fill(Color(hex: 0x4A4B58)).frame(width: 2, height: 10).offset(x: x(s, in: w) - 1)
                        }
                    }
                    Circle().fill(.white).frame(width: 26, height: 26).shadow(color: .black.opacity(0.4), radius: 2, y: 1).offset(x: at - inset)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    let f = Float((drag.location.x - inset) / (w - 2 * inset))
                    let speed = speedStep(low + min(max(f, 0), 1) * (high - low), 0)
                    if speed != model.speed { model.setSpeed(speed) }
                })
            }
        }
        .frame(height: 32)
        .accessibilityElement()
        .accessibilityLabel("Playback speed")
        .accessibilityValue(speedLabel(model.speed))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: model.setSpeed(speedStep(model.speed, 1))
            case .decrement: model.setSpeed(speedStep(model.speed, -1))
            @unknown default: break
            }
        }
    }

    /// Quick choices under their marks; a tap picks one and closes the menu.
    private var stops: some View {
        GeometryReader { geo in
            WithPerceptionTracking {
                ForEach(PlayerTiming.speedChoices, id: \.self) { s in
                    WithPerceptionTracking {
                        let on = Int((s * 100).rounded()) == Int((model.speed * 100).rounded())
                        Button {
                            model.setSpeed(s)
                            model.showSpeed = false
                        } label: {
                            Text(speedLabel(s))
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(on ? Palette.accent : Palette.muted)
                                .padding(.horizontal, 10)
                                .frame(minWidth: 44, minHeight: 32)
                                .background(on ? Palette.accentWash : .clear, in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityAddTraits(on ? .isSelected : [])
                        .fixedSize()
                        .position(x: min(x(s, in: geo.size.width), geo.size.width - 24), y: 16)
                    }
                }
            }
        }
        .frame(height: 32)
    }

    private func stepButton(_ symbol: String, _ label: String, _ steps: Int, enabled: Bool) -> some View {
        Button {
            model.setSpeed(speedStep(model.speed, steps))
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Palette.text.opacity(enabled ? 1 : 0.3))
                .frame(width: 44, height: 44)
                .background(Palette.raised, in: Circle())
        }
        .buttonStyle(PressStyle())
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}

/// "Skip intro" over the video, bottom left.
struct PlayerSkipPill: View {
    let label: String
    let action: () -> Void

    var body: some View {
        WithPerceptionTracking {
            Button(action: action) {
                Label(label, systemImage: "forward.fill")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .foregroundStyle(Palette.background)
                    .background(.white, in: Capsule())
            }
            .buttonStyle(PressStyle())
        }
    }
}

/// White under an open panel's button, glass under the rest.
private struct ControlGround: ViewModifier {
    let active: Bool
    func body(content: Content) -> some View {
        WithPerceptionTracking {
            if active { content.background(.white, in: Capsule()) } else { content.glass(Capsule()) }
        }
    }
}
