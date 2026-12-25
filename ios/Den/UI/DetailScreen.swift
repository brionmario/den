// The title page, from android/.../ui/DetailScreen.kt at 5570daf, laid out for touch.
import DenCore
import DenServices
import SwiftUI
import Perception

/// Detail: decide to watch this title (or one of its episodes).
struct DetailScreen: View {
    let ref: TitleRef

    @Environment(AppModel.self) private var app
    // What is already known draws on the first frame: a title opened before, or one prefetched.
    @State private var detail: TitleDetail?
    @State private var complete = false
    @State private var error: String?
    @State private var attempt = 0
    @State private var started = false

    var body: some View {
        WithPerceptionTracking {
            Group {
                if let d = detail {
                    DetailBody(d: app.shaped(d), all: app.listed(d), complete: complete)
                } else if let error {
                    Message("Couldn't load \(ref.name)", body: error, action: "Try again") { attempt += 1 }
                        .frame(maxHeight: .infinity)
                } else {
                    DetailPlaceholder(ref: ref)
                }
            }
            .navigationTitle(detail == nil ? ref.name : "")
            .navigationBarTitleDisplayMode(.inline)
            .clearTopBar()
            .task(id: "\(ref.id)#\(attempt)") {
                if !started {
                    started = true
                    detail = app.catalog.knownDetail(ref)
                    complete = app.catalog.hasDetail(ref)
                }
                if FolderLibrary.isUnmatched(ref) {
                    detail = app.folder.detail(ref)
                    complete = true
                    if detail == nil { error = "It isn't in your folder any more." }
                }
                guard !complete else { return }
                error = nil
                do {
                    for try await d in app.catalog.detailUpdates(ref) { detail = d }
                    complete = true
                } catch is CancellationError {
                } catch {
                    if !Task.isCancelled { self.error = error.localizedDescription }
                }
            }
        }
    }
}

/// The card's own title and year where the page will be, while the first provider answers.
private struct DetailPlaceholder: View {
    let ref: TitleRef
    var body: some View {
        WithPerceptionTracking {
            VStack(alignment: .leading, spacing: 10) {
                Text(ref.name).font(.largeTitle.weight(.bold)).foregroundStyle(Palette.text).lineLimit(2)
                Text([ref.year, "Loading…"].compactMap { $0 }.joined(separator: "  ·  ")).foregroundStyle(Palette.muted)
                Spacer()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.page)
            .padding(.top, 40)
        }
    }
}

/// What a round button opens over the page.
private enum Extra: String, Identifiable {
    case cast = "Cast", similar = "More like this", about = "About"
    var id: String { rawValue }
}

