// Titles asked for that aren't in the folder yet, and the ones that became ready.
// The words and rules are those of `stage` and `DenProvider` in web/lib/den.tsx; RequestList.kt has them too. Change the three together.
import Foundation
import DenCore
import Perception

/** One of several the computer found for a title, when it can't decide between them. */
public struct RequestChoice: Codable, Sendable, Equatable, Identifiable {
    public let key: String
    public let name: String
    public let size: Int?
    /** It isn't the title asked for but another one, saved under its own name: `movie`, `series`, or `title` when the kind isn't known. */
    public let other: String?
    /** What sets it apart, written by the computer: "54 seeders · 1080p · HEVC". */
    public let about: String?
    public var id: String { key }

    public init(key: String, name: String, size: Int?, other: String? = nil, about: String? = nil) {
        self.key = key
        self.name = name
        self.size = size
        self.other = other
        self.about = about
    }

    /** What kind of other title it is, in words. */
    public var otherWords: String? {
        switch other {
        case nil: nil
        case "movie": "Another movie"
        case "series": "Another show"
        default: "Another title"
        }
    }

    /** The line under its name, or nil when there is nothing to say. */
    public var line: String? {
        let said = [otherWords, about].compactMap { $0 }.filter { !$0.isEmpty }
        return said.isEmpty ? nil : said.joined(separator: " · ")
    }

    /** Above the choices: whether the title itself is among them. */
    public static func words(_ name: String, _ choices: [RequestChoice]) -> String {
        choices.allSatisfy { $0.other != nil }
            ? "Den couldn't find \(name). These come closest, and are added under their own name."
            : "There is more than one \(name)."
    }
}

/** A title on the computer's request list. */
public struct QueuedRequest: Decodable, Sendable, Equatable {
    public enum State: String, Sendable { case waiting, working, done, failed, missing, choose, unknown }

    public let id: String
    public var state: State
    /** 0 to 100, or nil when it isn't known. */
    public var progress: Int?
    /** Only for a title this device asked for, while the state is `choose`. */
    public var choices: [RequestChoice]
    /** Another title was chosen in its place: the path of its file in the folder. */
    public var became: String?

    public init(id: String, state: State, progress: Int? = nil, choices: [RequestChoice] = [], became: String? = nil) {
        self.id = id
        self.state = state
        self.progress = progress
        self.choices = choices
        self.became = became
    }

    private enum CodingKeys: String, CodingKey { case id, state, progress, choices, became }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        state = State(rawValue: try c.decode(String.self, forKey: .state)) ?? .unknown
        progress = try c.decodeIfPresent(Double.self, forKey: .progress).map { Int(min(max($0, 0), 100)) }
        choices = try c.decodeIfPresent([RequestChoice].self, forKey: .choices) ?? []
        became = try c.decodeIfPresent(String.self, forKey: .became)
    }
}

/** How a title on the request list is coming along, in words. */
public struct RequestStage: Sendable, Equatable {
    public enum Bar: Sendable, Equatable {
        /** There is nothing to measure. */
        case none
        /** Under way, but how far isn't known. */
        case moving
        case at(Int)
    }

    /** What it goes through, in order. */
    public static let steps = ["Find it", "Get it", "Ready"]

    public let words: String
    /** How far [step] is. */
    public var bar = Bar.none
    /** Which of [steps] it is at; nil when nothing is going on, and one past the last when it is here. */
    public var step: Int?
    public var choose = false
    public var failed = false

    public init(words: String, bar: Bar = .none, step: Int? = nil, choose: Bool = false, failed: Bool = false) {
        self.words = words
        self.bar = bar
        self.step = step
        self.choose = choose
        self.failed = failed
    }

    /** The percentage to write beside the words, while there is one between nothing and all. */
    public var percent: Int? { if case .at(let p) = bar, p > 0, p < 100 { p } else { nil } }
}

/** About how long the rest takes, from how fast it went since it was first looked at. */
public struct RequestPace: Sendable {
    private var from: (percent: Int, at: Date)?

    public init() {}

    /** Nil until that says enough. */
    public mutating func left(_ percent: Int?, at now: Date = Date()) -> String? {
        guard let percent, let from, percent >= from.percent else {
            from = percent.map { ($0, now) }
            return nil
        }
        let gone = percent - from.percent, time = now.timeIntervalSince(from.at)
        guard gone >= 2, time >= 8 else { return nil }
        let minutes = Int((Double(100 - percent) * time / Double(gone) / 60).rounded())
        if minutes < 1 { return "Less than a minute left" }
        if minutes == 1 { return "About a minute left" }
        return minutes < 90 ? "About \(minutes) minutes left" : "About \(Int((Double(minutes) / 60).rounded())) hours left"
    }
}

