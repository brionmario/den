import Foundation

/// An iPhone or iPad that scripts/ipad-install.sh put Den on, from the note it leaves.
public struct Device: Codable, Equatable {
    public var id: String
    public var name: String
    /// When Apple's signature runs out, and Den no longer opens there.
    public var expires: Date

    static let day: TimeInterval = 24 * 60 * 60

    public func hasEnded(now: Date = Date()) -> Bool { expires <= now }
    /// A day or less is left.
    public func isEnding(now: Date = Date()) -> Bool { expires.timeIntervalSince(now) <= Self.day }
    /// Early enough to try for a few days while the device is out.
    func isDue(now: Date) -> Bool { expires.timeIntervalSince(now) <= 4 * Self.day }

    public func words(now: Date = Date()) -> String {
        let day = expires.formatted(.dateTime.day().month(.wide))
        return hasEnded(now: now) ? "Stopped opening on \(day)" : "Opens until \(day)"
    }

    static func all(in folder: URL) -> [Device] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { try? decoder.decode(Device.self, from: Data(contentsOf: $0)) }
            .sorted { ($0.name, $0.id) < ($1.name, $1.id) }
    }
}

/// Installs Den again on the owner's devices before its signature runs out, one at a time. Used on the main thread.
public final class Renewer {
    public enum Work: Equatable { case new, device(String) }

    public private(set) var working: Work?
    /// Why the last try didn't work, by device.
    public private(set) var problems: [String: String] = [:]
    /// Why the last install didn't work, or what is left to do on the device.
    public private(set) var installNote: String?
    public var changed: () -> Void = {}
    /// A device has a day or less left and couldn't be renewed. Said once for each signature.
    public var ending: (Device) -> Void = { _ in }
    /// Whether it may install by itself now.
    public var isFree: () -> Bool = { true }

    private let script: URL
    private let folder: URL
    private let defaults: UserDefaults

    public init(script: URL, folder: URL? = nil, defaults: UserDefaults = .standard) {
        self.script = script
        self.folder = folder ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Den/devices")
        self.defaults = defaults
    }

    public var devices: [Device] { Device.all(in: folder) }

    // MARK: Which ones it does by itself

    private static let automaticKey = "renewsDevices", toldKey = "toldEnding"

    private var automatic: [String] { defaults.stringArray(forKey: Self.automaticKey) ?? [] }
    public var hasAutomatic: Bool { !automatic.isEmpty }
    public func isAutomatic(_ device: Device) -> Bool { automatic.contains(device.id) }

    public func setAutomatic(_ device: Device, _ on: Bool) {
        defaults.set(automatic.filter { $0 != device.id } + (on ? [device.id] : []), forKey: Self.automaticKey)
        changed()
        if on { check() }
    }

    /// Renews each device that is due.
    public func check(now: Date = Date()) {
        guard working == nil, isFree() else { return }
        next(devices.filter { isAutomatic($0) && $0.isDue(now: now) }, now)
    }

    private func next(_ due: [Device], _ now: Date) {
        guard let device = due.first else { return }
        renew(device) { [self] worked in
            if !worked { tell(device, now) }
            next(Array(due.dropFirst()), now)
        }
    }

    private func tell(_ device: Device, _ now: Date) {
        var told = defaults.dictionary(forKey: Self.toldKey) as? [String: Date] ?? [:]
        guard device.isEnding(now: now), told[device.id] != device.expires else { return }
        told[device.id] = device.expires
        defaults.set(told, forKey: Self.toldKey)
        ending(device)
    }

    // MARK: Installing

    public func renew(_ device: Device, then done: @escaping (Bool) -> Void = { _ in }) {
        run(.device(device.id), ["--device", device.id, "--no-launch", "--if-near"]) { [self] problem, _ in
            problems[device.id] = problem
            done(problem == nil)
        }
    }

    /// Puts Den on the one that is connected.
    public func install() {
        run(.new, []) { [self] in installNote = $0 ?? $1 }
    }

    /// `done` gets what went wrong, or nil, and what is left to do.
    private func run(_ work: Work, _ options: [String], _ done: @escaping (String?, String?) -> Void) {
        guard working == nil else { return }
        working = work
        let finish = { [self] (problem: String?, left: String?) in
            working = nil
            done(problem, left)
            changed()
        }
        // A file, not a pipe: an install goes on to its end if Den is quit meanwhile.
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("den-install-\(UUID().uuidString).log")
        FileManager.default.createFile(atPath: output.path, contents: nil)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [script.path] + options
        process.environment = Python.environment()
        process.standardInput = FileHandle.nullDevice
        let handle = try? FileHandle(forWritingTo: output)
        process.standardOutput = handle
        process.standardError = handle
        process.terminationHandler = { process in
            let said = (try? String(contentsOf: output, encoding: .utf8)) ?? ""
            try? FileManager.default.removeItem(at: output)
            let worked = process.terminationStatus == 0
            DispatchQueue.main.async { finish(worked ? nil : Self.problem(said), Self.left(said)) }
        }
        do {
            try process.run()
            changed()
        } catch {
            finish(error.localizedDescription, nil)
        }
    }

    /// What the script says to do on the device: trust the owner's Apple ID, or open Den there.
    static func left(_ said: String) -> String? {
        said.split(separator: "\n").map(String.init).last { $0.hasPrefix("To open it the first time") || $0.hasPrefix("Installed, but") }
    }

    /// The script's last line, without its name.
    static func problem(_ said: String) -> String {
        let last = said.split(separator: "\n").last.map(String.init) ?? "It couldn't be installed."
        let name = "ipad-install.sh: "
        let words = last.hasPrefix(name) ? String(last.dropFirst(name.count)) : last
        return words.prefix(1).uppercased() + words.dropFirst()
    }
}
