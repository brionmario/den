// Settings › About, from android/.../ui/AboutGroup.kt at 5570daf. Links in place of the TV's QR code.
import SwiftUI
import Perception

private let SITE = URL(string: "https://filora.yeshandev.com")!
private let SOURCE = URL(string: "https://github.com/brionmario/the-den")!

/// The app and its version, who made it, credits, and where to find help.
struct AboutCard: View {
    var body: some View {
        WithPerceptionTracking {
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 16) {
                    DenTile()
                    VStack(alignment: .leading, spacing: 6) {
                        Text("The Den").font(.title3.weight(.semibold)).foregroundStyle(Palette.text)
                        Text("Your stories. Your screens.").font(.footnote).foregroundStyle(Palette.muted)
                        HStack(spacing: 8) {
                            Text("Version \(version)")
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 10).padding(.vertical, 3)
                                .background(Palette.surfaceHigh, in: Capsule())
                            Text("Free and open source · Apache 2.0").font(.footnote).foregroundStyle(Palette.muted)
                        }
                    }
                }
                InfoRow("Based on", value: "Filora by Pasindu Yeshan")
                Link(destination: SOURCE) { InfoRow("Source code", value: "brionmario/the-den") }
                Link(destination: SITE) { InfoRow("Filora's website", value: "filora.yeshandev.com") }
                VStack(alignment: .leading, spacing: 4) {
                    Text("CREDITS").font(.caption2.weight(.semibold)).foregroundStyle(Palette.muted)
                    Text("Inspired by Kinema by ThilinaTLM · Catalog from Cinemeta and TMDB · Subtitles from OpenSubtitles.com · Skip times from IntroDB · Player by AetherEngine")
                        .font(.footnote).foregroundStyle(Palette.muted)
                    Text("This product uses the TMDB API but is not endorsed or certified by TMDB.")
                        .font(.caption).foregroundStyle(Palette.muted)
                }
            }
            .padding(.vertical, 6)
        }
    }
}