private struct DetailBody: View {
    let d: TitleDetail
    /// With the episodes that can be asked for too.
    let all: TitleDetail
    let complete: Bool

    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.openURL) private var openURL
    @State private var season: Int?
    @State private var extra: Extra?

    var body: some View {
        WithPerceptionTracking {
            let library = app.library.state
            let title = d.ref
            let seasons = all.seasons
            let continueAt = continuePoint(d, library)
            let notOut = Release.notOutYet(title, Release.today())
            let primary = primaryTarget(continueAt, notOut)
            let progress = primary.flatMap { library.entry(title.id, season: $0.season, episode: $0.episode) }
            let resuming = progress.map { !$0.watched && $0.positionMs > 0 } ?? false
            let label = primaryLabel(primary, continueAt, resuming)
            let fraction: Double? = resuming ? progress?.durationMs.flatMap { $0 > 0 ? min(1, Double(progress!.positionMs) / Double($0)) : nil } : nil
            let left: String? = resuming ? progress?.durationMs.map { timeLeft(max(0, $0 - progress!.positionMs)) } : nil
            let inFolder = app.folder.title(title.id) != nil
            let showEpisodes = title.kind == .series && !seasons.isEmpty && (title.imdbId != nil || inFolder)
            let shownSeason = season ?? defaultSeason(nil, continueAt, seasons.map { SeasonCount(season: $0, episodes: all.episodesIn($0).count) }) ?? seasons.first

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Hero(d: d)
                    VStack(alignment: .leading, spacing: 12) {
                        TitleLogo(title: title, size: sizeClass == .compact ? CGSize(width: 260, height: 96) : CGSize(width: 420, height: 140),
                                  font: .system(size: sizeClass == .compact ? 34 : 52, weight: .bold))
                        Text(facts(seasons).joined(separator: "  ·  ")).font(.subheadline).foregroundStyle(Palette.muted)
                        if let story = d.description {
                            Button { extra = .about } label: {
                                Text(story).font(.body).foregroundStyle(Palette.text).lineLimit(3).multilineTextAlignment(.leading)
                            }
                            .buttonStyle(.plain)
                            .frame(maxWidth: 680, alignment: .leading)
                        }
                        if notOut { ComingLine(title: title) }
                        // How far in, on its own line above the buttons: the buttons carry one label each.
                        if let fraction, let left {
                            HStack(spacing: 12) {
                                ProgressLine(fraction: fraction).frame(width: 160)
                                Text([episodeLabel(primary?.season, primary?.episode), left].compactMap { $0 }.joined(separator: "  ·  "))
                                    .font(.footnote).foregroundStyle(Palette.muted)
                            }
                            .padding(.top, 4)
                        }
                        actions(primary: primary, label: label)
                            .padding(.top, 6)
                        if app.folder.connected, !notOut { WhereLine(title: title, inFolder: inFolder, canAsk: primary != nil) }
                        if title.imdbId == nil && !notOut && !inFolder && app.debridConnected {
                            Text("No IMDb ID is known for this title, so sources can't be looked up.")
                                .font(.footnote).foregroundStyle(Palette.muted)
                        }
                    }
                    .padding(.horizontal, Spacing.page)
                    .padding(.top, sizeClass == .compact ? -170 : -260)

                    if title.kind == .series && !showEpisodes && !complete {
                        Text("Loading episodes…").foregroundStyle(Palette.muted).padding(.horizontal, Spacing.page).padding(.top, Spacing.section)
                    }
                    if showEpisodes, let shownSeason {
                        EpisodeSection(
                            d: all,
                            seasons: seasons,
                            season: Binding(get: { shownSeason }, set: { season = $0 }),
                            current: primary
                        )
                        .padding(.top, Spacing.section)
                    }
                    if !d.sources.isEmpty {
                        Text("Data from " + d.sources.joined(separator: " and "))
                            .font(.caption).foregroundStyle(Palette.muted)
                            .padding(.horizontal, Spacing.page).padding(.top, Spacing.section)
                    }
                }
                .padding(.bottom, 40)
            }
            .ignoresSafeArea(edges: .top)
            .task(id: d.ref.id) { app.library.touch(title) }
            .sheet(item: $extra) { extra in
                WithPerceptionTracking {
                    ExtraSheet(d: d, extra: extra)
                }
            }
        }
    }

    @ViewBuilder private func actions(primary: PlayTarget?, label: String?) -> some View {
        let title = d.ref
        let library = app.library.state
        let inLibrary = library.titles.contains { $0.title.id == title.id }
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: Spacing.buttons + 6) {
                if let primary, let label {
                    PlayPill(label: label) { app.start(primary) }
                    // Play starts a source by itself in these modes; this is the way to the list.
                    // So is it for a title that Play takes from the folder.
                    if !app.folderOnly, title.imdbId != nil,
                       app.folder.file(primary) != nil ? app.debridConnected : app.settings.state.playMode.startsAlone {
                        Button { app.open(.sources(primary, choose: true)) } label: {
                            Label("Choose source", systemImage: "list.bullet.rectangle")
                                .font(.headline)
                                .padding(.horizontal, 20).padding(.vertical, 12)
                                .foregroundStyle(Palette.text)
                                .glass(Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                if let trailer = d.trailer, let url = URL(string: "https://www.youtube.com/watch?v=\(trailer)") {
                    RoundAction(icon: "play.rectangle", label: "Trailer") { openURL(url) }
                }
                RoundAction(icon: inLibrary ? "checkmark" : "plus", label: inLibrary ? "In watchlist" : "Watchlist") {
                    app.library.toggle(title)
                }
                if title.kind == .movie, primary != nil, app.keepsHistory {
                    let watched = library.entry(title.id)?.watched == true
                    RoundAction(icon: watched ? "checkmark.circle.fill" : "checkmark.circle", label: watched ? "Watched" : "Mark watched") {
                        app.library.setWatched(title.id, season: nil, episode: nil, watched: !watched)
                    }
                }
                if app.catalog.extrasActive {
                    RoundAction(icon: "person.2", label: "Cast") { extra = .cast }
                    RoundAction(icon: "square.stack", label: "More like this") { extra = .similar }
                }
                RoundAction(icon: "info.circle", label: "About") { extra = .about }
            }
            .padding(.vertical, 4)
        }
        .compatScrollClipDisabled()
    }

    private func facts(_ seasons: [Int]) -> [String] {
        let title = d.ref
        let count = seasons.filter { $0 > 0 }.count
        let length: String? = title.kind == .series && count > 0 ? (count == 1 ? "1 season" : "\(count) seasons") : d.runtime
        let genres = d.genres.prefix(3).joined(separator: ", ")
        return [title.year, length, d.rating, genres.isEmpty ? nil : genres].compactMap { $0 }
    }

    private func primaryTarget(_ continueAt: Episode?, _ notOut: Bool) -> PlayTarget? {
        let title = d.ref
        if notOut && app.folder.title(title.id) == nil { return nil }
        if title.kind == .movie { return app.canPlay(PlayTarget(title: title)) ? PlayTarget(title: title) : nil }
        if let c = continueAt { return PlayTarget(title: title, season: c.season, episode: c.episode) }
        return d.episodes.filter { $0.season > 0 }
            .min { ($0.season, $0.episode) < ($1.season, $1.episode) }
            .map { PlayTarget(title: title, season: $0.season, episode: $0.episode) }
    }

    private func primaryLabel(_ target: PlayTarget?, _ continueAt: Episode?, _ resuming: Bool) -> String? {
        guard let target else { return nil }
        if d.ref.kind == .movie { return resuming ? "Resume" : "Play" }
        let episode = episodeLabel(target.season, target.episode) ?? ""
        return continueAt != nil ? "Continue \(episode)" : "Play \(episode)"
    }
}

/// Whether the folder has the title, and how it is coming along when it was asked for.
private struct WhereLine: View {
    let title: TitleRef
    let inFolder: Bool
    let canAsk: Bool
    @Environment(AppModel.self) private var app

    var body: some View {
        WithPerceptionTracking {
            if let words {
                Label(words, systemImage: inFolder ? "checkmark" : "folder")
                    .font(.footnote).foregroundStyle(Palette.muted)
            }
        }
    }

    private var words: String? {
        if inFolder { return ["In your folder", app.asksInstead ? coming : nil].compactMap { $0 }.joined(separator: "  ·  ") }
        // An account plays what the folder hasn't got.
        if app.debridConnected { return nil }
        return coming ?? (canAsk ? "Not in your folder. Press Play to ask for it." : "Not in your folder")
    }

    /// How what was asked for of it is coming along.
    private var coming: String? {
        guard let asked = app.requests.coming(title) else { return nil }
        let words = app.requests.stage(asked.key).line
        return asked.wanted.part.words.map { "\($0): \(words)" } ?? words
    }
}

/// The backdrop across the top, fading into the page.
private struct Hero: View {
    let d: TitleDetail
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        WithPerceptionTracking {
            Backdrop(url: d.background ?? Artwork.backdrop(d.ref)).frame(height: sizeClass == .compact ? 480 : 600)
        }
    }
}

