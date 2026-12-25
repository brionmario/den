// Ported from android/.../ui/PlayerScreen.kt at 5570daf.
import AetherEngine
import DenCore
import SwiftUI
import Perception

/**
 * Player: watch, with resume and next episode. A tap shows or hides the
 * controls; a double tap on either side seeks 10 s; a pinch fills the screen.
 */
struct PlayerScreen: View {
    let request: PlayRequest

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: PlayerModel?
    @State private var pip = PictureInPicture()
    @State private var bottomBar: CGFloat = 0
    /// A double tap on a side: which side, shown briefly.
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
            .persistentSystemOverlays(.hidden)
            .onAppear {
                guard model == nil else { return }
                let m = PlayerModel(app: app, request: request)
                m.onClose = { [dismiss] in dismiss() }
                model = m
                pip.attach(app.engine)
                m.start()
            }
            .onDisappear {
                pip.detach()
                model?.close()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { model?.backgrounded() }
            }
        }
    }

    @ViewBuilder
    private func content(_ model: PlayerModel) -> some View {
        GeometryReader { geo in
            WithPerceptionTracking {
                ZStack {
                    AetherPlayerSurface(engine: model.engine)
                        .ignoresSafeArea()
                        // Black until the first picture is ready, so a new layer never shows a stale or empty frame.
                        .opacity(model.firstFrame ? 1 : 0)

                    PlayerSubtitles(
                        model: model,
                        lift: model.overlay == .controls && bottomBar > 0 ? max(0, geo.frame(in: .global).maxY + geo.safeAreaInsets.bottom - bottomBar + 12) : 0
                    )
                    .ignoresSafeArea()
                    .opacity(model.overlay == .info || model.ended || model.error != nil ? 0 : 1)

                    gestures(model, size: geo.size)

                    if !model.firstFrame && model.error == nil {
                        loading(model)
                    }

                    if let flash = seekFlash {
                        Image(systemName: flash < 0 ? "gobackward.10" : "goforward.10")
                            .font(.system(size: 40, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(28)
                            .background(.black.opacity(0.45), in: Circle())
                            .frame(maxWidth: .infinity, alignment: flash < 0 ? .leading : .trailing)
                            .padding(.horizontal, geo.size.width * 0.12)
                            .allowsHitTesting(false)
                            .transition(.opacity)
                    }

                    overlays(model)
                }
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.overlay)
        .sheet(isPresented: Binding(get: { model.showTracks }, set: { model.showTracks = $0; if !$0 { model.showSearch = false } })) {
            WithPerceptionTracking {
                PlayerTrackPanel(model: model)
            }
        }
        .task(id: model.interaction) { await model.scheduleHide() }
        .task(id: model.playing) { await model.scheduleHide() }
        // The speed menu and the track sheet hold the controls up; when they close, the wait starts again.
        .task(id: model.showSpeed || model.showTracks) { await model.scheduleHide() }
    }

    /// Taps, double taps on the sides, and pinch to fill.
    private func gestures(_ model: PlayerModel, size: CGSize) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .ignoresSafeArea()
            .gesture(
                SpatialTapGesture(count: 2).onEnded { value in
                    guard model.overlay == .none || model.overlay == .controls else { return }
                    let back = value.location.x < size.width / 2
                    model.seekBy(back ? -PlayerTiming.seekStep : PlayerTiming.seekStep)
                    withAnimation(.easeOut(duration: 0.1)) { seekFlash = back ? -1 : 1 }
                    Task {
                        try? await Task.sleep(for: .milliseconds(600))
                        withAnimation(.easeOut(duration: 0.25)) { seekFlash = nil }
                    }
                }
                .exclusively(before: TapGesture().onEnded {
                    if model.showTiming { return model.showTiming = false }
                    switch model.overlay {
                    case .none, .skip, .skipped: model.showControls()
                    case .controls: model.overlay = .none
                    default: break
                    }
                })
            )
            .simultaneousGesture(
                MagnifyGesture().onEnded { value in
                    if value.magnification > 1.08 { model.fill = true } else if value.magnification < 0.92 { model.fill = false }
                }
            )
    }

    @ViewBuilder
    private func loading(_ model: PlayerModel) -> some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 14) {
                ProgressView().controlSize(.large).tint(.white)
                if let fraction = model.startup, fraction > 0 {
                    ProgressView(value: fraction).tint(Palette.accent).frame(width: 180)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)
            // The close button works while it loads.
            if model.overlay != .controls {
                PlayerIconButton(symbol: "xmark", label: "Close", size: 18) { model.exit() }
                    .padding(.horizontal, 24).padding(.vertical, 16)
            }
        }
    }

    @ViewBuilder
    private func overlays(_ model: PlayerModel) -> some View {
        if let message = model.error {
            PlayerErrorScreen(model: model, message: message)
        } else if model.ended {
            PlayerFinishedScreen(model: model)
        } else {
            switch model.overlay {
            case .controls:
                PlayerControls(model: model, pip: pip, bottomBar: $bottomBar)
            case .info:
                PlayerInfoPanel(model: model)
            case .upNext:
                if let next = model.next {
                    PlayerUpNextCard(model: model, next: next)
                        .padding(32)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
            case .skip:
                if let s = model.skipShownFor {
                    PlayerSkipPill(label: s.kind.skipLabel) { model.skip(s) }
                        .padding(32)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
            case .skipped:
                if let s = model.skipShownFor {
                    PlayerSkippedNote(kind: s.kind) { model.watchSkipped() }
                        .padding(32)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
            case .none:
                EmptyView()
            }

            if model.showTiming {
                SubtitleTimingCard(ms: model.timing, move: model.setTiming) { model.showTiming = false }
            }

            sourceNote(model)
                .padding(.top, 24).padding(.trailing, 24)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
    }

    @ViewBuilder
    private func sourceNote(_ model: PlayerModel) -> some View {
        if let trying = model.trying {
            PlayerSourceNote(
                title: "Trying another source (\(model.tried) of \(model.fallbackTotal))",
                detail: "The one you picked didn't start. Now: \(model.sourceLabel(trying)).",
                action: "Choose a source"
            ) { model.toSources() }
        } else if model.fellBack {
            PlayerSourceNote(title: "Playing another source", detail: model.sourceLabel(model.stream))
        }
    }
}

/// The subtitles over the picture. It reads the clock itself, so each tick of the clock
/// redraws this view alone and not the whole player.
private struct PlayerSubtitles: View {
    let model: PlayerModel
    let lift: CGFloat

    var body: some View {
        WithPerceptionTracking {
            SubtitleOverlay(
                cues: model.cues,
                time: model.sourceTime - Double(model.timing) / 1000,
                style: model.prefs.subtitleStyle,
                size: model.prefs.subtitleSize,
                lift: lift
            )
        }
    }
}
