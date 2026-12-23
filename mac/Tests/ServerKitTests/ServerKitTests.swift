import XCTest
@testable import ServerKit

final class ServerKitTests: XCTestCase {
    private func state(_ json: String) -> ServerState? { ServerState(line: Data(json.utf8)) }

    func testReadsWhatIsShared() {
        let line = #"{"state":"sharing","name":"Mac","address":"192.168.1.20","host":"my-mac.local","port":8642,"videos":1,"watching":0,"mustChange":true,"restart":false,"code":"012345","codeUntil":9}"#
        guard case .sharing(let s)? = state(line) else { return XCTFail("not sharing") }
        XCTAssertEqual(s.admin?.absoluteString, "http://my-mac.local:8642/admin")
        XCTAssertEqual(s.addresses.map(\.value), ["my-mac.local:8642", "192.168.1.20:8642"])
        var nameless = s
        nameless.host = ""
        XCTAssertEqual(nameless.page?.absoluteString, "http://192.168.1.20:8642/")
        XCTAssertEqual(nameless.addresses.map(\.value), ["192.168.1.20:8642"])
        XCTAssertEqual(s.spacedCode, "012 345")
        XCTAssertEqual(s.summary, "1 video")
        var busy = s
        (busy.videos, busy.watching) = (20, 2)
        XCTAssertEqual(busy.summary, "20 videos, 2 watching")
    }

    func testReadsWhyItDidNotStart() {
        XCTAssertEqual(state(#"{"state":"folder","words":"No"}"#), .problem(.noFolder))
        XCTAssertEqual(state(#"{"state":"missing","folder":"/Volumes/A/Films","only":true}"#), .problem(.missingFolder("/Volumes/A/Films", only: true)))
        XCTAssertEqual(state(#"{"state":"running","port":8642}"#), .problem(.alreadyRunning))
        XCTAssertEqual(state(#"{"state":"port","port":8642}"#), .problem(.portTaken(8642)))
        XCTAssertEqual(state(#"{"state":"failed","words":"Why"}"#), .problem(.failed("Why")))
        XCTAssertNil(state("Paired with a phone"))
    }

    func testPutsLinesTogether() {
        var lines = Lines()
        XCTAssertEqual(lines.add(Data("on".utf8)), [])
        XCTAssertEqual(lines.add(Data("e\ntwo\nth".utf8)), [Data("one".utf8), Data("two".utf8)])
        XCTAssertEqual(lines.add(Data("ree\n".utf8)), [Data("three".utf8)])
    }

    func testEnvironmentFindsHomebrew() {
        XCTAssertEqual(Python.environment(["PATH": "/usr/bin:/usr/local/bin"])["PATH"],
                       "/opt/homebrew/bin:/Library/Frameworks/Python.framework/Versions/Current/bin:/usr/bin:/usr/local/bin")
        XCTAssertNil(Python.find(in: ["/nowhere"]))
    }

    // MARK: Running a stand-in for the server

    private func runner(_ script: String, python: String? = "/bin/sh") throws -> ServerRunner {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).sh")
        try script.write(to: file, atomically: true, encoding: .utf8)
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        return ServerRunner(script: file) { python.map { URL(fileURLWithPath: $0) } }
    }

    private func wait(_ runner: ServerRunner, until wanted: @escaping (ServerState) -> Bool) {
        let reached = expectation(description: "state")
        reached.assertForOverFulfill = false
        runner.changed = { if wanted($0) { reached.fulfill() } }
        if wanted(runner.state) { reached.fulfill() }
        wait(for: [reached], timeout: 10)
    }

    private let sharing = #"echo '{"state":"sharing","name":"A","address":"1.2.3.4","host":"","port":1,"videos":0,"watching":0,"mustChange":false,"restart":false,"code":"123456","codeUntil":1}'"#

    func testSharesThenStopsWhenItsInputCloses() throws {
        let runner = try runner(sharing + "\ncat >/dev/null")
        runner.start()
        wait(runner) { if case .sharing = $0 { true } else { false } }
        let started = Date()
        runner.stop()
        wait(runner) { $0 == .stopped }
        XCTAssertLessThan(Date().timeIntervalSince(started), 3)  // By itself, not because it was made to.
        XCTAssertFalse(runner.isRunning)
    }

    func testRestarts() throws {
        let runner = try runner(sharing + "\ncat >/dev/null")
        runner.start()
        wait(runner) { if case .sharing = $0 { true } else { false } }
        runner.restart()
        wait(runner) { $0 == .starting }
        wait(runner) { if case .sharing = $0 { true } else { false } }
        runner.stop()
        wait(runner) { $0 == .stopped }
    }

    func testStoppedBeforeItStarted() throws {
        let runner = try runner(sharing + "\ncat >/dev/null")
        runner.start()
        runner.stop()
        wait(runner) { $0 == .stopped }
        XCTAssertFalse(runner.isRunning)
    }

    func testSaysWhy() throws {
        var runner = try runner("echo '{\"state\":\"folder\"}'; exit 1")
        runner.start()
        wait(runner) { $0 == .problem(.noFolder) }
        runner = try self.runner("echo Traceback >&2; echo 'Error: no' >&2; exit 1")
        runner.start()
        wait(runner) { $0 == .problem(.failed("Error: no")) }
        runner = try self.runner("", python: nil)
        runner.start()
        wait(runner) { $0 == .problem(.noPython) }
        runner = ServerRunner(script: URL(fileURLWithPath: "/nowhere/den_server.py"))
        runner.start()
        XCTAssertEqual(runner.state, .problem(.noServer))
    }

    /// The real one, with settings of its own that hold no folder, so it says so and shares nothing.
    func testRunsTheRealServer() throws {
        let script = URL(fileURLWithPath: #filePath).appendingPathComponent("../../../../server/den_server.py").standardizedFileURL
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        try XCTSkipIf(Python.find() == nil, "no Python")
        let runner = ServerRunner(script: script, extra: ["--config", folder.appendingPathComponent("config.json").path])
        runner.start()
        wait(runner) { $0 == .problem(.noFolder) }
    }
}
