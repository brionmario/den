import Foundation

/// What the server says while it shares, one line of JSON at a time (`report` in den_server.py).
public struct Sharing: Decodable, Equatable {
    public var name: String
    public var address: String
    /// The Mac's name on the network, such as "my-mac.local", which stays when the address changes. Empty when it has none.
    public var host: String
    public var port: Int
    public var videos: Int
    public var watching: Int
    /// The admin password is still the one everyone knows.
    public var mustChange: Bool
    /// Another port was chosen, and is used after a restart.
    public var restart: Bool
    public var code: String
    public var codeUntil: Int

    public var page: URL? { URL(string: "http://\(lasting):\(port)/") }
    public var admin: URL? { URL(string: "http://\(lasting):\(port)/admin") }
    private var lasting: String { host.isEmpty ? address : host }

    /// Where to open Den: the name, and the number for a device that can't look names up.
    public var addresses: [(name: String, value: String)] {
        host.isEmpty ? [("Address", "\(address):\(port)")] : [("Address", "\(host):\(port)"), ("IP address", "\(address):\(port)")]
    }
    public var spacedCode: String { code.count == 6 ? "\(code.prefix(3)) \(code.suffix(3))" : code }

    /// "142 videos", and who is watching when someone is.
    public var summary: String {
        let shared = "\(videos) video\(videos == 1 ? "" : "s")"
        return watching == 0 ? shared : "\(shared), \(watching) watching"
    }
}

/// Why it isn't sharing.
public enum Problem: Equatable {
    case noFolder
    case missingFolder(String, only: Bool)
    case alreadyRunning
    case portTaken(Int)
    case noPython
    case noServer
    case failed(String)

    public var title: String {
        switch self {
        case .noFolder: "Choose a folder to start"
        case .missingFolder: "Folder not found"
        case .alreadyRunning: "Already running"
        case .portTaken: "Port in use"
        case .noPython: "Python is needed"
        case .noServer: "Server not found"
        case .failed: "Couldn't start"
        }
    }

    public var words: String {
        switch self {
        case .noFolder: "Den plays the videos in a folder on this Mac."
        case .missingFolder(let path, _): "\((path as NSString).lastPathComponent) isn't there. If it is on a drive, connect it and try again."
        case .alreadyRunning: "Den is already sharing from this Mac, maybe in a Terminal window. Stop it there, then try again."
        case .portTaken(let port): "Another program uses port \(port)."
        case .noPython: "Den's server needs Python 3.9 or later."
        case .noServer: "The Den folder this app was made from has moved. Run scripts/mac-install.sh in it again."
        case .failed(let why): why
        }
    }
}

public enum ServerState: Equatable {
    case stopped, starting, stopping
    case sharing(Sharing)
    case problem(Problem)

    /// A line the server wrote, or nil when it isn't one of its reports.
    public init?(line: Data) {
        struct Report: Decodable {
            var state: String
            var words, folder: String?
            var only: Bool?
            var port: Int?
        }
        let decoder = JSONDecoder()
        guard let report = try? decoder.decode(Report.self, from: line) else { return nil }
        switch report.state {
        case "sharing":
            guard let sharing = try? decoder.decode(Sharing.self, from: line) else { return nil }
            self = .sharing(sharing)
        case "folder": self = .problem(.noFolder)
        case "missing": self = .problem(.missingFolder(report.folder ?? "", only: report.only ?? false))
        case "running": self = .problem(.alreadyRunning)
        case "port": self = .problem(.portTaken(report.port ?? 0))
        default: self = .problem(.failed(report.words ?? "The server stopped."))
        }
    }
}

/// Puts what a pipe gives back together into lines.
struct Lines {
    private var rest = Data()

    mutating func add(_ data: Data) -> [Data] {
        rest.append(data)
        var lines: [Data] = []
        while let end = rest.firstIndex(of: 0x0A) {
            lines.append(Data(rest[rest.startIndex..<end]))
            rest = Data(rest[rest.index(after: end)...])
        }
        return lines
    }
}
