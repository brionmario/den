import XCTest
@testable import ServerKit

final class DevicesTests: XCTestCase {
    private var folder: URL!
    private var defaults: UserDefaults!
    private let suite = "den-tests-\(UUID().uuidString)"
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suite)
        try FileManager.default.removeItem(at: folder)
    }

    /// Notes for devices with these days left, and a script in place of the real one.
    private func renewer(_ days: [String: Double], _ script: String) throws -> Renewer {
        for (id, left) in days {
            let expires = ISO8601DateFormatter().string(from: now.addingTimeInterval(left * Device.day))
            try Data(#"{"id":"\#(id)","name":"\#(id)","expires":"\#(expires)"}"#.utf8).write(to: folder.appendingPathComponent("\(id).json"))
        }
        let file = folder.appendingPathComponent("install.sh")
        try Data("echo \"$@\" >> '\(folder.path)/ran'\n\(script)\n".utf8).write(to: file)
        return Renewer(script: file, folder: folder, defaults: defaults)
    }

    private var ran: [String] {
        ((try? String(contentsOf: folder.appendingPathComponent("ran"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }

    private func wait(_ renewer: Renewer) {
        let end = Date().addingTimeInterval(10)
        while renewer.working != nil, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        XCTAssertNil(renewer.working)
    }

    func testRenewsOnlyWhatIsDueAndAutomatic() throws {
        let renewer = try renewer(["due": 3, "early": 6, "off": 1, "ended": -2], "")
        for device in renewer.devices where device.id != "off" { defaults.set((defaults.stringArray(forKey: "renewsDevices") ?? []) + [device.id], forKey: "renewsDevices") }
        renewer.check(now: now)
        wait(renewer)
        XCTAssertEqual(ran, ["--device due --no-launch --if-near", "--device ended --no-launch --if-near"])
    }

    func testWaitsWhileSomeoneWatches() throws {
        let renewer = try renewer(["due": 1], "")
        defaults.set(["due"], forKey: "renewsDevices")
        renewer.isFree = { false }
        renewer.check(now: now)
        XCTAssertNil(renewer.working)
        XCTAssertEqual(ran, [])
    }

    func testSaysOnceThatOneIsEnding() throws {
        let renewer = try renewer(["a": 0.5, "b": 3], "echo \"ipad-install.sh: can't be reached.\" >&2; exit 3")
        defaults.set(["a", "b"], forKey: "renewsDevices")
        var told: [String] = []
        renewer.ending = { told.append($0.id) }
        for _ in 0..<2 {
            renewer.check(now: now)
            wait(renewer)
        }
        XCTAssertEqual(told, ["a"])
        XCTAssertEqual(renewer.problems["b"], "Can't be reached.")
    }

    func testSaysWhatIsLeftToDoAfterAnInstall() throws {
        let renewer = try renewer([:], "echo Installed Den; echo 'To open it the first time, trust yourself'")
        renewer.install()
        wait(renewer)
        XCTAssertEqual(renewer.installNote, "To open it the first time, trust yourself")
    }

    func testReadsNotesAndSkipsOthers() throws {
        let renewer = try renewer(["a": 1.5], "")
        try Data("{".utf8).write(to: folder.appendingPathComponent("broken.json"))
        let device = try XCTUnwrap(renewer.devices.first)
        XCTAssertEqual(renewer.devices.count, 1)
        XCTAssertFalse(device.isEnding(now: now))
        XCTAssertTrue(device.words(now: now).hasPrefix("Opens until"))
        XCTAssertTrue(device.words(now: now.addingTimeInterval(2 * Device.day)).hasPrefix("Stopped opening on"))
    }
}
