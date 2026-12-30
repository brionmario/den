// The player for iPadOS 15 and 16, where AetherEngine (iOS 17.4 and later) can't run: Apple's
// AVPlayer, which plays MP4 and MOV (H.264, HEVC on devices that decode it, AAC). It keeps what
// matters most from the main player: resume, the position saved as it plays, watched at the end,
// the next episode, speed, the audio track, skipping intros, and subtitle files beside the video in the folder.
import AVFoundation
import DenCore
import DenServices
import MediaPlayer
import Perception
import SwiftUI
import UIKit

enum ClassicTiming {
    static let seekStep: Double = 10
    static let controlsTimeout: UInt64 = 4_000_000_000
    static let saveEvery: UInt64 = 10_000_000_000
    /// The next episode is offered this many seconds before the end.
    static let upNextBeforeEnd: Double = 30
    static let upNextSeconds = 10
    /// How long the "Intro skipped" note stays.
    static let skippedNote: UInt64 = 6_000_000_000
    static let speeds: [Float] = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]
}

/// "1:02:03" or "2:03".
func classicTime(_ seconds: Double) -> String {
    let total = max(0, Int(seconds.isFinite ? seconds : 0))
    let h = total / 3600, m = (total % 3600) / 60, s = total % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
}

/// "Normal", "1.5×" or "0.75×".
func classicSpeed(_ speed: Float) -> String { speed == 1 ? "Normal" : String(format: "%g×", speed) }

/// One playback session.
@MainActor
@Perceptible
final class ClassicPlayerModel {
    let app: AppModel
    let target: PlayTarget
    @PerceptionIgnored let player = AVPlayer()
    @PerceptionIgnored private let url: URL
    @PerceptionIgnored private let headers: [String: String]
    let folderFile: FolderFile?

    private(set) var playing = false
    private(set) var position: Double = 0
    private(set) var duration: Double = 0
    private(set) var ready = false
    private(set) var error: String?
    private(set) var ended = false
    var controls = true
    var fill = false
    /// Bumped on every touch, so the controls stay up while they are used.
    private(set) var interaction = 0

    private(set) var detail: TitleDetail?
    private(set) var next: PlayTarget?
    private(set) var upNext = false
    /// The countdown on the card. It waits while the video is paused.
    private(set) var upNextLeft = ClassicTiming.upNextSeconds
    private var creditsDismissed = false

    /// Subtitle files beside the video, and the one shown (nil: off).
    private(set) var subtitleChoices: [FolderSubtitle] = []
    private(set) var subtitle: FolderSubtitle?
    private(set) var cues: [ClassicCue] = []
    private(set) var cueText: String?
    /// How far the subtitles are moved, in milliseconds: for this video and these subtitles only.
    private(set) var timing = 0
    var showTiming = false

    private(set) var speed: Float = 1
    /// The audio tracks in the file, and the one playing.
    private(set) var audioChoices: [AVMediaSelectionOption] = []
    private(set) var audio: AVMediaSelectionOption?
    @PerceptionIgnored private var audioGroup: AVMediaSelectionGroup?

    /// Skip times from IntroDB: the part playing now, and the one the note is about after it was skipped by itself.
    private(set) var active: Segment?
    private(set) var skipped: Segment?
    @PerceptionIgnored private var segments: [Segment] = []
    private var autoSkipped: Set<Segment> = []

    @PerceptionIgnored private var startAt: Double = 0
    @PerceptionIgnored private var timeObserver: Any?
    @PerceptionIgnored private var observers: [NSKeyValueObservation] = []
    @PerceptionIgnored private var endObserver: NSObjectProtocol?
    @PerceptionIgnored private var tasks: [Task<Void, Never>] = []
    @PerceptionIgnored private var closed = false
    @PerceptionIgnored private var leaving = false
    @PerceptionIgnored var onClose: (() -> Void)?

    init(app: AppModel, request: PlayRequest) {
        self.app = app
        target = request.target
        url = request.url
        headers = request.headers
        folderFile = request.folder
        let saved = app.library.progress(target.title.id, season: target.season, episode: target.episode)
        if !request.fromStart, let saved, !saved.watched, saved.positionMs > 5_000 { startAt = Double(saved.positionMs) / 1000 }
        if let carried = app.carriedSpeed, carried.titleId == request.target.title.id { speed = carried.speed }
        app.carriedSpeed = nil
        subtitleChoices = (request.folder?.subtitles ?? []).filter { ["srt", "vtt"].contains($0.ext) }
    }

    var prefs: Prefs { app.settings.state }