/// A round button with its name under it: on a touch screen every name shows.
private struct RoundAction: View {
    let icon: String
    let label: String
    let action: () -> Void

    var body: some View {
        WithPerceptionTracking {
            Button(action: action) {
                VStack(spacing: 6) {
                    Image(systemName: icon)
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 46, height: 46)
                        .glass(Circle())
                    Text(label).font(.caption).lineLimit(1)
                }
                .foregroundStyle(Palette.text)
                .frame(minWidth: 64)
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(label)
        }
    }
}

/// A thin bar showing how far in: accent over a faint track.
struct ProgressLine: View {
    let fraction: Double
    var square = false

    var body: some View {
        WithPerceptionTracking {
            GeometryReader { geo in
                WithPerceptionTracking {
                    ZStack(alignment: .leading) {
                        Color.white.opacity(0.3)
                        Palette.accent.frame(width: geo.size.width * min(max(fraction, 0), 1))
                    }
                }
            }
            .frame(height: 4)
            .clipShape(RoundedRectangle(cornerRadius: square ? 0 : 2))
        }
    }
}

/// When a title that isn't out yet comes out, where Play would be.
private struct ComingLine: View {
    let title: TitleRef
    var body: some View {
        WithPerceptionTracking {
            let day = Release.fullDay(title.released)
            let headline: String = {
                guard let day else { return title.year.map { "Coming \($0.prefix(4))" } ?? "Coming soon" }
                return title.kind == .movie ? "In cinemas \(day)" : "Starts \(day)"
            }()
            HStack(spacing: 12) {
                Image(systemName: "calendar")
                    .foregroundStyle(Palette.accent)
                    .frame(width: 36, height: 36)
                    .background(Palette.surfaceHigh, in: RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 2) {
                    Text(headline).font(.headline).foregroundStyle(Palette.text)
                    Text("Not out to stream yet. Play appears here once it is.").font(.footnote).foregroundStyle(Palette.muted)
                }
            }
            .padding(.top, 6)
        }
    }
}

