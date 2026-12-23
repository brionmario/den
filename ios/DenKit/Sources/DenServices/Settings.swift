// Ported from android/app/src/main/java/com/brionmario/den/data/Settings.kt at 5570daf.
import Foundation
import Perception

public enum MetadataProvider: String, CaseIterable, Codable, Sendable {
    case cinemeta = "Cinemeta"
    case tmdb = "Tmdb"

    public var label: String { self == .cinemeta ? "Cinemeta" : "TMDB" }
}

public enum Indexer: String, CaseIterable, Codable, Sendable {
    case torrentio = "Torrentio"
    case peerflix = "Peerflix"

    public var label: String { rawValue }
}

/** How subtitles are drawn: white text with a soft shadow, or on a black box. */
public enum SubtitleStyle: String, CaseIterable, Codable, Sendable {
    case shadow = "Shadow"
    case box = "Box"

    public var label: String { self == .shadow ? "Soft shadow" : "Black box" }
}

public enum SubtitleSize: String, CaseIterable, Codable, Sendable {
    case small = "Small"
    case medium = "Medium"
    case large = "Large"

    public var label: String { rawValue }

    public var scale: Double {
        switch self {
        case .small: return 0.85
        case .medium: return 1
        case .large: return 1.2
        }
    }
}

/** What happens when an intro or recap starts. */
public enum SkipMode: String, CaseIterable, Codable, Sendable {
    case button = "Button"
    case auto = "Auto"
    case off = "Off"

    public var label: String {
        switch self {
        case .button: return "Show a button"
        case .auto: return "Skip automatically"
        case .off: return "Off"
        }
    }

    public var help: String {
        switch self {
        case .button: return "A Skip button appears in intros and recaps."
        case .auto: return "Intros and recaps are skipped without asking."
        case .off: return "Den doesn't ask IntroDB."
        }
    }
}

/**
 * What Play on a title's page does: open the sources list, or start a source at
 * once. The best-source modes start the best one up to [maxResolution]; Best
 * keeps its stored name from when it had no limit, so it stays 4K.
 */
public enum PlayMode: String, CaseIterable, Codable, Sendable {
    case list = "List"
    case best = "Best"
    case best1080 = "Best1080"
    case account = "Account"

    public var label: String {
        switch self {
        case .list: return "Show the list"
        case .best: return "Best 4K"
        case .best1080: return "Best 1080p"
        case .account: return "From your account"
        }
    }

    public var help: String {
        switch self {
        case .list: return "You pick the source."
        case .best: return "The best source, up to 4K."
        case .best1080: return "The best source, up to 1080p. Starts sooner."
        case .account: return "Only what's in your debrid account, else the list."
        }
    }

    public var maxResolution: String? {
        switch self {
        case .best: return "2160p"
        case .best1080: return "1080p"
        default: return nil
        }
    }

    /// Play starts a source by itself, without showing the list first.
    public var startsAlone: Bool { self != .list }
}

public enum DebridService: String, CaseIterable, Codable, Sendable {
    case realDebrid = "RealDebrid"
    case allDebrid = "AllDebrid"
    case torBox = "TorBox"

    public var label: String {
        switch self {
        case .realDebrid: return "Real-Debrid"
        case .allDebrid: return "AllDebrid"
        case .torBox: return "TorBox"
        }
    }

    /** What the computer calls it. */
    public var id: String {
        switch self {
        case .realDebrid: return "real_debrid"
        case .allDebrid: return "all_debrid"
        case .torBox: return "torbox"
        }
    }
}

public struct Prefs: Sendable, Equatable {
    /** Ordered; the first active one is primary, the rest enrich. */
    public var providers: [MetadataProvider] = [.cinemeta, .tmdb]
    public var indexer: Indexer = .torrentio
    /** The account the computer holds a key for; kept from it, not chosen here. */
    public var debrid: DebridService = .realDebrid
    /** Open sources in an external player app instead of the built-in one. */
    public var externalPlayer = false
    /** What Play does; the title page keeps a Sources button for the list when it starts one at once. */
    public var playMode: PlayMode = .list
    /** Count down to the next episode when the credits start, then play it. */
    public var autoplayNext = true
    /** Skip intros and recaps, using times from IntroDB; Off also stops asking it. */
    public var skipMode: SkipMode = .button
    /** ISO 639-1 codes, most wanted first; never empty. Used for subtitles and their search. */
    public var subtitleLanguages: [String] = ["en"]
    /** Turn on subtitles in the first available listed language when playback starts. */
    public var autoSubtitles = true
    /** ISO 639-1 code of the preferred audio, or nil for the file's own default. */
    public var audioLanguage: String?
    public var subtitleStyle: SubtitleStyle = .shadow
    public var subtitleSize: SubtitleSize = .medium
    /** Show only what is in the viewer's own folder, while one is connected. Set for every device on the computer. */
    public var folderOnly = false
    /** From before there were profiles: what the first one starts with. Saved as `theme`. */
    public var accent: Accent = .ink