/** What one profile asked for and what became ready. The list on the computer is only kept in memory. */
public final class RequestList: Perceptible, @unchecked Sendable {
    public struct Asked: Codable, Sendable, Equatable {
        public let ref: TitleRef
        /** The profile's name when it was asked for: the computer has it by that, whatever the name is now. */
        public let by: String
    }

    /** Something asked for that became ready. */
    public struct News: Codable, Sendable, Equatable {
        public let ref: TitleRef
        public let at: Date
        public var seen: Bool
    }

    struct State: Codable, Equatable {
        /** The computer it was asked of. */
        var computer: String?
        var asked: [Asked] = []
        /** Newest first. */
        var news: [News] = []
        /** The failed ones the viewer has looked at. */
        var seenFailed: [String] = []
        /** The computer's list, oldest first; nil when nothing there works through it. */
        var queue: [QueuedRequest]?
        /** A private account that isn't open: what it asked for is kept, and doesn't show. */
        var hidden = false

        /** What shows. */
        var waiting: [Asked] { hidden ? [] : asked }

        private enum CodingKeys: String, CodingKey { case computer, asked, news, seenFailed }
    }

    static let most = 30

    private let file: URL?
    private let storage: Locked<State>
    private let registrar = PerceptionRegistrar()
    /** Choices the viewer has been asked to make already, so each opens by itself once. */
    private let told = Locked<Set<String>>([])

    /** [dir] nil keeps it in memory only. */
    public init(dir: URL?) {
        file = dir?.appendingPathComponent("requests.json")
        storage = Locked(file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State())
    }

    private var state: State {
        registrar.access(self, keyPath: \.state)
        return storage.current
    }