/// Season tabs and the season's episodes as a row of cards: tap plays, the menu marks watched.
private struct EpisodeSection: View {
    let d: TitleDetail
    let seasons: [Int]
    @Binding var season: Int
    let current: PlayTarget?

    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        WithPerceptionTracking {
            let library = app.library.state
            let episodes = d.episodesIn(season)
            VStack(alignment: .leading, spacing: 14) {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Spacing.buttons) {
                            ForEach(seasons, id: \.self) { s in
                                WithPerceptionTracking {
                                    Button { season = s } label: {
                                        VStack(spacing: 5) {
                                            Text(s == 0 ? "Specials" : "Season \(s)")
                                                .font(.headline)
                                                .foregroundStyle(s == season ? Palette.text : Palette.muted)
                                            Capsule().fill(s == season ? Color.white : .clear).frame(width: 28, height: 3)
                                        }
                                        .padding(.horizontal, 8).padding(.vertical, 4)
                                    }
                                    .buttonStyle(.plain)
                                    .id(s)
                                }
                            }
                        }
                        .padding(.horizontal, Spacing.page - 8)
                    }
                    .onAppear { proxy.scrollTo(season, anchor: .center) }
                }
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: Spacing.cards) {
                            ForEach(episodes, id: \.episode) { e in
                                WithPerceptionTracking {
                                    EpisodeCard(title: d.ref, e: e, progress: library.entry(d.ref.id, season: e.season, episode: e.episode),
                                                isCurrent: current?.season == e.season && current?.episode == e.episode,
                                                width: sizeClass == .compact ? 250 : 300)
                                        .id(e.episode)
                                }
                            }
                        }
                        .padding(.horizontal, Spacing.page)
                        .padding(.vertical, 2)
                    }
                    // Opens at the episode to play; another season starts from its first.
                    .onAppear { if let current, current.season == season, let at = current.episode { proxy.scrollTo(at, anchor: .center) } }
                    .id(season)
                }
                if app.keepsHistory {
                    Text("Touch and hold an episode to mark it watched or unwatched.")
                        .font(.caption).foregroundStyle(Palette.muted)
                        .padding(.horizontal, Spacing.page)
                }
            }
        }
    }
}

private struct EpisodeCard: View {
    let title: TitleRef
    let e: EpisodeInfo
    let progress: WatchProgress?
    let isCurrent: Bool
    let width: CGFloat

    @Environment(AppModel.self) private var app

    var body: some View {
        WithPerceptionTracking {
            let target = PlayTarget(title: title, season: e.season, episode: e.episode)
            let watched = progress?.watched == true
            let fraction: Double? = progress.flatMap { p in
                guard !p.watched, p.positionMs > 0, let d = p.durationMs, d > 0 else { return nil }
                return min(1, Double(p.positionMs) / Double(d))
            }
            let missing = app.asksInstead && app.folder.file(target) == nil
            let state: String? = {
                if missing, let asked = app.requests.coming(title, Part(season: e.season, episode: e.episode)) { return app.requests.stage(asked.key).line }
                if missing, !watched, app.folder.title(title.id) != nil { return "Not in your folder" }
                if watched { return "Watched" }
                if let p = progress, p.positionMs > 0, let d = p.durationMs { return timeLeft(max(0, d - p.positionMs)) }
                return e.released.flatMap(Release.fullDay)
            }()
            Button { app.start(target) } label: {
                VStack(alignment: .leading, spacing: 6) {
                    ZStack(alignment: .topTrailing) {
                        if let url = (e.thumbnail ?? Artwork.backdrop(title)).flatMap(URL.init(string:)) {
                            RemoteImage(url: url, points: width, fallback: Artwork.backdrop(title).flatMap(URL.init(string:)))
                        } else {
                            Palette.surfaceHigh
                        }
                        if watched {
                            Image(systemName: "checkmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.black)
                                .frame(width: 22, height: 22)
                                .background(.white, in: Circle())
                                .padding(8)
                        }
                        if let fraction {
                            VStack { Spacer(); ProgressLine(fraction: fraction).padding(10) }
                        }
                    }
                    .frame(width: width, height: width * 9 / 16)
                    .opacity(missing && app.folder.title(title.id) != nil ? 0.5 : 1)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white, lineWidth: isCurrent ? 2 : 0))
                    Text("EPISODE \(e.episode)").font(.caption2.weight(.semibold)).foregroundStyle(Palette.muted).padding(.top, 2)
                    Text(e.title).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).lineLimit(1)
                    if let overview = e.overview {
                        Text(overview).font(.footnote).foregroundStyle(Palette.muted).lineLimit(3)
                    }
                    if let state { Text(state).font(.caption).foregroundStyle(Palette.muted) }
                }
                .multilineTextAlignment(.leading)
                .frame(width: width, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .contextMenu {
                Button { app.start(target) } label: { Label("Play", systemImage: "play.fill") }
                if app.keepsHistory {
                    Button {
                        app.library.setWatched(title.id, season: e.season, episode: e.episode, watched: !watched)
                    } label: {
                        Label(watched ? "Mark unwatched" : "Mark watched", systemImage: watched ? "circle" : "checkmark.circle")
                    }
                }
            }
        }
    }
}

