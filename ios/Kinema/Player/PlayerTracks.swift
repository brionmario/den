// Ported in part from android/.../data/Tracks.kt at 5570daf.
import AetherEngine
import Foundation
import KinemaCore

/// Where Kinema keeps subtitle files it downloads; cleared when the player closes.
enum SubtitleFiles {
    static var directory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("subtitles", isDirectory: true)
    }

    static func clear() {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Writes a downloaded file and returns where it is.
    static func save(_ data: Data, fileId: UInt64, ext: String) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("\(fileId).\(ext)")
        try data.write(to: url, options: .atomic)
        return url
    }
}

/// The subtitle file formats the engine can show from a file Kinema adds.
func playerSubtitleExtensionOK(_ ext: String?) -> Bool {
    switch ext?.lowercased() {
    case "srt", "ass", "ssa", "vtt": true
    default: false
    }
}

/// The audio and subtitle tracks the engine reports, as kinema-core sees them.
/// A track's ID is the engine's own (the stream index, or the synthetic ID of an added file),
/// so a plan from `carryTracks` can be handed straight back to the engine.
@MainActor
func playerTracks(_ engine: AetherEngine, added: [Int: String], elsewhere: String) -> [Track] {
    let audio = engine.audioTracks.map { info in
        Track(
            id: info.id,
            role: .audio,
            title: nonEmpty(info.name),
            lang: nonEmpty(info.language),
            codec: nonEmpty(info.codec),
            channels: info.channels > 0 ? info.channels : nil,
            selected: info.id == engine.activeAudioTrackIndex,
            external: false,
            forced: info.isForced,
            hearingImpaired: info.isHearingImpaired,
            source: nil
        )
    }
    let subtitles = engine.subtitleTracks.map { info in
        Track(
            id: info.id,
            role: .subtitle,
            title: nonEmpty(info.name),
            lang: nonEmpty(info.language),
            codec: nonEmpty(info.codec),
            channels: nil,
            selected: engine.isSubtitleActive && info.id == engine.activeSubtitleTrackIndex,
            external: info.isExternal,
            forced: info.isForced,
            hearingImpaired: info.isHearingImpaired,
            source: info.isExternal ? (added[info.id] ?? elsewhere) : nil
        )
    }
    return audio + subtitles
}

private func nonEmpty(_ s: String?) -> String? {
    guard let s, !s.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
    return s
}

/**
 * The OpenSubtitles hash of the playing file, from its first and last 64 KiB
 * (two range requests to the same link the player uses). Nil when the host
 * doesn't serve ranges or anything fails: the search works without it.
 */
func playerStreamHash(_ url: URL, headers: [String: String] = [:]) async -> UInt64? {
    let chunk = movieHashChunk()
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 5
    config.timeoutIntervalForResource = 10
    let session = URLSession(configuration: config)
    defer { session.finishTasksAndInvalidate() }

    func range(_ from: Int) async -> (Data, Int?)? {
        var request = URLRequest(url: url)
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
        request.setValue("bytes=\(from)-\(from + chunk - 1)", forHTTPHeaderField: "Range")
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 206 else { return nil }
        let total = (http.value(forHTTPHeaderField: "Content-Range")?.split(separator: "/").last).flatMap { Int($0) }
        return (data.prefix(chunk), total)
    }

    guard let (head, total) = await range(0), let total, total >= chunk, head.count == chunk,
          let (tail, _) = await range(total - chunk), tail.count == chunk else { return nil }
    return movieHash(UInt64(total), Data(head), Data(tail))
}

/// "S2 E3", or nil for a film.
func playerEpisodeLabel(_ season: Int?, _ episode: Int?) -> String? {
    guard let season, let episode else { return nil }
    return "S\(season) E\(episode)"
}

/// "S2 E3  ·  Episode title" for an episode, nil for a film.
func playerEpisodeLine(_ target: PlayTarget, _ detail: TitleDetail?) -> String? {
    guard let s = target.season, let e = target.episode else { return nil }
    let name = detail?.episodes.first { $0.season == s && $0.episode == e }?.title
    return [playerEpisodeLabel(s, e), name].compactMap { $0 }.joined(separator: "  ·  ")
}

/// "1:02:03" or "2:03".
func playerTime(_ seconds: Double) -> String {
    let total = max(0, Int(seconds.isFinite ? seconds : 0))
    let h = total / 3600, m = (total % 3600) / 60, s = total % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
}
