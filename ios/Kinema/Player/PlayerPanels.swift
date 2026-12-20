// Ported from android/.../ui/PlayerScreen.kt at 5570daf: the info panel, next-episode card,
// skip notes, source notes and the end screens.
import KinemaCore
import SwiftUI
import Perception

/// The title panel: details on a dark gradient from the left, the paused picture still visible on the right.
struct PlayerInfoPanel: View {
    let model: PlayerModel

    var body: some View {
        WithPerceptionTracking {
            let target = model.target
            let detail = model.detail
            let episode = detail?.episodes.first { $0.season == target.season && $0.episode == target.episode }
            let facts = [target.title.year, episode == nil ? detail?.runtime : nil, detail?.rating, detail.map { $0.genres.prefix(2).joined(separator: ", ") }]
                .compactMap { $0 }.filter { !$0.isEmpty }
            let about = episode?.overview ?? detail?.description
            ZStack(alignment: .leading) {
                LinearGradient(stops: [.init(color: .black.opacity(0.94), location: 0), .init(color: .black.opacity(0.82), location: 0.45), .init(color: .clear, location: 0.8)], startPoint: .leading, endPoint: .trailing)
                    .ignoresSafeArea()
                    .onTapGesture { model.resume() }
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(target.title.name).font(.largeTitle.weight(.bold)).foregroundStyle(Palette.text).lineLimit(2)
                        if !facts.isEmpty { Text(facts.joined(separator: "  ·  ")).font(.subheadline).foregroundStyle(Palette.muted) }
                        if let line = playerEpisodeLine(target, detail) { Text(line).font(.headline).foregroundStyle(Palette.text) }
                        if let about { Text(about).font(.body).foregroundStyle(Palette.text.opacity(0.9)).lineLimit(4) }
                        progress.padding(.top, 14)
                        VStack(alignment: .leading, spacing: 2) {
                            action("play.fill", "Resume playing") { model.resume() }
                            action("arrow.counterclockwise", "Play from beginning") { model.restart() }
                            if let next = model.next {
                                action("forward.end.fill", "Next episode  ·  \(playerEpisodeLabel(next.season, next.episode) ?? next.title.name)") { model.goNext(next) }
                            }
                            if model.hasSources {
                                action("list.bullet.rectangle", "Other sources") { model.toSources() }
                            }
                            action("info.circle", target.title.kind == .series ? "Episodes and more" : "More about this film") { model.toTitle() }
                        }
                    }
                    .padding(.leading, 40).padding(.top, 40).padding(.trailing, 20)
                    .frame(maxWidth: 520, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .transition(.opacity)
        }
    }

    @ViewBuilder private var progress: some View {
        if model.duration > 0 {
            let fraction = min(max(model.position / model.duration, 0), 1)
            let left = Int(max(0, model.duration - model.position) / 60)
            HStack(spacing: 12) {
                PlayerProgressLine(fraction: fraction).frame(width: 160)
                Text(left < 1 ? "Under a minute left" : "\(left) min left").font(.footnote).foregroundStyle(Palette.muted)
                if let ends = model.endsAt { Text("·  \(ends)").font(.footnote).foregroundStyle(Palette.text) }
            }
            .padding(.leading, 12).padding(.bottom, 4)
        }
    }

    private func action(_ symbol: String, _ label: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Label(label, systemImage: symbol)
                .font(.body.weight(.medium))
                .foregroundStyle(Palette.text)
                .lineLimit(1)
                .frame(minWidth: 320, alignment: .leading)
                .padding(.horizontal, 12).padding(.vertical, 11)
                .contentShape(Rectangle())
        }
        .buttonStyle(PlayerRowStyle())
    }
}

struct PlayerRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background(configuration.isPressed ? Color.white.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 8))
    }
}

struct PlayerProgressLine: View {
    let fraction: Double
    var body: some View {
        WithPerceptionTracking {
            GeometryReader { geo in
                WithPerceptionTracking {
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.25))
                        Capsule().fill(Palette.accent).frame(width: geo.size.width * fraction)
                    }
                }
            }
            .frame(height: 4)
        }
    }
}

/// Bottom right, over the credits: the next episode, Watch credits, and Next episode filling up as the seconds run out.
struct PlayerUpNextCard: View {
    let model: PlayerModel
    let next: PlayTarget

    var body: some View {
        WithPerceptionTracking {
            let episode = model.nextEpisode
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    ZStack {
                        Palette.surfaceHigh
                        if let thumb = episode?.thumbnail, let url = URL(string: thumb) { RemoteImage(url: url, points: 160) }
                    }
                    .frame(width: 128, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Up next").font(.caption.weight(.semibold)).foregroundStyle(Palette.accent)
                        Text([playerEpisodeLabel(next.season, next.episode), episode?.title].compactMap { $0 }.joined(separator: " · "))
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).lineLimit(2)
                    }
                }
                HStack(spacing: Spacing.buttons) {
                    Button("Watch credits") { model.dismissUpNext() }
                        .buttonStyle(.bordered).tint(.white)
                    Button { model.goNext(next, auto: true) } label: {
                        Text("Next episode").font(.subheadline.weight(.semibold)).foregroundStyle(Palette.background)
                            .padding(.horizontal, 16).padding(.vertical, 8)
                            .background {
                                GeometryReader { geo in
                                    WithPerceptionTracking {
                                        let done = 1 - Double(model.upNextLeft) / Double(PlayerTiming.upNextSeconds)
                                        ZStack(alignment: .leading) {
                                            Color.white.opacity(0.7)
                                            Color.white.frame(width: geo.size.width * done)
                                        }
                                        .animation(.linear(duration: model.playing ? 1 : 0), value: model.upNextLeft)
                                    }
                                }
                            }
                            .clipShape(Capsule())
                    }
                    .buttonStyle(PressStyle())
                }
            }
            .padding(16)
            .background(Palette.panel.opacity(0.94), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Palette.hairline))
            .frame(maxWidth: 360)
        }
    }
}