    var title: String { target.title.name }

    var episodeLine: String? {
        guard let s = target.season, let e = target.episode else { return nil }
        let name = detail?.episodes.first { $0.season == s && $0.episode == e }?.title
        return ["S\(s) E\(e)", name].compactMap { $0 }.joined(separator: "  ·  ")
    }

    // MARK: Session

    func start() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        // The folder server wants the device's pass on every request, the video's included.
        let asset = AVURLAsset(url: url, options: headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey": headers])
        let item = AVPlayerItem(asset: asset)
        // At another speed the voices keep their pitch.
        item.audioTimePitchAlgorithm = .timeDomain
        player.replaceCurrentItem(with: item)
        player.allowsExternalPlayback = true

        observers.append(item.observe(\.status, options: [.new]) { [weak self] item, _ in
            Task { @MainActor in self?.statusChanged(item) }
        })
        observers.append(player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            Task { @MainActor in self?.rateChanged(player) }
        })
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time.seconds) }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.finished() }
        }
        tasks.append(Task { [weak self] in await self?.loadDetail() })
        tasks.append(Task { [weak self] in await self?.loadAudio(asset, item) })
        tasks.append(Task { [weak self] in await self?.loadSegments() })
        tasks.append(Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: ClassicTiming.saveEvery)
                guard let self, !Task.isCancelled else { return }
                if self.playing { self.save() }
            }
        })
        if prefs.autoSubtitles {
            let wanted = prefs.subtitleLanguages
            let pick = wanted.lazy.compactMap { lang in self.subtitleChoices.first { $0.language == lang && !$0.forced } }.first
                ?? subtitleChoices.first { $0.forced }
            if let pick { chooseSubtitle(pick) }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: [title, target.season.flatMap { s in target.episode.map { "S\(s) E\($0)" } }].compactMap { $0 }.joined(separator: " · "),
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
        ]
    }

    func close() {
        guard !closed else { return }
        closed = true
        save()
        player.pause()
        for task in tasks { task.cancel() }
        tasks.removeAll()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        observers.removeAll()
        player.replaceCurrentItem(with: nil)
        UIApplication.shared.isIdleTimerDisabled = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func statusChanged(_ item: AVPlayerItem) {
        switch item.status {
        case .readyToPlay:
            guard !ready else { return }
            let d = item.duration.seconds
            duration = d.isFinite ? d : 0
            ready = true
            if startAt > 0 {
                player.seek(to: CMTime(seconds: startAt, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                    Task { @MainActor in self?.play() }
                }
            } else {
                play()
            }
            touch()
        case .failed:
            save()
            error = describe(item.error)
        default:
            break
        }
    }

    private func describe(_ error: Error?) -> String {
        let ns = error as NSError?
        if folderFile != nil, ns?.domain == NSURLErrorDomain {
            return "\(app.folder.state.address?.name ?? "Your computer") isn't answering. Check that the folder server is running and both are on the same network."
        }
        if ns?.domain == AVFoundationErrorDomain || ns?.code == -11828 || ns?.code == -11829 {
            return "This iPad can't play this file. On iPadOS 15 Den plays MP4 and MOV files (H.264 video); MKV files need a newer iPad."
        }
        return "Playback failed." + (ns.map { " \($0.localizedDescription)" } ?? "")
    }

    private func rateChanged(_ player: AVPlayer) {
        let now = player.timeControlStatus != .paused
        guard now != playing else { return }
        playing = now
        UIApplication.shared.isIdleTimerDisabled = now
        if !now { save() }
    }

    private func tick(_ time: Double) {
        guard time.isFinite else { return }
        position = time
        if duration <= 0, let d = player.currentItem?.duration.seconds, d.isFinite { duration = d }
        updateActive()
        showCue()
        if next != nil, prefs.autoplayNext, !upNext, duration > ClassicTiming.upNextBeforeEnd * 4,
           duration - time <= ClassicTiming.upNextBeforeEnd || active?.kind == .credits {
            offerNext()
        }
    }

    private func offerNext() {
        upNext = true
        upNextLeft = ClassicTiming.upNextSeconds
        tasks.append(Task { [weak self] in
            while let self, self.upNext, !self.ended, self.upNextLeft > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { return }
                if self.playing { self.upNextLeft -= 1 }
            }
            guard let self, self.upNext, !self.ended, let next = self.next else { return }
            self.goNext(next)
        })
    }

    private func finished() {
        guard !ended else { return }
        save()
        app.library.record(target.title, season: target.season, episode: target.episode,
                           positionMs: Int(duration * 1000), durationMs: duration > 0 ? Int(duration * 1000) : nil, watched: true)
        ended = true
        if let next, prefs.autoplayNext { goNext(next) }
    }

    func save() {
        let p = player.currentTime().seconds
        let d = duration > 0 ? duration : nil
        guard p.isFinite, p > 0 || d != nil, !ended else { return }
        let positionMs = Int(p * 1000), durationMs = d.map { Int($0 * 1000) }
        app.library.record(target.title, season: target.season, episode: target.episode,
                           positionMs: positionMs, durationMs: durationMs, watched: qualifiesWatched(positionMs, durationMs))
    }

    // MARK: Transport

    func touch() { interaction += 1 }

    /// AVPlayer's own play() goes back to normal speed.
    private func play() { player.rate = speed }

    func setSpeed(_ s: Float) {
        speed = s
        if playing { player.rate = s }
        touch()
    }

    func togglePause() {
        if ended { return }
        if playing { player.pause() } else { play() }
        touch()
    }

    func seek(to seconds: Double) {
        let end = duration > 0 ? duration : .greatestFiniteMagnitude
        let to = min(max(seconds, 0), end)
        position = to
        player.seek(to: CMTime(seconds: to, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        touch()
    }

    func seekBy(_ seconds: Double) { seek(to: player.currentTime().seconds + seconds) }

    func watchAgain() {
        ended = false
        upNext = false
        creditsDismissed = false
        seek(to: 0)
        play()
    }

    func dismissUpNext() {
        upNext = false
        creditsDismissed = true
        next = nil
    }

    /// Leaving the app pauses, so the film doesn't play on unseen and the position is saved.
    func backgrounded() {
        player.pause()
        save()
    }

    func scheduleHide() async {
        guard controls, playing else { return }
        try? await Task.sleep(nanoseconds: ClassicTiming.controlsTimeout)
        guard !Task.isCancelled, controls, playing else { return }
        withAnimation(.easeOut(duration: 0.2)) { controls = false }
    }

    // MARK: Audio

    /// The audio tracks, starting on the one in the viewer's language when the file has it.
    private func loadAudio(_ asset: AVAsset, _ item: AVPlayerItem) async {
        guard let group = try? await asset.loadMediaSelectionGroup(for: .audible) else { return }
        audioGroup = group
        audioChoices = group.options
        if let language = prefs.audioLanguage,
           let match = group.options.first(where: { $0.extendedLanguageTag?.hasPrefix(language) == true || $0.locale?.languageCode == language }) {
            item.select(match, in: group)
        }
        audio = item.currentMediaSelection.selectedMediaOption(in: group)
    }

    func chooseAudio(_ option: AVMediaSelectionOption) {
        guard let audioGroup else { return }
        player.currentItem?.select(option, in: audioGroup)
        audio = option
        touch()
    }

    // MARK: Skip times

    /// They arrive in the background while it plays; without them nothing changes.
    private func loadSegments() async {
        guard prefs.skipMode != .off else { return }
        segments = (try? await app.introDb.segments(target.title, season: target.season, episode: target.episode)) ?? []
    }

    private func updateActive() {
        guard duration > 0, !segments.isEmpty else { return }
        let now = SkipRule.activeAt(SkipRule.usable(segments, Int(duration * 1000)), Int(position * 1000))
        guard now != active else { return }
        active = now
        // In Skip automatically, an intro or recap is skipped the first time it plays, with a note.
        guard let now, now.kind != .credits, prefs.skipMode == .auto, !autoSkipped.contains(now) else { return }
        autoSkipped.insert(now)
        seek(to: Double(now.endMs) / 1000)
        skipped = now
        tasks.append(Task { [weak self] in
            try? await Task.sleep(nanoseconds: ClassicTiming.skippedNote)
            guard let self, self.skipped == now else { return }
            self.skipped = nil
        })
    }

    /// The part a skip button is for. Credits before another episode have the *Up next* card instead.
    var skippable: Segment? {
        guard let active, skipped == nil else { return nil }
        if active.kind == .credits { return !creditsDismissed && (next == nil || !prefs.autoplayNext) ? active : nil }
        return active
    }

    func skip(_ s: Segment) {
        // Credits: to the end, as if they had played.
        seek(to: s.kind == .credits && duration > 0 ? duration : Double(s.endMs) / 1000)
        play()
    }

    /// After an automatic skip: back to the start of the part, which now gets a button.
    func watchSkipped() {
        guard let s = skipped else { return }
        skipped = nil
        seek(to: Double(s.startMs) / 1000)
        play()
    }

    // MARK: Subtitles

    /// The line for now, or for a little before or after it when the subtitles are moved.
    private func showCue() {
        cueText = cues.isEmpty ? nil : ClassicCue.text(cues, at: position - Double(timing) / 1000)
    }

    func setTiming(_ ms: Int) {
        timing = ms
        showCue()
    }

    /// Over the playing video, without the controls, to see the subtitles move.
    func openTiming() {
        controls = false
        showTiming = true
    }

    func chooseSubtitle(_ s: FolderSubtitle?) {
        // Other subtitles have a timing of their own.
        if let s, s != subtitle { timing = 0 }
        subtitle = s
        cues = []
        cueText = nil
        touch()
        guard let s, let link = app.folder.link(s.id, ext: s.ext) else { return }
        tasks.append(Task { [weak self] in
            var request = URLRequest(url: link.url)
            for (k, v) in link.headers { request.setValue(v, forHTTPHeaderField: k) }
            guard let (data, _) = try? await URLSession.shared.data(for: request) else { return }
            let text = String(decoding: data, as: UTF8.self)
            let parsed = ClassicCue.parse(text)
            guard let self, self.subtitle == s else { return }
            self.cues = parsed
        })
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

    var nextLabel: String? {
        guard let next, let s = next.season, let e = next.episode else { return nil }
        let name = detail?.episodes.first { $0.season == s && $0.episode == e }?.title
        return ["S\(s) E\(e)", name].compactMap { $0 }.joined(separator: "  ·  ")
    }

    func goNext(_ n: PlayTarget) {
        guard !leaving else { return }
        player.pause()
        save()
        app.carriedSpeed = (target.title.id, speed)
        if let request = app.folderRequest(n) {
            leave { path in Self.dropPlayPages(&path) }
            app.play(request)
            return
        }
        leave { path in
            Self.dropPlayPages(&path)
            path.append(.sources(n, autoPlay: true))
        }
    }

    func exit() {
        leave { path in Self.dropPlayPages(&path) }
    }

    /// The show's page, with its episodes.
    func toTitle() {
        let ref = target.title
        save()
        leave { path in
            Self.dropPlayPages(&path)
            if case .title(let shown) = path.last, shown.id == ref.id { return }
            path.append(.title(ref))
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
        var path = app.paths[app.tab] ?? []
        change(&path)
        var quiet = Transaction()
        quiet.disablesAnimations = true
        withTransaction(quiet) { app.paths[app.tab] = path }
        let dismiss = onClose
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 60_000_000)
            dismiss?()
        }
    }
}

// MARK: Subtitle files

/// One line of an SRT or WebVTT file.
struct ClassicCue: Equatable, Sendable {
    let start: Double
    let end: Double
    let text: String

    static func text(_ cues: [ClassicCue], at time: Double) -> String? {
        // Cues are sorted by start; a binary search finds the last one that has started.
        var low = 0, high = cues.count
        while low < high {
            let mid = (low + high) / 2
            if cues[mid].start <= time { low = mid + 1 } else { high = mid }
        }
        var lines: [String] = []
        var i = low - 1
        // Overlapping cues: look back a few.
        while i >= 0 && low - i <= 4 {
            if cues[i].end > time { lines.insert(cues[i].text, at: 0) }
            i -= 1
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    static func parse(_ text: String) -> [ClassicCue] {
        let normal = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var cues: [ClassicCue] = []
        for block in normal.components(separatedBy: "\n\n") {
            let lines = block.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
            guard let timing = lines.firstIndex(where: { $0.contains("-->") }) else { continue }
            let parts = lines[timing].components(separatedBy: "-->")
            guard parts.count == 2, let start = seconds(parts[0]), let end = seconds(parts[1].trimmingCharacters(in: .whitespaces).components(separatedBy: " ").first ?? "") else { continue }
            let body = lines[(timing + 1)...].joined(separator: "\n")
            let clean = body.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                .replacingOccurrences(of: "\\{[^}]*\\}", with: "", options: .regularExpression)
            if !clean.isEmpty { cues.append(ClassicCue(start: start, end: end, text: clean)) }
        }
        return cues.sorted { $0.start < $1.start }
    }

    /// "00:01:02,500", "01:02.500" or "1:02:03.5".
    static func seconds(_ raw: String) -> Double? {
        let parts = raw.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".").split(separator: ":")
        guard (2...3).contains(parts.count) else { return nil }
        var total = 0.0
        for part in parts {
            guard let v = Double(part) else { return nil }
            total = total * 60 + v
        }
        return total
    }
}
