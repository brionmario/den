// The Resume page, from android/.../ui/ResumeScreen.kt at 5570daf.
import KinemaCore
import KinemaServices
import SwiftUI
import Perception

/**
 * Continue watching: one tap on the card and one on Resume carries on. It needs
 * only the title and the episode's season; Episodes and more opens the title page
 * in its place, so Back from there goes home, not here.
 */
struct ResumeScreen: View {
    let ref: TitleRef

    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass
    // Where to carry on, fixed when the page opens: back from the player, the same
    // episode stays here (finished or not), with its next episode.
    @State private var start: TitleProgress??
    @State private var detail: TitleDetail?

    var body: some View {
        WithPerceptionTracking {
            Group {
                if let start {
                    if let start { page(start) } else { Color.clear }
                } else {
                    Color.clear
                }
            }
            .compatHiddenBarBackground()
            .onAppear {
                if start == nil {
                    let point = app.library.state.resumePoint(ref.id)
                    start = .some(point)
                    // Nothing unfinished any more (finished elsewhere): the title page instead.
                    if point == nil { replaceWithTitle() }
                }
            }
        }
    }

    @ViewBuilder private func page(_ start: TitleProgress) -> some View {
        let library = app.library.state
        let target = PlayTarget(title: ref, season: start.season, episode: start.episode)
        let d = detail
        let episode = d?.episodes.first { $0.season == target.season && $0.episode == target.episode }
        let next: PlayTarget? = {
            guard let s = target.season, let e = target.episode, let n = d?.episodeAfter(s, e) else { return nil }
            return PlayTarget(title: ref, season: n.season, episode: n.episode)
        }()
        let progress = library.entry(ref.id, season: target.season, episode: target.episode)
        let resumable = progress.map { !$0.watched && $0.positionMs > 0 } ?? false
        let fraction: Double? = resumable ? progress?.durationMs.flatMap { $0 > 0 ? min(1, Double(progress!.positionMs) / Double($0)) : nil } : nil
        let left: String? = resumable ? progress?.durationMs.map { timeLeft(max(0, $0 - progress!.positionMs)) } : nil
        let genres = d?.genres.prefix(2).joined(separator: ", ")
        let facts = [ref.year, episode == nil ? d?.runtime : nil, d?.rating, genres?.isEmpty == false ? genres : nil].compactMap { $0 }
        let about = episode?.overview ?? d?.description
        let label = episodeLabel(target.season, target.episode)
        // Finished here (back from the player): the next episode comes first.
        let nextFirst = !resumable && next != nil

        ZStack(alignment: .leading) {
            Color.clear
                .overlay {
                    if let bg = d?.background, let url = URL(string: bg) { RemoteImage(url: url, points: 1600) }
                }
                .clipped()
                .ignoresSafeArea()
            LinearGradient(stops: [
                .init(color: .black.opacity(0.94), location: 0),
                .init(color: .black.opacity(0.82), location: 0.45),
                .init(color: .clear, location: sizeClass == .compact ? 1 : 0.8),
            ], startPoint: .leading, endPoint: .trailing)
            .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(ref.name).font(.system(size: 38, weight: .bold)).foregroundStyle(Palette.text).lineLimit(2)
                    if !facts.isEmpty { Text(facts.joined(separator: "  ·  ")).foregroundStyle(Palette.muted) }
                    if let line = resumeEpisodeLine(target, d) { Text(line).font(.headline).foregroundStyle(Palette.text) }
                    if let about { Text(about).foregroundStyle(Palette.text.opacity(0.9)).lineLimit(4) }
                    if let fraction, let left {
                        HStack(spacing: 12) {
                            ProgressLine(fraction: fraction).frame(width: 160)
                            Text(left).font(.footnote).foregroundStyle(Palette.muted)
                        }
                        .padding(.top, 14)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        if resumable {
                            ResumeAction(icon: "play.fill", label: ["Resume", label].compactMap { $0 }.joined(separator: "  ·  "), prominent: true) {
                                play(target, fromStart: false)
                            }
                        }
                        if nextFirst, let next {
                            ResumeAction(icon: "forward.end.fill", label: "Next episode  ·  \(episodeLabel(next.season, next.episode) ?? "")", prominent: true) {
                                play(next, fromStart: false)
                            }
                        }
                        ResumeAction(icon: "arrow.counterclockwise", label: "Play from beginning", prominent: !resumable && !nextFirst) {
                            play(target, fromStart: true)
                        }
                        ResumeAction(icon: "info.circle", label: ref.kind == .series ? "Episodes and more" : "More about this film") {
                            replaceWithTitle()
                        }
                        if let next, !nextFirst {
                            ResumeAction(icon: "forward.end", label: "Next episode  ·  \(episodeLabel(next.season, next.episode) ?? "")") {
                                play(next, fromStart: false)
                            }
                        }
                    }
                    .padding(.top, 14)
                }
                .frame(maxWidth: 520, alignment: .leading)
                .padding(.horizontal, Spacing.page)
                .padding(.vertical, 40)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .task(id: ref.id) {
            let known: TitleDetail? = FolderLibrary.isUnmatched(ref)
                ? app.folder.detail(ref)
                : try? await app.catalog.around(ref, season: target.season, episode: target.episode)
            detail = known.map(app.shaped)
        }
    }

    private func play(_ target: PlayTarget, fromStart: Bool) {
        app.start(target, fromStart: fromStart)
    }

    /// The title page in place of this one.
    private func replaceWithTitle() {
        var path = app.paths[app.tab] ?? []
        if case .resume(let r)? = path.last, r.id == ref.id { path.removeLast() }
        path.append(.title(ref))
        app.paths[app.tab] = path
    }
}

/// "S2 E3 · The episode's name", or nil for a film.
private func resumeEpisodeLine(_ target: PlayTarget, _ detail: TitleDetail?) -> String? {
    guard let label = episodeLabel(target.season, target.episode) else { return nil }
    let name = detail?.episodes.first { $0.season == target.season && $0.episode == target.episode }?.title
    return [label, name].compactMap { $0 }.joined(separator: "  ·  ")
}

/// A full-width action in a panel: an icon and one label.
private struct ResumeAction: View {
    let icon: String
    let label: String
    var prominent = false
    let action: () -> Void

    var body: some View {
        WithPerceptionTracking {
            Button(action: action) {
                HStack(spacing: 12) {
                    Image(systemName: icon).frame(width: 22)
                    Text(label).font(.headline)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 18).padding(.vertical, 14)
                .foregroundStyle(prominent ? .black : Palette.text)
                .background(prominent ? Color.white : Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(PressStyle())
        }
    }
}
