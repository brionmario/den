import Perception
// Ported from android/.../ui/PlayerScreen.kt at 5570daf: the player's state and rules, apart from drawing.
import AetherEngine
import AVFoundation
import Combine
import DenCore
import DenServices
import MediaPlayer
import SwiftUI
import UIKit

/// What is drawn over the video. Skip: a skip button. Skipped: the note after a part was skipped automatically.
enum PlayerOverlay: Equatable { case none, controls, info, upNext, skip, skipped }

/// The OpenSubtitles search from the track panel.
enum SubtitleSearchState: Equatable {
    case idle
    case searching
    case failed(String, settings: Bool = false)
    case found([Subtitle], downloading: UInt64? = nil, error: String? = nil)
}

enum PlayerTiming {
    static let seekStep: Double = 10
    static let controlsTimeout: Duration = .seconds(4)
    /// Without known credit times, the next-episode card shows this long before the end.
    static let upNextBeforeEnd: Double = 30
    static let upNextSeconds = 10
    /// How long the "Intro skipped" note stays.
    static let skippedNote: Duration = .seconds(6)
    /// How long "Playing another source" stays after a source tried in place of another starts.
    static let fellBackNote: Duration = .seconds(5)
    static let saveEvery: Duration = .seconds(10)
    /// Speed runs from 0.25× to 2× in steps of 0.05, as on YouTube; the engine plays video at up to 2×.
    static let speedRange: ClosedRange<Float> = 0.25...2
    /// The quick choices, each under its mark on the speed slider.
    static let speedChoices: [Float] = [0.5, 1, 1.5, 2]
}

/// [speed] moved by [steps] of 0.05, kept in range and on the 0.05 grid.
func speedStep(_ speed: Float, _ steps: Int) -> Float {
    let at = Int((speed * 20).rounded()) + steps
    let low = Int((PlayerTiming.speedRange.lowerBound * 20).rounded()), high = Int((PlayerTiming.speedRange.upperBound * 20).rounded())
    return Float(min(max(at, low), high)) / 20
}

/// "Normal" at 1×, otherwise "1.05×", with no trailing zeros.
func speedLabel(_ speed: Float) -> String {
    let hundredths = Int((speed * 100).rounded())
    if hundredths == 100 { return "Normal" }
    var text = String(format: "%d.%02d", hundredths / 100, hundredths % 100)
    while text.hasSuffix("0") { text.removeLast() }
    if text.hasSuffix(".") { text.removeLast() }
    return text + "×"
}

/**
 * One playback session on the app's engine: where to start, saving the
 * position, tracks and their carry-over, subtitles, skip times, the next
 * episode, and trying other sources when one won't start.
 */
@MainActor
@Perceptible
final class PlayerModel {
    let app: AppModel
    let engine: AetherEngine
    let target: PlayTarget

    // The source playing now: the one picked, or one tried after it wouldn't start.
    private(set) var stream: StreamCandidate
    /// The debrid link: memory only.
    @PerceptionIgnored private var url: URL
    /// The file in the viewer's folder, when it plays from there.
    let folderFile: FolderFile?
    @PerceptionIgnored private let headers: [String: String]
    private(set) var fallbacks: [StreamCandidate]
    private(set) var failedKeys: Set<String>
    let fallbackTotal: Int
    private(set) var tried: Int
    /// The source being prepared after one wouldn't start.
    private(set) var trying: StreamCandidate?
    /// A source tried in place of another is playing: said in a corner for a few seconds.
    private(set) var fellBack = false

    private(set) var detail: TitleDetail?
    private(set) var next: PlayTarget?

    var overlay: PlayerOverlay = .none {
        didSet { if overlay != oldValue { overlayChanged(from: oldValue) } }
    }
    var showTracks = false
    var showSpeed = false
    var showTiming = false
    /// How far the subtitles are moved, in milliseconds: for this video and these subtitles only.
    private(set) var timing = 0
    /// How fast it plays: carried to the next episode of the same show, Normal for anything else.
    private(set) var speed: Float = 1
    var showSearch = false

