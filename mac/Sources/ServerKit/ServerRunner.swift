import Foundation

/// Starts and stops the server, and passes on what it says. Used on the main thread.
///
/// One is kept for as long as the app is open. The server stops when its stdin closes, so it never outlives the app, even after a crash.
public final class ServerRunner {
    public private(set) var state = ServerState.stopped {
        didSet { if state != oldValue { changed(state) } }
    }
    public var changed: (ServerState) -> Void = { _ in }

    private let script: URL
    private let extra: [String]
    private let findPython: () -> URL?
    private var process: Process?
    private var input: Pipe?
    private var afterStop: [() -> Void] = []

    /// `extra` is for tests.
    public init(script: URL, extra: [String] = [], findPython: @escaping () -> URL? = { Python.find() }) {
        self.script = script
        self.extra = extra
        self.findPython = findPython
    }

    public var isRunning: Bool { process != nil }

    /// `options` are the server's own, such as `--folder`. It remembers them.
    public func start(_ options: [String] = []) {
        guard process == nil, state != .starting else { return }
        guard FileManager.default.fileExists(atPath: script.path) else { return state = .problem(.noServer) }
        state = .starting
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let python = findPython()
            DispatchQueue.main.async { [self] in
                guard state == .starting else { return finish(.stopped) }  // Stopped meanwhile.
                guard let python else { return finish(.problem(.noPython)) }
                run(python, options)
            }
        }
    }

    public func stop(then done: @escaping () -> Void = {}) {
        guard let process else {
            // While Python is looked for there is nothing to stop yet: start() sees this and goes no further.
            if state == .starting { state = .stopping; afterStop.append(done) } else if state == .stopping { afterStop.append(done) } else { state = .stopped; done() }
            return
        }
        afterStop.append(done)
        guard state != .stopping else { return }
        state = .stopping
        try? input?.fileHandleForWriting.close()
        // It is still reading a large folder, or is stuck.
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { if process.isRunning { process.terminate() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { if process.isRunning { kill(process.processIdentifier, SIGKILL) } }
    }

    public func restart(_ options: [String] = []) {
        stop { [self] in start(options) }
    }

    private func finish(_ last: ServerState) {
        process = nil
        input = nil
        state = last
        let waiting = afterStop
        afterStop = []
        waiting.forEach { $0() }
    }

    private func run(_ python: URL, _ options: [String]) {
        let process = Process(), input = Pipe(), output = Pipe(), errors = Pipe()
        process.executableURL = python
        process.arguments = [script.path, "--report"] + extra + options
        process.currentDirectoryURL = script.deletingLastPathComponent()
        process.environment = Python.environment()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors

        var lines = Lines(), said: ServerState?, tail = Data()
        output.fileHandleForReading.readabilityHandler = { [self] handle in
            let data = handle.availableData
            if data.isEmpty { return handle.readabilityHandler = nil }
            DispatchQueue.main.async { [self] in
                for state in lines.add(data).compactMap(ServerState.init(line:)) {
                    said = state
                    guard self.process === process, self.state != .stopping else { continue }
                    if case .sharing = state { self.state = state }
                }
            }
        }
        errors.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { return handle.readabilityHandler = nil }
            DispatchQueue.main.async { tail = Data((tail + data).suffix(4096)) }
        }
        process.terminationHandler = { [self] _ in
            // A moment for its last words, which come over the pipes.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [self] in
                guard self.process === process else { return }
                if self.state == .stopping { return self.finish(.stopped) }
                if case .problem? = said { return self.finish(said!) }
                let why = String(decoding: tail, as: UTF8.self).split(separator: "\n").last.map(String.init)
                self.finish(.problem(.failed(why ?? "The server stopped by itself.")))
            }
        }
        do {
            try process.run()
            self.process = process
            self.input = input
        } catch {
            finish(.problem(.failed(error.localizedDescription)))
        }
    }
}
