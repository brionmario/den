// The Sources page, from android/.../ui/SourcesScreen.kt at 5570daf, laid out for touch.
import DenCore
import DenServices
import SwiftUI
import Perception
import UIKit

/// The label shown in the quality column and on the filters: 2160p reads as 4K.
private func qualityLabel(_ s: StreamCandidate, _ info: ReleaseInfo) -> String {
    switch s.quality ?? info.resolution {
    case "2160p": return "4K"
    case nil: return "Other"
    case let q?: return q
    }
}

/// Filters offered: 4K, 1080p and 720p, with anything lower or unknown under Other.
private let FILTERS: Set<String> = ["4K", "1080p", "720p"]
private func filterOf(_ label: String?) -> String { label.flatMap { FILTERS.contains($0) ? $0 : nil } ?? "Other" }

/// At most this many audio languages are offered as filters, the most useful first.
private let MAX_AUDIO = 6

/// One source and what the page reads from its name, worked out once off the main actor.
private struct Row: Identifiable, Sendable {
    let stream: StreamCandidate
    let info: ReleaseInfo
    let quality: String
    let audios: Set<String>
    var id: String { streamKey(stream) }
}

/// Sources: pick one stream to play.
struct SourcesScreen: View {
    let target: PlayTarget
    let autoPlay: Bool
    let fromStart: Bool
    /// Opened with Choose source: the list, and nothing starts by itself.
    var choose = false

    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @Environment(\.horizontalSizeClass) private var sizeClass

    @State private var rows: [Row]?
    @State private var liked: StreamCandidate?
    @State private var omitted = 0
    @State private var cinemaHidden = 0
    @State private var ownLanguage: String?
    @State private var showAll = false
    @State private var loadError: String?
    @State private var playError: String?
    // Sources that wouldn't start, here or in the player: marked on the list and not tried again.
    @State private var failedKeys: Set<String> = []
    @State private var retryNote: String?
    @State private var preparing: StreamCandidate?
    @State private var handedOff = false
    @State private var job: Task<Void, Never>?
    @State private var attempt = 0
    @State private var filter: String?
    @State private var audio: String?
    // Torrents already in the debrid account and ready: these start at once. Nil until read.
    @State private var ready: Set<String>?
    @State private var accountMiss = false
    @State private var filtersOpen = false
    // The source the player left for this list, read once when the page opens.
    @State private var switched: Switched?
    @State private var readSwitched = false
    @State private var autoStarted = false
    @State private var autoPick: StreamCandidate?
    @State private var decided = false
    // A link ready for an external player, waiting for the viewer to pick the app.
    @State private var external: ExternalLink?