    /** Nothing is redrawn or written when nothing changed: the list is asked for every few seconds. */
    private func update(_ change: (inout State) -> Void) {
        let old = storage.current
        var tried = old
        change(&tried)
        guard tried != old else { return }
        let next = registrar.withMutation(of: self, keyPath: \.state) {
            storage.withLock { s -> State in change(&s); return s }
        }
        var kept = next, before = old
        kept.queue = nil
        before.queue = nil
        if next.asked != old.asked || next.news != old.news { changed.withLock { $0 += 1 } }
        guard kept != before, let file, let data = try? JSONEncoder().encode(next) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    // MARK: Sharing it with the profile's other devices

    private let changed = Locked(0)
    /** Goes up with each change to what is shared. */
    var revision: Int { changed.current }
    /** All that is kept, also what doesn't show. */
    var everything: (asked: [Asked], news: [News]) { let s = storage.current; return (s.asked, s.news) }
    func take(asked: [Asked], news: [News]) { update { $0.asked = asked; $0.news = news } }

    // MARK: Reading

    /** Oldest first. */
    public var asked: [Asked] { state.waiting }
    public var news: [News] { state.hidden ? [] : state.news }
    public var hidden: Bool { state.hidden }
    public var queue: [QueuedRequest]? { state.queue }

    public func queued(_ id: String) -> QueuedRequest? { state.queue?.first { $0.id == id } }

    public func stage(_ id: String) -> RequestStage { Self.stage(state.queue, id) }

    static func stage(_ queue: [QueuedRequest]?, _ id: String) -> RequestStage {
        guard let queue, let at = queue.firstIndex(where: { $0.id == id }) else { return RequestStage(words: "On the request list") }
        switch queue[at].state {
        case .failed: return RequestStage(words: "It couldn't be added to your folder.", failed: true)
        case .choose: return RequestStage(words: "Choose which one to get", choose: true)
        case .missing: return RequestStage(words: "Not found yet. Den keeps looking.")
        case .done: return RequestStage(words: "Adding it to your folder", bar: .moving, step: 2)
        case .working:
            guard let progress = queue[at].progress else { return RequestStage(words: "Looking for it", bar: .moving, step: 0) }
            if progress == 100 { return RequestStage(words: "Adding it to your folder", bar: .moving, step: 2) }
            // 0% says only that it began.
            return RequestStage(words: "Getting it", bar: progress == 0 ? .moving : .at(progress), step: 1)
        case .unknown: return RequestStage(words: "On the request list")
        case .waiting:
            let ahead = queue[..<at].filter { $0.state == .waiting || $0.state == .working }.count
            return ahead > 0 ? RequestStage(words: "Waiting, \(ahead) ahead of it", bar: .at(0), step: 0) : RequestStage(words: "Starting", bar: .moving, step: 0)
        }
    }

    private static func failed(_ s: State) -> [String] {
        s.waiting.map(\.ref.id).filter { id in s.queue?.contains { $0.id == id && $0.state == .failed } == true }
    }

    /** How many things in the bell are new or need an answer. */
    public var unseen: Int {
        let s = state
        return (s.hidden ? [] : s.news).filter { !$0.seen }.count
            + Self.failed(s).filter { !s.seenFailed.contains($0) }.count
            + s.waiting.filter { a in s.queue?.contains { $0.id == a.ref.id && !$0.choices.isEmpty } == true }.count
    }

    /** Whether a file asked for may be in the folder: finished, cleared by another device, or fetched by something else. */
    public var worthALook: Bool {
        let s = state
        guard let queue = s.queue else { return !s.waiting.isEmpty }
        return s.waiting.contains { a in
            guard let q = queue.first(where: { $0.id == a.ref.id }) else { return true }
            return q.state == .done || q.state == .missing
        }
    }

    /** Seconds until the list is asked for again: soon while its popup is open or something is under way. */
    public func pause(following: Bool) -> Double {
        let s = state
        guard let queue = s.queue else { return 60 }
        let working = s.waiting.contains { a in queue.contains { $0.id == a.ref.id && $0.state == .working } }
        return following || working ? 2 : 10
    }

    // MARK: Changing

    public func hide(_ hidden: Bool) { update { $0.hidden = hidden } }

    /** Another computer has another list. Nil: none is connected. */
    public func belong(to computer: String?) {
        update { s in
            if s.computer != nil, s.computer != computer {
                let hidden = s.hidden
                s = State()
                s.hidden = hidden
            }
            s.computer = computer
        }
    }

    public func add(_ ref: TitleRef, by: String) {
        update { s in
            guard !s.asked.contains(where: { FolderLibrary.same($0.ref, ref) }) else { return }
            s.asked.append(Asked(ref: ref, by: by))
        }
    }

    /** What the computer's list says now. */
    public func follow(_ queue: [QueuedRequest]?) { update { $0.queue = queue } }

    /** One was chosen: it waits for its turn, until the computer says more. */
    public func chosen(_ id: String) {
        update { s in
            if let i = s.queue?.firstIndex(where: { $0.id == id }) { s.queue?[i] = QueuedRequest(id: id, state: .waiting) }
        }
    }

    /**
     * Moves what is in the folder now to the news. Gives what was asked for, and the folder's own title for each: another one
     * when that was chosen in its place.
     */
    public func arrive(_ titles: [FolderTitle], at now: Date = Date()) -> [(asked: Asked, ref: TitleRef)] {
        let s = storage.current
        let here = s.waiting.compactMap { a -> (asked: Asked, ref: TitleRef)? in
            let path = s.queue?.first { $0.id == a.ref.id }?.became
            let it = titles.first { t in path.map { p in t.items.contains { $0.file.path == p } } ?? FolderLibrary.same(t.ref, a.ref) }
            return it.map { (asked: a, ref: $0.ref) }
        }
        guard !here.isEmpty else { return [] }
        update { s in
            s.asked.removeAll { a in here.contains { $0.asked == a } }
            let old = s.news.filter { n in !here.contains { FolderLibrary.same($0.ref, n.ref) } }
            s.news = Array((here.map { News(ref: $0.ref, at: now, seen: false) } + old).prefix(Self.most))
        }
        return here
    }

    /** The bell was looked at. A choice still to be made keeps counting. */
    public func see() {
        update { s in
            for i in s.news.indices { s.news[i].seen = true }
            // Only those that failed and still have: one that fails again is new.
            if s.queue != nil { s.seenFailed = Self.failed(s) }
        }
    }

    public func clearNews() { update { $0.news = [] } }

    /**
     * A title whose choice should open by itself: once for each set of choices. [open] is the title a popup
     * follows now; with [busy], a popup about something else or a video is up, so the choice waits its turn.
     */
    public func choiceToOffer(open: String?, busy: Bool) -> TitleRef? {
        let s = storage.current
        for q in s.queue ?? [] {
            guard let first = q.choices.first, let title = s.waiting.first(where: { $0.ref.id == q.id })?.ref else { continue }
            let which = "\(q.id) \(first.key)"
            if told.current.contains(which) || (busy && open != q.id) { continue }
            told.withLock { _ = $0.insert(which) }
            return title
        }
        return nil
    }
}

@available(iOS 17, macOS 14, *)
extension RequestList: Observable {}