/// After an automatic skip: "Intro skipped" with a button to watch it after all.
struct PlayerSkippedNote: View {
    let kind: SegmentKind
    let watch: () -> Void

    var body: some View {
        WithPerceptionTracking {
            HStack(spacing: 12) {
                Text(kind.doneLabel).font(.subheadline).foregroundStyle(Palette.text)
                Button(kind.watchLabel, action: watch).font(.subheadline.weight(.semibold)).tint(Palette.accent)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(Palette.panel.opacity(0.94), in: Capsule())
        }
    }
}

/// Top right, small, so the screen reads as loading rather than as an error.
struct PlayerSourceNote: View {
    let title: String
    let detail: String
    var action: String? = nil
    var run: () -> Void = {}

    var body: some View {
        WithPerceptionTracking {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text)
                    Text(detail).font(.footnote).foregroundStyle(Palette.muted)
                }
                if let action {
                    Button(action, action: run).buttonStyle(.bordered).tint(.white)
                }
            }
            .padding(16)
            .frame(width: 320, alignment: .leading)
            .background(Palette.panel.opacity(0.94), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Palette.hairline))
        }
    }
}

/// After a movie, or the last episode there is, played to its end.
struct PlayerFinishedScreen: View {
    let model: PlayerModel
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        WithPerceptionTracking {
            let target = model.target
            let episode = playerEpisodeLabel(target.season, target.episode)
            ZStack {
                Palette.background.ignoresSafeArea()
                if let bg = model.detail?.background, let url = URL(string: bg) {
                    // The backdrop on the right, fading in from the left so it has no hard edge.
                    GeometryReader { geo in
                        WithPerceptionTracking {
                            RemoteImage(url: url, points: 900)
                                .opacity(0.3)
                                .overlay(LinearGradient(colors: [Palette.background, .clear], startPoint: .leading, endPoint: .trailing))
                                .frame(width: geo.size.width * 0.6, height: geo.size.height)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                        }
                    }
                    .ignoresSafeArea()
                }
                // On a narrow screen the poster goes, not the words.
                HStack(spacing: 32) {
                    if sizeClass != .compact { ZStack {
                        Palette.surfaceHigh
                        if let poster = target.title.poster, let url = URL(string: poster) { RemoteImage(url: url, points: 225) }
                    }
                    .frame(width: 150, height: 225)
                    .clipShape(RoundedRectangle(cornerRadius: 10)) }
                    VStack(alignment: .leading, spacing: 10) {
                        Text(episode.map { "Finished \($0)" } ?? "Finished").font(.subheadline.weight(.semibold)).foregroundStyle(Palette.ok)
                        Text(target.title.name).font(.largeTitle.weight(.bold)).foregroundStyle(Palette.text).lineLimit(2)
                        Text(episode != nil ? "That's every episode so far." : [target.title.year, "Marked as watched"].compactMap { $0 }.joined(separator: " · "))
                            .foregroundStyle(Palette.muted)
                        HStack(spacing: Spacing.buttons) {
                            Button(episode != nil ? "Back to the show" : "Back") { episode != nil ? model.toTitle() : model.exit() }
                                .buttonStyle(.borderedProminent).tint(Palette.accent).foregroundStyle(Palette.onAccent)
                            Button { model.watchAgain() } label: { Label("Watch again", systemImage: "arrow.counterclockwise") }
                                .buttonStyle(.bordered).tint(.white)
                        }
                        .padding(.top, 12)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, sizeClass == .compact ? Spacing.page : 48)
            }
        }
    }
}

/// Playback stopped with an error: what happened, and where to go from here.
struct PlayerErrorScreen: View {
    let model: PlayerModel
    let message: String

    var body: some View {
        WithPerceptionTracking {
            ZStack {
                Color.black.opacity(0.85).ignoresSafeArea()
                VStack(spacing: 14) {
                    Text("Can't play this").font(.title2.weight(.semibold)).foregroundStyle(Palette.text)
                    Text(message).foregroundStyle(Palette.muted).multilineTextAlignment(.center).frame(maxWidth: 480)
                    HStack(spacing: Spacing.buttons) {
                        if model.hasSources {
                            Button("Other sources") { model.toSources(failedNow: !model.firstFrame) }
                                .buttonStyle(.borderedProminent).tint(Palette.accent).foregroundStyle(Palette.onAccent)
                        }
                        Button("Back") { model.exit() }.buttonStyle(.bordered).tint(.white)
                    }
                    .padding(.top, 6)
                }
                .padding(40)
            }
        }
    }
}