    var body: some View {
        WithPerceptionTracking {
            content
                // While a source is prepared, and on the way to the player, a quiet screen instead of the list.
                .overlay {
                    if preparing != nil || starting {
                        PreparingScreen(
                            target: target,
                            status: preparing != nil ? "Getting it ready on \(app.settings.state.debrid.label)" : handedOff ? "Starting" : "Finding the best source",
                            note: preparing != nil ? retryNote : nil,
                            action: preparing == nil ? nil : (autoStarted || starting) ? "Show other sources" : "Cancel",
                            onAction: cancelPreparing
                        )
                        .transition(.opacity)
                    }
                }
                .navigationTitle(heading)
                .navigationBarTitleDisplayMode(.inline)
                // Opened from the player's Sources: Back goes back to the video, as a tap on the
                // source playing now does, from the same minute. After a source failed, Back leaves.
                .navigationBarBackButtonHidden(carryOn != nil)
                .toolbar {
                    // The condition sits inside each item: iPadOS 15 toolbars can't leave one out.
                    ToolbarItem(placement: .compatLeading) {
                        if let carryOn {
                            Button { play(carryOn) } label: { Image(systemName: "chevron.left") }
                                .accessibilityLabel("Back to the video")
                        }
                    }
                    // Not while a source is prepared: the player can't open over the filter panel.
                    ToolbarItem(placement: .primaryAction) {
                        if canFilter && !starting && preparing == nil {
                            Button { filtersOpen = true } label: {
                                Label("Filter", systemImage: filter != nil || audio != nil ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                            }
                            .popover(isPresented: $filtersOpen) { WithPerceptionTracking { filterPanel } }
                        }
                    }
                }
                .onAppear(perform: takeSwitched)
                // The player can come back to this same page (Other sources, or its sources ran out).
                .compatOnChange(of: app.switched?.target == target) { mine in if mine { handedBack() } }
                .task { ready = (try? await app.playback.ready()) ?? [] }
                .task(id: attempt) { await load() }
                .compatOnChange(of: decideKey) { _ in autoStart() }
                .onDisappear { if !handedOff { job?.cancel() } }
                .confirmationDialog("Open in", isPresented: Binding(get: { external != nil }, set: { if !$0 { external = nil } }), titleVisibility: .visible) {
                    Button("VLC") { openExternal(.vlc) }
                    Button("Infuse") { openExternal(.infuse) }
                    Button("Cancel", role: .cancel) { external = nil }
                } message: {
                    Text("That app gets the debrid link, and progress isn't tracked.")
                }
        }
    }

    // MARK: Content

    @ViewBuilder private var content: some View {
        let prefs = app.settings.state
        if !app.playback.debridReady() {
            Message(
                "This isn't in your folder",
                body: "Den is playing from your folder only. To play this, choose TorBox, Real-Debrid or AllDebrid under Play from on your computer's admin page.",
                action: "Open Settings"
            ) { app.openSettings(.keys) }
            .frame(maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    header
                    list
                }
                .padding(.horizontal, sizeClass == .compact ? 12 : Spacing.page)
                .padding(.vertical, 20)
                .frame(maxWidth: 1100)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var heading: String {
        [target.title.name, episodeLabel(target.season, target.episode)].compactMap { $0 }.joined(separator: " · ")
    }

    /// When this page starts a source by itself, it says it is loading until it has decided,
    /// and while that source prepares, so the list doesn't flash up on the way to the player.
    private var startsAlone: Bool {
        let prefs = app.settings.state
        return autoPlay || (!listOnly && (prefs.playMode.maxResolution != nil || prefs.playMode == .account))
    }
    /// The source the player left for this list, when Back should carry on with it.
    private var carryOn: StreamCandidate? {
        guard let s = switched, !s.failed, preparing == nil, !handedOff else { return nil }
        return rows?.first { streamKey($0.stream) == s.stream }?.stream
    }

    /// Only the list: opened from the player (Other sources, or after a source failed), or with Choose source.
    private var listOnly: Bool { switched != nil || choose }
    private var starting: Bool { startsAlone && (!decided || (autoPick != nil && (preparing != nil || handedOff))) }

    @ViewBuilder private var header: some View {
        let prefs = app.settings.state
        VStack(alignment: .leading, spacing: 10) {
            Text("Sources from \(prefs.indexer.label) · played through \(prefs.debrid.label)")
                .font(.footnote).foregroundStyle(Palette.muted)
            let active = [filter, audio.flatMap { a in audioChoices.first { $0.code == a }.map { "\($0.name) audio" } }].compactMap { $0 }
            if let shown, !shown.isEmpty, !active.isEmpty || !summary.isEmpty {
                HStack(spacing: 8) {
                    ForEach(active, id: \.self) { label in
                        WithPerceptionTracking {
                            Button { filtersOpen = true } label: {
                                Text(label).font(.footnote.weight(.semibold)).foregroundStyle(Palette.accent)
                                    .padding(.horizontal, 9).padding(.vertical, 3)
                                    .background(Palette.accentWash, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if !summary.isEmpty { Text(summary).font(.footnote).foregroundStyle(Palette.muted) }
                }
            }
            if let playError { Text(playError).foregroundStyle(Palette.error) }
            if let switched, switched.failedKeys.count > 1, preparing == nil, playError == nil {
                Text("\(switched.failedKeys.count) sources wouldn't start on this device. They're marked below.").foregroundStyle(Palette.error)
            }
            // From the player: whichever source is picked starts where it left off.
            if switched != nil, preparing == nil,
               let at = app.library.state.entry(target.title.id, season: target.season, episode: target.episode),
               !at.watched, at.positionMs > 5_000 {
                Text("The source you pick starts at \(clock(at.positionMs)), where you were.").foregroundStyle(Palette.accent)
            }
            if accountMiss && preparing == nil {
                Text("Nothing for this \(kindWord) is in your \(prefs.debrid.label) account yet, so pick a source.").foregroundStyle(Palette.muted)
            }
            if let shown, !shown.isEmpty, sizeClass != .compact { ColumnHeader() }
        }
        .padding(.bottom, 8)
    }

    @ViewBuilder private var list: some View {
        let prefs = app.settings.state
        if let loadError {
            Message("Couldn't load sources", body: loadError, action: "Try again") { attempt += 1 }
        } else if let shown {
            if shown.isEmpty && cinemaHidden > 0 && filter == nil {
                let inLibrary = app.library.state.titles.contains { $0.title.id == target.title.id }
                Message(
                    "Only cinema copies so far",
                    body: "Every source \(prefs.indexer.label) has for this \(kindWord) was recorded in a cinema, so Den hides them. "
                        + "A proper copy usually turns up once it is out to stream or on disc.",
                    action: inLibrary ? "In watchlist" : "Watchlist"
                ) { app.library.toggle(target.title) }
            } else if shown.isEmpty {
                Message(
                    "No sources found",
                    body: "\(prefs.indexer.label) has nothing for this \(target.season != nil ? "episode" : "title")"
                        + (omitted > 0 ? " (\(omitted) direct links skipped)" : "") + ". Try the other indexer in Settings."
                )
            } else {
                ForEach(shown) { row in
                    WithPerceptionTracking {
                        SourceRow(
                            row: row,
                            inAccount: ready?.contains(row.stream.infoHash) == true,
                            like: likeLabel(row.stream),
                            failed: failedKeys.contains(row.id),
                            enabled: preparing == nil,
                            compact: sizeClass == .compact,
                            preparing: preparing.map(streamKey) == row.id
                        ) { play(row.stream) }
                    }
                }
                if !expanded && !rest.isEmpty {
                    Button { showAll = true } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Show all \(inFilter.count) sources").font(.headline)
                            Text(filter != nil || audio != nil ? "Every one your filters keep, in the same order" : "Every quality, size and language, in the same order")
                                .font(.footnote).foregroundStyle(Palette.muted)
                        }
                        .foregroundStyle(Palette.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16).padding(.vertical, 14)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Palette.outline))
                    }
                    .buttonStyle(PressStyle())
                    .disabled(preparing != nil)
                    .padding(.top, 6)
                }
            }
        } else if preparing == nil {
            Loading(label: rows == nil ? "Finding sources…" : "Starting…")
        }
    }

    private var kindWord: String { target.season != nil ? "episode" : "film" }

    private func likeLabel(_ s: StreamCandidate) -> String? {
        let key = streamKey(s)
        if failedKeys.contains(key) { return "COULDN'T PLAY ON THIS IPAD" }
        if let switched, key == switched.stream { return switched.failed ? "COULDN'T PLAY ON THIS IPAD" : "PLAYING NOW · TAP TO CARRY ON" }
        guard s == liked else { return nil }
        return target.season != nil ? "LIKE THE LAST EPISODE YOU PLAYED" : "LAST PLAYED"
    }

    // MARK: Filtering

    private struct AudioChoice: Hashable { let code: String; let name: String }

    /// Audio filters, only when there is a choice: the film's own language, then yours, then the most common.
    private var audioChoices: [AudioChoice] {
        guard let rows else { return [] }
        let prefs = app.settings.state
        let choices = SourceRules.audioChoices(rows.map(\.audios), ownLanguage, prefs.audioLanguage ?? "en")
            // A code Den can't name (a country flag such as IN) is left under Any audio.
            .compactMap { code -> AudioChoice? in
                guard let name = languageName(code.lowercased()), name.lowercased() != code.lowercased() else { return nil }
                return AudioChoice(code: code, name: name)
            }
            .prefix(MAX_AUDIO)
        return choices.count > 1 ? Array(choices) : []
    }

    private func hasAudio(_ r: Row, _ a: String?) -> Bool { a == nil || r.audios.contains(a!) }
    private func hasQuality(_ r: Row, _ q: String?) -> Bool { q == nil || filterOf(r.quality) == q }

    /// Quality filters in the list's own order (best first), only when there is a choice.
    private var qualities: [String] {
        var seen: [String] = []
        for r in rows ?? [] where !seen.contains(filterOf(r.quality)) { seen.append(filterOf(r.quality)) }
        return seen.count > 1 ? seen : []
    }
    private var canFilter: Bool { !qualities.isEmpty || !audioChoices.isEmpty }
    private var inFilter: [Row] { (rows ?? []).filter { hasAudio($0, audio) && hasQuality($0, filter) } }

    /// The short list: the liked release, then the best few of each quality.
    private var short: [Row] {
        let l = inFilter
        let like = l.first { $0.stream == liked }
        let others = l.filter { $0.stream != liked }
        return (like.map { [$0] } ?? []) + SourceRules.shortList(others, { filterOf($0.quality) }, { $0.stream.seeders })
    }
    private var rest: [Row] {
        let kept = Set(short.map(\.id))
        return inFilter.filter { !kept.contains($0.id) }
    }
    // Nothing healthy enough for the short list: everything is shown at once.
    private var expanded: Bool { showAll || short.isEmpty }
    private var shown: [Row]? {
        guard rows != nil, !starting else { return nil }
        return expanded ? short + rest : short
    }

    private var summary: String {
        let prefs = app.settings.state
        let mine = (prefs.audioLanguage ?? "en").lowercased()
        let ownFirst = ownLanguage.flatMap { own -> String? in
            guard own.lowercased() != mine, let name = languageName(own.lowercased()) else { return nil }
            return "\(name) audio first, its own language"
        }
        let best = (!expanded && !rest.isEmpty) ? "Best \(short.count) of \(inFilter.count)" : nil
        let inAccount = inFilter.filter { ready?.contains($0.stream.infoHash) == true }.count
        let account = inAccount > 0 ? "\(inAccount) in your \(prefs.debrid.label) account" : nil
        let cinema = cinemaHidden > 0 ? (cinemaHidden == 1 ? "1 cinema copy hidden" : "\(cinemaHidden) cinema copies hidden") : nil
        return [ownFirst, best, account, cinema].compactMap { $0 }.joined(separator: " · ")
    }

    @ViewBuilder private var filterPanel: some View {
        let all = rows ?? []
        PlainStack {
            List {
                if !qualities.isEmpty {
                    Section("Quality") {
                        ForEach([nil] + qualities.map(Optional.some), id: \.self) { q in
                            WithPerceptionTracking {
                                filterOption(q ?? "All", count: all.filter { hasAudio($0, audio) && hasQuality($0, q) }.count, on: filter == q) {
                                    filter = q
                                    // A language with no source in this quality is let go.
                                    if !all.contains(where: { hasAudio($0, audio) && hasQuality($0, q) }) { audio = nil }
                                    showAll = false
                                }
                            }
                        }
                    }
                }
                if !audioChoices.isEmpty {
                    Section("Audio") {
                        ForEach([nil] + audioChoices.map(Optional.some), id: \.self) { c in
                            WithPerceptionTracking {
                                filterOption(c?.name ?? "Any audio", count: all.filter { hasAudio($0, c?.code) && hasQuality($0, filter) }.count, on: audio == c?.code) {
                                    audio = c?.code
                                    if !all.contains(where: { hasAudio($0, c?.code) && hasQuality($0, filter) }) { filter = nil }
                                    showAll = false
                                }
                            }
                        }
                    }
                }
                if !qualities.isEmpty && !audioChoices.isEmpty {
                    Text("Each count is for your choice in the other section.").font(.footnote).foregroundStyle(Palette.muted)
                }
            }
            .navigationTitle("Filter sources")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if filter != nil || audio != nil {
                        Button("Clear") { filter = nil; audio = nil; showAll = false }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(inFilter.count == 1 ? "Show 1" : "Show \(inFilter.count)") { filtersOpen = false }
                }
            }
        }
        .frame(minWidth: 360, idealWidth: 400, minHeight: 460)
        .compatMediumAndLarge()
    }

    private func filterOption(_ label: String, count: Int, on: Bool, pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            HStack {
                Image(systemName: "checkmark").opacity(on ? 1 : 0).foregroundStyle(Palette.accent)
                Text(label).fontWeight(on ? .semibold : .regular).foregroundStyle(on ? Palette.accent : Palette.text)
                Spacer()
                Text("\(count)").font(.footnote).foregroundStyle(Palette.muted)
            }
        }
    }

    // MARK: Loading

    private func takeSwitched() {
        guard !readSwitched else { return }
        readSwitched = true
        if let s = app.switched, s.target == target {
            switched = s
            failedKeys = s.failedKeys
            app.switched = nil
        }
    }

    /// The player left for this page while it was still under it: the list again, with what
    /// the player left, as a page opened from the player shows it.
    private func handedBack() {
        // A page the player has just put another in place of leaves this to that page.
        guard app.paths[app.tab]?.last == .sources(target, autoPlay: autoPlay, fromStart: fromStart, choose: choose) else { return }
        guard let s = app.switched, s.target == target else { return }
        app.switched = nil
        switched = s
        failedKeys = s.failedKeys
        handedOff = false
        autoPick = nil
        attempt += 1
    }

    private func load() async {
        guard app.playback.debridReady() else { return }
        loadError = nil
        do {
            // The title's details say the original language: usually loaded already, and for a
            // show only this episode's season is needed.
            async let detail = try? app.catalog.around(target.title, season: target.season, episode: target.episode)
            let result = try await app.playback.sources(target)
            let d = await detail
            let own = d?.ownLanguage
            let mine = app.settings.state.audioLanguage
            let reference = app.library.state.lastRelease[target.title.id]
            let switched = self.switched
            let playback = app.playback
            // Hundreds of release names to read and rank: off the main actor, so the page keeps moving.
            let (best, list) = await Task.detached(priority: .userInitiated) { () -> (StreamCandidate?, [Row]) in
                let kept = result.streams.filter { !$0.cinema }
                let infos = Dictionary(kept.map { (streamKey($0), playback.info($0)) }, uniquingKeysWith: { a, _ in a })
                func info(_ s: StreamCandidate) -> ReleaseInfo { infos[streamKey(s)]! }
                // Best quality first; within a quality the film's own audio, then yours, then seeders.
                let sorted = kept.enumerated().sorted { a, b in
                    let qa = SourceRules.qualityRank(a.element.quality ?? info(a.element).resolution)
                    let qb = SourceRules.qualityRank(b.element.quality ?? info(b.element).resolution)
                    if qa != qb { return qa > qb }
                    let ga = SourceRules.audioGroup(info(a.element).languages, own, mine)
                    let gb = SourceRules.audioGroup(info(b.element).languages, own, mine)
                    if ga != gb { return ga < gb }
                    let sa = a.element.seeders ?? -1, sb = b.element.seeders ?? -1
                    if sa != sb { return sa > sb }
                    return a.offset < b.offset
                }.map(\.element)
                // The source the player just left goes first, so a tap on it carries on; one that
                // failed keeps its place. Else a release like the last one played of this title.
                let first = sorted.first { s in switched.map { !$0.failed && streamKey(s) == $0.stream } ?? false }
                    ?? playback.likeRelease(reference, sorted).map { sorted[$0] }
                // The same release under several hashes is listed once: the liked one, else the best seeded.
                var seen = Set<String>()
                let unique = ((first.map { [$0] } ?? []) + sorted).filter { seen.insert(SourceRules.releaseKey($0.name, $0.size)).inserted }
                let rows = unique.map { s in
                    Row(stream: s, info: info(s), quality: qualityLabel(s, info(s)), audios: SourceRules.audioLanguages(info(s).languages))
                }
                return (first, rows)
            }.value
            omitted = result.omitted
            cinemaHidden = result.streams.filter(\.cinema).count
            ownLanguage = own
            liked = best
            rows = list
        } catch is CancellationError {
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }

    // MARK: Playing

    /// True when the built-in player can play its audio, or an external player is on.
    private func plays(_ s: StreamCandidate) -> Bool {
        app.settings.state.externalPlayer
            || SourceRules.builtInAudio([app.playback.info(s).audio, s.name, s.filename].compactMap { $0 }.joined(separator: " "))
    }

    /// The sources to try in turn if `stream` won't start.
    private func fallbacksFor(_ stream: StreamCandidate) -> [StreamCandidate] {
        SourceRules.fallbacks(
            (rows ?? []).map(\.stream),
            stream,
            { SourceRules.qualityRank($0.quality ?? app.playback.info($0).resolution) },
            plays,
            { SourceRules.releaseKey($0.name, $0.size) },
            skip: { failedKeys.contains(streamKey($0)) }
        )
    }

    /// Prepares `first` and hands it to the player. When it can't be prepared, the next
    /// of its fallbacks is tried; the player gets the ones still left.
    private func play(_ first: StreamCandidate) {
        playError = nil
        retryNote = nil
        let chain = fallbacksFor(first)
        job?.cancel()
        job = Task {
            var stream = first
            var left = chain
            var tried = 0
            defer { preparing = nil }
            while true {
                preparing = stream
                let resolved: Resolved
                do {
                    resolved = try await app.playback.resolve(target, stream)
                } catch {
                    if error is CancellationError || Task.isCancelled { return }
                    failedKeys.insert(streamKey(stream))
                    guard !left.isEmpty else {
                        retryNote = nil
                        playError = tried > 0 ? "None of these sources could be prepared. Pick another." : error.localizedDescription
                        return
                    }
                    stream = left.removeFirst()
                    tried += 1
                    retryNote = "That source couldn't be prepared. Trying another  ·  \(tried) of \(chain.count)"
                    continue
                }
                if Task.isCancelled { return }
                app.library.rememberRelease(target.title.id, SavedRelease(name: stream.name, fileName: stream.filename ?? resolved.fileName, size: Int(clamping: resolved.file.size)))
                app.library.touch(target.title)
                guard let url = URL(string: resolved.url) else {
                    playError = "The service sent a link that can't be played."
                    return
                }
                if app.settings.state.externalPlayer {
                    // The viewer chose an external player: it receives the debrid link.
                    external = ExternalLink(url: url)
                } else {
                    handedOff = true
                    app.play(PlayRequest(target: target, url: url, stream: stream, fileName: resolved.fileName,
                                         fromStart: fromStart, fallbacks: left, triedBefore: tried, failed: failedKeys))
                }
                return
            }
        }
    }

    private func cancelPreparing() {
        job?.cancel()
        preparing = nil
        autoPick = nil
    }

    private func openExternal(_ app_: ExternalApp) {
        guard let link = external, let url = app_.url(for: link.url) else { return }
        external = nil
        UIApplication.shared.open(url) { ok in
            if !ok { playError = "\(app_.name) isn't installed. Install it, or turn off External player in Settings." }
        }
    }

    // MARK: Starting by itself

    private var decideKey: String { "\(rows?.count ?? -1)#\(ready?.count ?? -1)" }

    /// From the next-episode countdown: start the release like the last one played. With Play set
    /// to Best 4K or Best 1080p, start the best within that quality; set to your account, the best
    /// one already in the debrid account. Otherwise, or with no pick, the list stays up.
    private func autoStart() {
        guard let all = rows?.map(\.stream), !autoStarted, !accountMiss else { return }
        let prefs = app.settings.state
        let cap = prefs.playMode.maxResolution
        func fits(_ s: StreamCandidate) -> Bool { SourceRules.withinQuality(s.quality ?? app.playback.info(s).resolution, cap) }
        func best() -> StreamCandidate? {
            if let liked, fits(liked) { return liked }
            return SourceRules.shortList(
                all.filter { plays($0) && fits($0) && !failedKeys.contains(streamKey($0)) },
                { filterOf(qualityLabel($0, app.playback.info($0))) },
                { $0.seeders }
            ).first
        }
        var pick: StreamCandidate?
        if autoPlay {
            pick = cap != nil ? best() : liked
        } else if listOnly {
            pick = nil
        } else if cap != nil {
            pick = best()
        } else if prefs.playMode == .account {
            guard let inAccount = ready else { return }
            pick = (liked.flatMap { inAccount.contains($0.infoHash) ? $0 : nil }) ?? all.first { inAccount.contains($0.infoHash) && plays($0) }
            if pick == nil { accountMiss = true }
        }
        if let pick {
            autoStarted = true
            autoPick = pick
            play(pick)
        }
        decided = true
    }
}

private struct ExternalLink { let url: URL }

/// Video players that take a link from another app.
private enum ExternalApp {
    case vlc, infuse
    var name: String { self == .vlc ? "VLC" : "Infuse" }
    func url(for link: URL) -> URL? {
        var c = URLComponents()
        switch self {
        case .vlc:
            c.scheme = "vlc-x-callback"; c.host = "x-callback-url"; c.path = "/stream"
        case .infuse:
            c.scheme = "infuse"; c.host = "x-callback-url"; c.path = "/play"
        }
        c.queryItems = [URLQueryItem(name: "url", value: link.absoluteString)]
        // `+` and `&` inside the link must not split the query.
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return c.url
    }
}

/// A position as 23:41, or 1:02:11 past an hour.
private func clock(_ ms: Int) -> String {
    let t = ms / 1000
    let h = t / 3600, m = t % 3600 / 60, s = t % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
}

// MARK: Rows

private let QUALITY_W: CGFloat = 64
private let SIZE_W: CGFloat = 78
private let SEEDERS_W: CGFloat = 72

private struct ColumnHeader: View {
    var body: some View {
        WithPerceptionTracking {
            HStack(spacing: 16) {
                Text("QUALITY").frame(width: QUALITY_W, alignment: .leading)
                Text("RELEASE").frame(maxWidth: .infinity, alignment: .leading)
                Text("SIZE").frame(width: SIZE_W, alignment: .trailing)
                Text("SEEDERS").frame(width: SEEDERS_W, alignment: .trailing)
            }
            .font(.system(size: 11, weight: .semibold))
            .compatTracking(1)
            .foregroundStyle(Palette.muted)
            .padding(.horizontal, 16)
        }
    }
}

/// A small label. HDR formats are filled with the accent so they stand out.
private struct Badge: View {
    let text: String
    let background: Color
    let color: Color
    var body: some View {
        WithPerceptionTracking {
            Text(text)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(color)
                .lineLimit(1)
                .padding(.horizontal, 7)
                .frame(height: 20)
                .background(background, in: RoundedRectangle(cornerRadius: 5))
        }
    }
}

private struct SourceRow: View {
    let row: Row
    let inAccount: Bool
    let like: String?
    let failed: Bool
    let enabled: Bool
    let compact: Bool
    let preparing: Bool
    let action: () -> Void

    var body: some View {
        WithPerceptionTracking {
            let s = row.stream
            let info = row.info
            let title = s.name.split(whereSeparator: \.isNewline).first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.map(String.init) ?? ""
            let langs = info.languages.prefix(3).joined(separator: " ")
            let tags = [info.audio, info.codec, info.source, langs.isEmpty ? nil : langs, info.tracker].compactMap { $0 }
            Button(action: action) {
                HStack(alignment: .center, spacing: compact ? 10 : 16) {
                    Badge(text: row.quality, background: Palette.surfaceHigh, color: Palette.accent)
                        .frame(width: compact ? 52 : QUALITY_W, alignment: .leading)
                    VStack(alignment: .leading, spacing: 5) {
                        if let like {
                            Text(like).font(.system(size: 11, weight: .semibold)).tracking(1)
                                .foregroundStyle(failed || like.hasPrefix("COULDN'T") ? Palette.error : Palette.accent)
                        }
                        Text(title).font(.system(size: 15, weight: .medium)).foregroundStyle(Palette.text).lineLimit(compact ? 2 : 1)
                        if inAccount || !info.hdr.isEmpty || !tags.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 5) {
                                    // Already in the debrid account: it starts at once.
                                    if inAccount { Badge(text: "In your account", background: Palette.ok, color: Color(hex: 0x0B2A14)) }
                                    ForEach(info.hdr, id: \.self) { item in WithPerceptionTracking { Badge(text: item, background: Palette.accent, color: Palette.onAccent) } }
                                    ForEach(tags, id: \.self) { item in WithPerceptionTracking { Badge(text: item, background: Palette.surfaceHigh, color: Color(hex: 0xC9CCD4)) } }
                                }
                            }
                            .allowsHitTesting(false)
                        }
                        if compact {
                            Text([formatSize(s.size), s.seeders.map { "\($0) seeders" }].compactMap { $0 }.joined(separator: " · "))
                                .font(.footnote).foregroundStyle(Palette.muted)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if preparing {
                        ProgressView().tint(Palette.accent)
                    }
                    if !compact {
                        Text(formatSize(s.size) ?? "–").font(.system(size: 15, weight: .medium)).foregroundStyle(Palette.text)
                            .frame(width: SIZE_W, alignment: .trailing)
                        Text(s.seeders.map(String.init) ?? "–").font(.system(size: 14)).foregroundStyle(Palette.muted)
                            .frame(width: SEEDERS_W, alignment: .trailing)
                    }
                }
                .padding(.horizontal, compact ? 10 : 16).padding(.vertical, 10)
                .background(preparing ? Palette.surfaceHigh : Palette.surface.opacity(0.0001), in: RoundedRectangle(cornerRadius: 12))
                .contentShape(RoundedRectangle(cornerRadius: 12))
                .opacity(enabled || preparing ? 1 : 0.5)
            }
            .buttonStyle(SourcePressStyle())
            .disabled(!enabled)
        }
    }
}

/// Lights the row while pressed, as a list row does.
private struct SourcePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Palette.surfaceHigh : .clear, in: RoundedRectangle(cornerRadius: 12))
    }
}

