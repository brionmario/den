import XCTest
@testable import DenCore

final class SubtitleTimingTests: XCTestCase {
    func testMovesByAQuarterOfASecond() {
        XCTAssertEqual(SubtitleTiming.move(0, 1), 250)
        XCTAssertEqual(SubtitleTiming.move(0, -1), -250)
        XCTAssertEqual(SubtitleTiming.move(SubtitleTiming.move(0, 7), -7), 0)
    }

    func testStaysInRange() {
        XCTAssertEqual(SubtitleTiming.move(30_000, 1), 30_000)
        XCTAssertEqual(SubtitleTiming.move(-29_900, -1), -30_000)
    }

    func testLabels() {
        XCTAssertEqual(SubtitleTiming.label(0), "On time")
        XCTAssertEqual(SubtitleTiming.label(250), "0.25 s later")
        XCTAssertEqual(SubtitleTiming.label(-500), "0.5 s earlier")
        XCTAssertEqual(SubtitleTiming.label(10_000), "10 s later")
        XCTAssertEqual(SubtitleTiming.label(-1_250), "1.25 s earlier")
    }
}
