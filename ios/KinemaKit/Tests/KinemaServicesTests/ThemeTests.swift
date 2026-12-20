import Foundation
import Testing
@testable import KinemaServices

@Suite struct ThemeTests {
    /// WCAG contrast between two colours, 1 to 21.
    private func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        func light(_ c: UInt32) -> Double {
            func channel(_ shift: UInt32) -> Double {
                let v = Double((c >> shift) & 0xFF) / 255
                return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
        }
        let (x, y) = (light(a), light(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    @Test(arguments: AppTheme.allCases) func textReadsInEveryTheme(_ theme: AppTheme) {
        let c = theme.colors
        for surface in [c.background, c.panel, c.surface, c.surfaceHigh, c.accentWash] {
            #expect(contrast(c.text, surface) >= 7)
            #expect(contrast(c.muted, surface) >= 4.5)
            #expect(contrast(c.accent, surface) >= 4.5)
        }
        #expect(contrast(c.onAccent, c.accent) >= 7)
        #expect(contrast(c.deep, 0xFFFFFF) >= 4.5)
        // A switch that is on must stand out from the row it is in.
        #expect(contrast(c.mid, c.surface) >= 2)
    }

    @Test func themeIsDuskUntilOneIsChosenAndThenKept() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(Settings(dir: dir).state.theme == .dusk)
        Settings(dir: dir).update { var p = $0; p.theme = .aurora; return p }
        #expect(Settings(dir: dir).state.theme == .aurora)
    }

    @Test func anUnknownSavedThemeFallsBackToDusk() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data(#"{"theme":"gone","autoplay_next":false}"#.utf8).write(to: dir.appendingPathComponent("settings.json"))
        let state = Settings(dir: dir).state
        #expect(state.theme == .dusk)
        #expect(!state.autoplayNext)
    }
}