/// The screen between tapping a source and the picture: the title over its dimmed backdrop,
/// the episode, a thin moving bar and what is happening. It can take up to a minute when the
/// debrid service has to fetch the release first.
private struct PreparingScreen: View {
    @Environment(AppModel.self) private var app
    let target: PlayTarget
    let status: String
    let note: String?
    let action: String?
    let onAction: () -> Void
    @State private var detail: TitleDetail?

    var body: some View {
        WithPerceptionTracking {
            ZStack {
                Palette.background
                if let bg = detail?.background, let url = URL(string: bg) {
                    RemoteImage(url: url, points: 1400).opacity(0.3)
                    LinearGradient(colors: [Palette.background.opacity(0.4), Palette.background], startPoint: .top, endPoint: .bottom)
                }
                VStack(spacing: 10) {
                    Text(target.title.name)
                        .font(.largeTitle.weight(.semibold))
                        .foregroundStyle(Palette.text)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                    if let season = target.season {
                        let name = detail?.episodes.first { $0.season == season && $0.episode == target.episode }?.title
                        let line = [episodeLabel(season, target.episode), name].compactMap { $0 }.joined(separator: "  ·  ")
                        if !line.isEmpty { Text(line).font(.title3).foregroundStyle(Palette.muted).lineLimit(1) }
                    }
                    LoadingBar().padding(.top, 18)
                    Text(status).foregroundStyle(Palette.muted).padding(.top, 6)
                    if let note { Text(note).font(.footnote).foregroundStyle(Palette.accent).multilineTextAlignment(.center) }
                    if let action {
                        Button(action, action: onAction).buttonStyle(.bordered).tint(Palette.text).padding(.top, 20)
                    }
                }
                .frame(maxWidth: 640)
                .padding(.horizontal, 32)
            }
            .ignoresSafeArea(edges: .bottom)
            .task(id: target.title.id) {
                detail = try? await app.catalog.around(target.title, season: target.season, episode: target.episode)
            }
        }
    }
}

/// A thin track with an accent segment sliding across it, for waits of unknown length.
private struct LoadingBar: View {
    private let width: CGFloat = 220, segment: CGFloat = 0.32
    @State private var slide: CGFloat = -0.32

    var body: some View {
        WithPerceptionTracking {
            Capsule().fill(Palette.surfaceHigh)
                .frame(width: width, height: 3)
                .overlay(alignment: .leading) {
                    Capsule().fill(Palette.accent)
                        .frame(width: width * segment, height: 3)
                        .offset(x: slide * width)
                }
                .clipShape(Capsule())
                .onAppear {
                    withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: false)) { slide = 1 }
                }
                .accessibilityHidden(true)
        }
    }
}