    public init() {}
}

/**
 * The user's settings, saved as JSON in Application Support with the same keys
 * the Android app keeps in its shared preferences. Readable from any thread;
 * SwiftUI views that read [state] update when it changes.
 */
public final class Settings: Perceptible, @unchecked Sendable {
    private let file: URL?
    private let storage: Locked<Prefs>
    private let registrar = PerceptionRegistrar()

    /** [dir] nil keeps the settings in memory only (tests, previews). */
    public init(dir: URL?) {
        file = dir?.appendingPathComponent("settings.json")
        storage = Locked(Self.read(file))
    }

    public var state: Prefs {
        registrar.access(self, keyPath: \.state)
        return storage.current
    }

    private static func read(_ file: URL?) -> Prefs {
        let defaults = Prefs()
        guard let file, let data = try? Data(contentsOf: file),
              let raw = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return defaults }
        func string(_ key: String) -> String? { raw[key] as? String }
        func bool(_ key: String, _ fallback: Bool) -> Bool { raw[key] as? Bool ?? fallback }
        var p = Prefs()
        if let order = string("providers")?.split(separator: ",").compactMap({ MetadataProvider(rawValue: String($0)) }) {
            var seen = Set<MetadataProvider>()
            p.providers = (order + MetadataProvider.allCases).filter { seen.insert($0).inserted }
        }
        p.indexer = string("indexer").flatMap(Indexer.init(rawValue:)) ?? defaults.indexer
        p.debrid = string("debrid").flatMap(DebridService.init(rawValue:)) ?? defaults.debrid
        p.externalPlayer = bool("external_player", defaults.externalPlayer)
        p.playMode = string("play_mode").flatMap(PlayMode.init(rawValue:)) ?? defaults.playMode
        p.autoplayNext = bool("autoplay_next", defaults.autoplayNext)
        p.skipMode = string("skip_mode").flatMap(SkipMode.init(rawValue:)) ?? defaults.skipMode
        let languages = string("subtitle_languages")?.split(separator: ",").map(String.init).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        p.subtitleLanguages = (languages?.isEmpty == false ? languages : nil) ?? defaults.subtitleLanguages
        p.autoSubtitles = bool("subtitles_on", defaults.autoSubtitles)
        p.audioLanguage = string("audio_language")
        p.subtitleStyle = string("subtitle_style").flatMap(SubtitleStyle.init(rawValue:)) ?? defaults.subtitleStyle
        p.subtitleSize = string("subtitle_size").flatMap(SubtitleSize.init(rawValue:)) ?? defaults.subtitleSize
        p.folderOnly = bool("folder_only", defaults.folderOnly)
        p.accent = string("theme").flatMap(Accent.init(rawValue:)) ?? defaults.accent
        return p
    }

    private static func encode(_ p: Prefs) -> Data? {
        var raw: [String: Any] = [
            "providers": p.providers.map(\.rawValue).joined(separator: ","),
            "indexer": p.indexer.rawValue,
            "debrid": p.debrid.rawValue,
            "external_player": p.externalPlayer,
            "play_mode": p.playMode.rawValue,
            "autoplay_next": p.autoplayNext,
            "skip_mode": p.skipMode.rawValue,
            "subtitle_languages": p.subtitleLanguages.joined(separator: ","),
            "subtitles_on": p.autoSubtitles,
            "subtitle_style": p.subtitleStyle.rawValue,
            "subtitle_size": p.subtitleSize.rawValue,
            "folder_only": p.folderOnly,
            "theme": p.accent.rawValue,
        ]
        if let a = p.audioLanguage { raw["audio_language"] = a }
        return try? JSONSerialization.data(withJSONObject: raw, options: [.sortedKeys, .prettyPrinted])
    }

    public func update(_ transform: (Prefs) -> Prefs) {
        let next = registrar.withMutation(of: self, keyPath: \.state) {
            storage.withLock { p -> Prefs in
                p = transform(p)
                return p
            }
        }
        if let file, let data = Self.encode(next) {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }
}

@available(iOS 17, macOS 14, *)
extension Settings: Observable {}