    // Engine state, copied for the views.
    private(set) var playing = false
    private(set) var position: Double = 0
    private(set) var duration: Double = 0
    private(set) var sourceTime: Double = 0
    private(set) var phase: PlaybackPhase = .idle
    private(set) var firstFrame = false
    private(set) var startup: Double?
    private(set) var tracks: [Track] = []
    private(set) var cues: [SubtitleCue] = []
    private(set) var error: String?
    private(set) var ended = false
    var fill = false { didSet { engine.videoGravity = fill ? .resizeAspectFill : .resizeAspect } }

    // Skip times from IntroDB, the one playing now, and what was done with them.
    private(set) var segments: [Segment] = []
    private(set) var active: Segment?
    private(set) var skipShownFor: Segment?
    @PerceptionIgnored private var autoSkipped: Set<Segment> = []
    private var creditsDismissed = false

    // The next-episode card: seconds left, and whether it was turned away.
    private(set) var upNextLeft = PlayerTiming.upNextSeconds
    private var upNextDismissed = false

    var search: SubtitleSearchState = .idle
    @PerceptionIgnored private var hash: UInt64?
    @PerceptionIgnored private var hashTried = false
    /// Files added from OpenSubtitles: the engine's track ID and where it came from.
    @PerceptionIgnored private var added: [Int: String] = [:]

    /// Choices to restore once the tracks are known, carried from the previous episode.
    @PerceptionIgnored private var restore: [Track]?
    @PerceptionIgnored private var startAt: Double = 0
    @PerceptionIgnored private var leaving = false
    @PerceptionIgnored private var closed = false
    @PerceptionIgnored private var bag = Set<AnyCancellable>()
    @PerceptionIgnored private var tasks: [String: Task<Void, Never>] = [:]
    /// Bumped on every touch, so the controls stay up while you use them.
    private(set) var interaction = 0

    /// Called when the player should go away; the screen dismisses itself.
    @PerceptionIgnored var onClose: (() -> Void)?

    init(app: AppModel, request: PlayRequest) {
        self.app = app
        engine = app.engine
        target = request.target
        stream = request.stream
        url = request.url
        folderFile = request.folder
        headers = request.headers
        fallbacks = request.fallbacks
        failedKeys = request.failed
        fallbackTotal = request.triedBefore + request.fallbacks.count
        tried = request.triedBefore
        if let carried = app.carriedTracks, carried.titleId == request.target.title.id { restore = carried.tracks }
        app.carriedTracks = nil
        if let carried = app.carriedSpeed, carried.titleId == request.target.title.id { speed = carried.speed }
        app.carriedSpeed = nil
        let saved = app.library.progress(target.title.id, season: target.season, episode: target.episode)
        if !request.fromStart, let saved, !saved.watched, saved.positionMs > 5_000 { startAt = Double(saved.positionMs) / 1000 }
    }

    var prefs: Prefs { app.settings.state }

    // MARK: Session