/// Cast, titles like this one, or the whole story, in a sheet. Cast and More like this load when opened.
private struct ExtraSheet: View {
    let d: TitleDetail
    let extra: Extra

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var cast: [CastMember]?
    @State private var similar: [TitleRef]?

    var body: some View {
        WithPerceptionTracking {
            PlainStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        switch extra {
                        case .about: about
                        case .cast: castGrid
                        case .similar: similarGrid
                        }
                    }
                    .padding(.vertical, 20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(Palette.background)
                .navigationTitle(extra.rawValue)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .compatLeading) { Text(d.ref.name).font(.headline).foregroundStyle(Palette.muted) }
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
            }
            .compatLargeOnly()
            .task {
                switch extra {
                case .cast: cast = (try? await app.catalog.cast(d.ref)) ?? []
                case .similar: similar = (try? await app.catalog.similar(d.ref)) ?? []
                case .about: break
                }
            }
        }
    }

    private var about: some View {
        VStack(alignment: .leading, spacing: 14) {
            let facts = [d.ref.year, d.runtime, d.rating].compactMap { $0 }
            if !facts.isEmpty { Text(facts.joined(separator: "  ·  ")).foregroundStyle(Palette.muted) }
            if !d.genres.isEmpty { Text(d.genres.joined(separator: ", ")).foregroundStyle(Palette.muted) }
            if let story = d.description { Text(story).font(.title3).foregroundStyle(Palette.text) }
        }
        .padding(.horizontal, Spacing.page)
        .frame(maxWidth: 760, alignment: .leading)
    }

    @ViewBuilder private var castGrid: some View {
        if let cast {
            if cast.isEmpty {
                note("No cast is listed for this title.")
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 20, alignment: .top)], spacing: 22) {
                    ForEach(Array(cast.enumerated()), id: \.offset) { _, c in
                        WithPerceptionTracking {
                            VStack(spacing: 6) {
                                ZStack {
                                    Palette.surfaceHigh
                                    Text(c.name.split(separator: " ").prefix(2).compactMap { $0.first.map { String($0).uppercased() } }.joined())
                                        .font(.title3.weight(.semibold)).foregroundStyle(Palette.muted)
                                    if let p = c.photo, let url = URL(string: p) { RemoteImage(url: url, points: 90) }
                                }
                                .frame(width: 84, height: 84)
                                .clipShape(Circle())
                                Text(c.name).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text).lineLimit(1)
                                if let role = c.role { Text(role).font(.caption).foregroundStyle(Palette.muted).lineLimit(1) }
                            }
                            .multilineTextAlignment(.center)
                        }
                    }
                }
                .padding(.horizontal, Spacing.page)
            }
        } else {
            Loading(label: "Loading the cast…")
        }
    }

    @ViewBuilder private var similarGrid: some View {
        if let similar {
            if similar.isEmpty {
                note("No titles like this are listed.")
            } else {
                PosterGrid(items: similar, open: { t in
                    dismiss()
                    app.openTitle(t)
                })
            }
        } else {
            Loading(label: "Loading titles like this…")
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).foregroundStyle(Palette.muted).padding(.horizontal, Spacing.page)
    }
}