    func start() {
        guard tasks["load"] == nil else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        engine.nativeAudioSessionActivationEnabled = true
        engine.ownsVideoNowPlayingSession = true
        engine.ownsVideoNowPlayingCommands = true
        engine.ownsSoftwareNowPlaying = true
        engine.videoGravity = .resizeAspect
        engine.setSoftwareSubtitleDelay(0)
        engine.setNowPlayingInfo([
            MPMediaItemPropertyTitle: [target.title.name, playerEpisodeLabel(target.season, target.episode)].compactMap { $0 }.joined(separator: " · "),
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
        ])
        observe()
        tasks["load"] = Task { await load(url, at: startAt) }
        tasks["detail"] = Task { await loadDetail() }
        tasks["segments"] = Task { await loadSegments() }
        tasks["save"] = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: PlayerTiming.saveEvery)
                guard let self, !Task.isCancelled else { return }
                if self.playing { self.save() }
            }
        }
        tasks["upNextWatch"] = Task { [weak self] in await self?.watchForUpNext() }
    }

    /// Ends the session: the position is saved and the engine stops.
    func close() {
        guard !closed else { return }
        closed = true
        save()
        for task in tasks.values { task.cancel() }
        tasks.removeAll()
        bag.removeAll()
        engine.pictureInPictureActive = false
        engine.stop()
        engine.videoGravity = .resizeAspect
        UIApplication.shared.isIdleTimerDisabled = false
        SubtitleFiles.clear()
    }

    private func load(_ link: URL, at start: Double) async {
        var options = LoadOptions()
        if let audio = prefs.audioLanguage { options.preferredAudioLanguages = [audio] }
        if prefs.autoSubtitles { options.preferredSubtitleLanguages = prefs.subtitleLanguages }
        // PiP and AirPlay can't show Den's own subtitle overlay; the engine hands them WebVTT.
        options.prepareNativeSubtitles = true
        options.nativeSubtitlePreferredLanguages = prefs.subtitleLanguages
        if let folderFile {
            options.httpHeaders = headers
            // Subtitle files beside the video; the engine sends them the same header.
            options.externalSubtitles = folderFile.subtitles.filter { playerSubtitleExtensionOK($0.ext) }.compactMap { s in
                app.folder.link(s.id, ext: s.ext).map {
                    ExternalSubtitleTrack(url: $0.url, name: s.name, language: s.language, isForced: s.forced, isHearingImpaired: s.hearingImpaired, formatHint: s.ext)
                }
            }
        }
        do {
            try await engine.load(url: link, startPosition: start > 0 ? start : nil, options: options)
            // A new source starts at 1× in the engine; the speed belongs to this session.
            if speed != 1 { engine.setRate(speed) }
        } catch is CancellationError {
            return
        } catch {
            guard !closed else { return }
            failed(error.localizedDescription)
        }
    }

    private func observe() {
        engine.$state.receive(on: RunLoop.main).sink { [weak self] state in self?.stateChanged(state) }.store(in: &bag)
        engine.$playbackPhase.receive(on: RunLoop.main).sink { [weak self] in self?.phase = $0 }.store(in: &bag)
        engine.$startupProgress.receive(on: RunLoop.main).sink { [weak self] in self?.startup = $0.map { Double($0.fraction) } }.store(in: &bag)
        engine.$duration.receive(on: RunLoop.main).sink { [weak self] in self?.duration = $0 }.store(in: &bag)
        engine.$hasFirstFrameReadyForDisplay.receive(on: RunLoop.main).sink { [weak self] ready in
            if ready { self?.firstFrameShown() }
        }.store(in: &bag)
        engine.clock.$currentTime.receive(on: RunLoop.main).sink { [weak self] time in self?.tick(time) }.store(in: &bag)
        engine.clock.$sourceTime.receive(on: RunLoop.main).sink { [weak self] in self?.sourceTime = $0 }.store(in: &bag)
        engine.$subtitleCues.receive(on: RunLoop.main).sink { [weak self] in self?.cues = $0 }.store(in: &bag)
        Publishers.MergeMany(
            engine.$audioTracks.map { _ in () }.eraseToAnyPublisher(),
            engine.$subtitleTracks.map { _ in () }.eraseToAnyPublisher(),
            engine.$activeAudioTrackIndex.map { _ in () }.eraseToAnyPublisher(),
            engine.$activeSubtitleTrackIndex.map { _ in () }.eraseToAnyPublisher(),
            engine.$isSubtitleActive.map { _ in () }.eraseToAnyPublisher()
        )
        .debounce(for: .milliseconds(50), scheduler: RunLoop.main)
        .sink { [weak self] in self?.tracksChanged() }
        .store(in: &bag)
    }

    private func stateChanged(_ state: PlaybackState) {
        let isPlaying = state == .playing
        if isPlaying != playing {
            playing = isPlaying
            UIApplication.shared.isIdleTimerDisabled = isPlaying
            if !isPlaying { save() }
        }
        switch state {
        case .ended:
            guard !ended else { return }
            save()
            app.library.record(target.title, season: target.season, episode: target.episode, positionMs: Int(duration * 1000), durationMs: duration > 0 ? Int(duration * 1000) : nil, watched: true)
            // The card is counting down: play the next episode now instead of the end screen.
            if overlay == .upNext, let next {
                goNext(next, auto: true)
                return
            }
            overlay = .none
            ended = true
        case .error(let message):
            failed(message)
        default:
            break
        }
    }

    /// Wouldn't start: the next source is tried in place, or after earlier tries, the list opens with them marked.
    private func failed(_ message: String) {
        if !firstFrame && (!fallbacks.isEmpty || tried > 0) {
            overlay = .none
            tryNext()
            return
        }
        save()
        overlay = .none
        error = describe(engine.errorInfo?.kind, message)
    }

    private func describe(_ kind: PlaybackErrorKind?, _ message: String) -> String {
        if folderFile != nil {
            switch kind {
            case .sourceOpenFailed?, .sourceRefused?, .sourceFabricatesRanges?:
                return "\(app.folder.state.address?.name ?? "Your computer") isn't answering. Check that the folder server is running and both are on the same network."
            default: break
            }
        }
        switch kind {
        case .sourceOpenFailed?, .sourceRefused?, .sourceCertificateRejected?, .sourceFabricatesRanges?:
            return "The stream stopped responding. The link may have expired: go back and choose the source again."
        case .dolbyVisionRequiresHardware?, .hlsFormatUnsupported?:
            return "This device can't play this file's video or audio." + (hasSources ? " Try a different source." : "")
        default:
            return "Playback failed." + (hasSources ? " Try a different source." : "")
        }
    }

    private func firstFrameShown() {
        guard !firstFrame else { return }
        firstFrame = true
        trying = nil
        if tried > 0 {
            fellBack = true
            tasks["fellBack"] = Task { [weak self] in
                try? await Task.sleep(for: PlayerTiming.fellBackNote)
                self?.fellBack = false
            }
        }
        if overlay == .none { showControls() }
    }

    private func tick(_ time: Double) {
        let jumped = abs(time - position) > 2
        position = time
        if !segments.isEmpty { updateActive(jumped: jumped) }
    }

    func save() {
        let p = engine.currentTime
        let d = engine.duration > 0 ? engine.duration : nil
        guard p > 0 || d != nil, !ended else { return }
        let positionMs = Int(p * 1000), durationMs = d.map { Int($0 * 1000) }
        app.library.record(target.title, season: target.season, episode: target.episode, positionMs: positionMs, durationMs: durationMs, watched: qualifiesWatched(positionMs, durationMs))
    }

    // MARK: Sources

    /**
     * The source that was playing wouldn't start: prepare the next fallback and play it
     * from the same place. When none is left, the list opens with them all marked.
     */
    private func tryNext() {
        failedKeys.insert(streamKey(stream))
        tasks["try"]?.cancel()
        tasks["try"] = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                guard let candidate = fallbacks.first else {
                    trying = nil
                    toSources()
                    return
                }
                fallbacks.removeFirst()
                tried += 1
                trying = candidate
                do {
                    let resolved = try await app.playback.resolve(target, candidate)
                    guard let link = URL(string: resolved.url) else { throw PlaybackException("Not a link.") }
                    app.library.rememberRelease(target.title.id, SavedRelease(name: candidate.name, fileName: candidate.filename ?? resolved.fileName, size: Int(clamping: resolved.file.size)))
                    stream = candidate
                    url = link
                    hash = nil
                    hashTried = false
                    added = [:]
                    await load(link, at: startAt)
                    return
                } catch is CancellationError {
                    return
                } catch {
                    failedKeys.insert(streamKey(candidate))
                }
            }
        }
    }

    /// The playing source's quality for the Sources button: 4K, 1080p…, nil when unknown.
    var qualityNow: String? {
        (stream.quality ?? app.playback.info(stream).resolution).map { $0 == "2160p" ? "4K" : $0 }
    }

    /// Whether there is a list of other sources to go to: not for a folder file with no debrid account.
    var hasSources: Bool { folderFile == nil || (app.debridConnected && !app.folderOnly && target.title.imdbId != nil) }

    /// A source in a few words for a note: quality, where it came from, audio.
    func sourceLabel(_ s: StreamCandidate) -> String {
        let info = app.playback.info(s)
        let quality = (s.quality ?? info.resolution).map { $0 == "2160p" ? "4K" : $0 }
        let parts = [quality, info.source, info.audio].compactMap { $0 }
        return parts.isEmpty ? String(s.name.split(separator: "\n").first ?? "") : parts.joined(separator: " · ")
    }

    // MARK: Leaving

    /// Back to where the player was opened from. A Resume page under it gives way to the title page.
    /// Back to the page before Play: the Sources page is gone, as on the TV, and the Resume
    /// page gives way to the title's page.
    func exit() {
        leave { path in Self.dropPlayPages(&path) }
    }

    /// The list in place of the player; the source picked there resumes where this one was.
    func toSources(failedNow: Bool = false) {
        var failed = failedKeys
        if failedNow { failed.insert(streamKey(stream)) }
        app.switched = Switched(target: target, stream: streamKey(stream), failed: failed.contains(streamKey(stream)), failedKeys: failed)
        let target = self.target
        leave { path in
            Self.dropPlayPages(&path)
            path.append(.sources(target))
        }
    }

    /// Leaves for the title's page: the one under the player, else one opened in place of the Resume page.
    func toTitle() {
        let ref = target.title
        leave { path in
            Self.dropPlayPages(&path)
            if case .title(let shown) = path.last, shown.id == ref.id { return }
            path.append(.title(ref))
        }
    }

    /// [auto]: from the countdown card, which starts a release like this one without asking.
    func goNext(_ n: PlayTarget, auto: Bool = false) {
        guard !leaving else { return }
        engine.pause()
        save()
        app.carriedTracks = (target.title.id, tracks)
        app.carriedSpeed = (target.title.id, speed)
        if let request = app.folderRequest(n) {
            leave { path in Self.dropPlayPages(&path) }
            // Waits for this player to leave the screen.
            app.play(request)
            return
        }
        leave { path in
            Self.dropPlayPages(&path)
            path.append(.sources(n, autoPlay: auto))
        }
    }

    /// The sources and Resume pages under the player, so Back from the next page never comes round to them.
    private static func dropPlayPages(_ path: inout [Route]) {
        while let last = path.last {
            switch last {
            case .sources: path.removeLast()
            case .resume(let ref):
                path.removeLast()
                if case .title(let shown) = path.last, shown.id == ref.id { continue }
                path.append(.title(ref))
                return
            default: return
            }
        }
    }

    private func leave(_ change: @escaping (inout [Route]) -> Void) {
        guard !leaving else { return }
        leaving = true
        close()
        // The stack changes while the player still covers it, without animation, so the page
        // that was under the player (Sources, saying Starting) is never seen on the way out.
        var path = app.paths[app.tab] ?? []
        change(&path)
        var quiet = Transaction()
        quiet.disablesAnimations = true
        withTransaction(quiet) { app.paths[app.tab] = path }
        // The player goes once the new page is in place.
        let dismiss = onClose
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(60))
            dismiss?()
        }
    }

    // MARK: Transport

    func showControls() {
        overlay = .controls
        touch()
    }

    func touch() { interaction += 1 }

    func togglePause() {
        if ended { return }
        if playing { engine.pause() } else { engine.play() }
        touch()
    }

    func seek(to seconds: Double) {
        let end = duration > 0 ? duration : .greatestFiniteMagnitude
        let to = min(max(seconds, 0), end)
        position = to
        Task { await engine.seek(to: to) }
        touch()
    }

    /// Paused, the speed waits for the next play; the sound keeps its pitch.
    func setSpeed(_ s: Float) {
        speed = s
        engine.setRate(s)
        touch()
    }

    func seekBy(_ seconds: Double) { seek(to: engine.currentTime + seconds) }

    func restart() {
        overlay = .none
        seek(to: 0)
        engine.play()
    }

    func openInfo() {
        engine.pause()
        save()
        overlay = .info
    }

    func resume() {
        overlay = .none
        engine.play()
    }

    /// The minute the video would end if played on from here.
    var endsAt: String? {
        guard duration > 0 else { return nil }
        // At another speed the rest takes longer or shorter in clock time.
        let end = Date().addingTimeInterval(max(0, duration - position) / Double(speed))
        return "Ends at " + end.formatted(date: .omitted, time: .shortened)
    }

    private func overlayChanged(from old: PlayerOverlay) {
        tasks["overlay"]?.cancel()
        switch overlay {
        case .upNext:
            tasks["overlay"] = Task { [weak self] in await self?.countDown() }
        case .skipped:
            tasks["overlay"] = Task { [weak self] in
                try? await Task.sleep(for: PlayerTiming.skippedNote)
                guard !Task.isCancelled, self?.overlay == .skipped else { return }
                self?.overlay = .none
            }
        case .none:
            segmentChanged()
        default:
            break
        }
    }

    /// Controls hide themselves after a few seconds of playback with no touches.
    func scheduleHide() async {
        guard overlay == .controls, playing else { return }
        try? await Task.sleep(for: PlayerTiming.controlsTimeout)
        guard !Task.isCancelled, overlay == .controls, playing, !showTracks, !showSpeed else { return }
        withAnimation(.easeOut(duration: 0.2)) { overlay = .none }
    }

    // MARK: Title and next episode

    private func loadDetail() async {
        let known: TitleDetail? = FolderLibrary.isUnmatched(target.title)
            ? app.folder.detail(target.title)
            : try? await app.catalog.around(target.title, season: target.season, episode: target.episode)
        guard let d = known.map(app.shaped) else { return }
        detail = d
        if let s = target.season, let e = target.episode, let after = d.episodeAfter(s, e) {
            next = PlayTarget(title: target.title, season: after.season, episode: after.episode)
        }
    }

    var nextEpisode: EpisodeInfo? {
        guard let next else { return nil }
        return detail?.episodes.first { $0.season == next.season && $0.episode == next.episode }
    }

    /// Near the end of an episode, offer the next one with a countdown, unless turned off or away.
    private func watchForUpNext() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(500))
            guard next != nil, prefs.autoplayNext, !upNextDismissed, !ended, error == nil else { continue }
            let d = duration
            let nearEnd = d > PlayerTiming.upNextBeforeEnd * 4 && d - position <= PlayerTiming.upNextBeforeEnd
            let credits = active?.kind == .credits
            if (credits || nearEnd) && playing && (overlay == .none || overlay == .skip || overlay == .controls) {
                upNextLeft = PlayerTiming.upNextSeconds
                overlay = .upNext
                return
            }
        }
    }

    /// The countdown runs while the video plays (it stops if paused), then plays the next episode.
    private func countDown() async {
        // The next episode's skip times, ready before it starts.
        if let n = next, prefs.skipMode != .off {
            let introDb = app.introDb
            Task.detached { _ = try? await introDb.segments(n.title, season: n.season, episode: n.episode) }
        }
        while upNextLeft > 0 {
            try? await Task.sleep(for: .seconds(1))
            if Task.isCancelled || overlay != .upNext { return }
            if playing && upNextLeft > 0 { upNextLeft -= 1 }
        }
        if let next { goNext(next, auto: true) }
    }

    /// Watch credits: the card goes and doesn't come back for this video.
    func dismissUpNext() {
        upNextDismissed = true
        creditsDismissed = true
        overlay = .none
    }

    func watchAgain() {
        ended = false
        upNextDismissed = false
        creditsDismissed = false
        let link = url
        Task { await load(link, at: 0) }
    }

    // MARK: Skip times

    /// Skip times for this film or episode. They arrive in the background while it plays;
    /// without them (none known, no IMDb ID, IntroDB slow or down) nothing changes.
    private func loadSegments() async {
        guard prefs.skipMode != .off else { return }
        segments = (try? await app.introDb.segments(target.title, season: target.season, episode: target.episode)) ?? []
    }

    private func updateActive(jumped: Bool) {
        guard duration > 0 else { return }
        let usable = SkipRule.usable(segments, Int(duration * 1000))
        let now = SkipRule.activeAt(usable, Int(position * 1000))
        if now != active || jumped {
            active = now
            segmentChanged()
        }
    }

    /// What a segment shows: a skip button, or for credits the next-episode card (started by
    /// its own watch). In Skip automatically, an intro or recap is skipped the first time it
    /// plays, with a note offering to watch it.
    private func segmentChanged() {
        let s = active
        if overlay == .skip && skipShownFor != s {
            overlay = .none
            return
        }
        guard let s, !ended, error == nil else { return }
        if s.kind == .credits {
            if overlay != .none || creditsDismissed { return }
            if next != nil && prefs.autoplayNext && !upNextDismissed { return }
            skipShownFor = s
            overlay = .skip
            return
        }
        let auto = prefs.skipMode == .auto && !autoSkipped.contains(s)
        if auto && (overlay == .none || overlay == .controls) {
            autoSkipped.insert(s)
            skipShownFor = s
            Task { await engine.seek(to: Double(s.endMs) / 1000) }
            overlay = .skipped
        } else if overlay == .none {
            skipShownFor = s
            overlay = .skip
        }
    }

    func skip(_ s: Segment) {
        // Credits: to the end, the finished screen, as if they had played.
        let to = s.kind == .credits && duration > 0 ? duration : Double(s.endMs) / 1000
        overlay = .none
        Task {
            await engine.seek(to: to)
            engine.play()
        }
    }

    /// After an automatic skip: back to the start of the part, which now gets a button.
    func watchSkipped() {
        guard let s = skipShownFor else { return }
        overlay = .none
        Task { await engine.seek(to: Double(s.startMs) / 1000) }
    }

    // MARK: Tracks

    private func tracksChanged() {
        let list = playerTracks(engine, added: added, elsewhere: folderFile == nil ? "OpenSubtitles" : "Your folder")
        tracks = list
        guard !list.isEmpty, let previous = restore else { return }
        restore = nil
        let plan = carryTracks(previous, list)
        if let audio = plan.audio, audio != engine.activeAudioTrackIndex { engine.selectAudioTrack(index: audio) }
        if let subtitle = plan.subtitle { engine.selectSubtitleTrack(index: subtitle) }
    }

    func selectAudio(_ id: Int) {
        guard id != engine.activeAudioTrackIndex else { return }
        engine.selectAudioTrack(index: id)
    }

    func selectSubtitle(_ id: Int?) {
        guard let id else { return engine.clearSubtitle() }
        // Other subtitles have a timing of their own.
        if !tracks.contains(where: { $0.role == .subtitle && $0.id == id && $0.selected }) { setTiming(0) }
        engine.selectSubtitleTrack(index: id)
    }

    func setTiming(_ ms: Int) {
        timing = ms
        // For a video the engine draws itself in Picture in Picture; PlayerSubtitles does the rest.
        engine.setSoftwareSubtitleDelay(Double(ms) / 1000)
    }

    /// Over the playing video, without the controls, to see the subtitles move.
    func openTiming() {
        showTracks = false
        overlay = .none
        showTiming = true
    }

    /// The subtitles showing now, by name, or Off.
    var subtitleNow: String {
        labels(.subtitle).first { $0.track.selected }?.label.primary ?? "Off"
    }

    func labels(_ role: Role) -> [(track: Track, label: TrackLabel)] {
        let of = tracks.filter { $0.role == role }
        let episodeName = detail?.episodes.first { $0.season == target.season && $0.episode == target.episode }?.title
        let labels = trackLabels(role, of, target.title.name, episodeName)
        return Array(zip(of, labels)).map { (track: $0.0, label: $0.1) }
    }

    func toggleSubtitleStyle() {
        app.settings.update { p in
            var p = p
            p.subtitleStyle = p.subtitleStyle == .shadow ? .box : .shadow
            return p
        }
    }

    func setSubtitleSize(_ size: SubtitleSize) {
        app.settings.update { p in
            var p = p
            p.subtitleSize = size
            return p
        }
    }

    // MARK: Subtitle search

    func runSearch() {
        search = .searching
        tasks["search"]?.cancel()
        tasks["search"] = Task { [weak self] in
            guard let self else { return }
            let result: SubtitleSearchState
            if !app.openSubtitles.ready {
                result = .failed("Subtitle search isn't set up.", settings: true)
            } else {
                do {
                    let languages = prefs.subtitleLanguages
                    let at = target.title.imdbId.flatMap { id in try? subtitleTarget(Target(imdbId: id, season: target.season, episode: target.episode)) }
                    if !hashTried {
                        hash = await playerStreamHash(url, headers: headers)
                        hashTried = true
                    }
                    let query = SubtitleQuery(
                        imdb: at?.imdb,
                        season: at?.season,
                        episode: at?.episode,
                        text: at == nil ? target.title.name : nil,
                        languages: languages,
                        movieHash: hash
                    )
                    var seen = Set<UInt64>()
                    // One row per file.
                    let unique = try await app.openSubtitles.search(query).filter { seen.insert($0.fileId).inserted }
                    result = .found(Array(rankSubtitles(unique, languages).prefix(60)))
                } catch is CancellationError {
                    return
                } catch {
                    result = .failed(error.localizedDescription.isEmpty ? "The search failed. Try again." : error.localizedDescription)
                }
            }
            guard !Task.isCancelled else { return }
            search = result
        }
    }

    func addSubtitle(_ sub: Subtitle) {
        guard case .found(let results, _, _) = search else { return }
        search = .found(results, downloading: sub.fileId)
        tasks["download"] = Task { [weak self] in
            guard let self else { return }
            do {
                let file = try await app.openSubtitles.download(sub.fileId)
                var ext = file.fileName.flatMap { name -> String? in
                    guard let dot = name.lastIndex(of: ".") else { return nil }
                    let e = name[name.index(after: dot)...].lowercased()
                    return !e.isEmpty && e.allSatisfy({ $0.isLetter || $0.isNumber }) ? e : nil
                }
                if ext == nil { ext = sub.format?.lowercased() }
                if let reason = subtitleRejection(ext, UInt64(file.bytes.count)) { throw PlaybackException(reason) }
                guard let ext, playerSubtitleExtensionOK(ext) else {
                    throw PlaybackException("The player can't show \(ext?.uppercased() ?? "these") subtitles. Pick another.")
                }
                let saved = try SubtitleFiles.save(file.bytes, fileId: sub.fileId, ext: ext)
                let name = file.fileName ?? (sub.release.trimmingCharacters(in: .whitespaces).isEmpty ? nil : sub.release)
                let track = engine.addExternalSubtitleTrack(ExternalSubtitleTrack(url: saved, name: name, language: sub.language, isHearingImpaired: sub.hearingImpaired))
                added[track.id] = "OpenSubtitles"
                selectSubtitle(track.id)
                search = .found(results)
                showSearch = false
                showTracks = false
                engine.play()
            } catch is CancellationError {
                return
            } catch {
                search = .found(results, error: (error as? PlaybackException)?.message ?? "The download failed. Try another.")
            }
        }
    }

    // MARK: App lifecycle

    /// Leaving the app pauses, so the film doesn't play on unseen and the position is saved,
    /// unless it carries on in Picture in Picture.
    func backgrounded() {
        guard !engine.pictureInPictureActive else { return }
        engine.pause()
        save()
    }
}
