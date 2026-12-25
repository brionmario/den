import DenCore
import DenServices
import Perception
import SwiftUI

/// Moves the subtitles by a quarter of a second at a time. It sits at the top of the playing
/// video, so the picture and the subtitles stay in view. Both players use it.
struct SubtitleTimingCard: View {
    let ms: Int
    let move: (Int) -> Void
    let done: () -> Void

    var body: some View {
        WithPerceptionTracking {
            VStack(spacing: 12) {
                HStack(spacing: 20) {
                    Text("Subtitle timing").font(.headline).foregroundColor(Palette.text)
                    Spacer()
                    Button("Reset") { move(0) }.disabled(ms == 0).opacity(ms == 0 ? 0.4 : 1).frame(minHeight: 44)
                    Button("Done", action: done).font(.body.weight(.semibold)).frame(minHeight: 44)
                }
                .foregroundColor(Palette.accent)
                HStack(spacing: Spacing.buttons) {
                    step("Earlier", -1, enabled: ms > -SubtitleTiming.most)
                    Text(SubtitleTiming.label(ms))
                        .font(.body.weight(.semibold).monospacedDigit())
                        .foregroundColor(Palette.text)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                    step("Later", 1, enabled: ms < SubtitleTiming.most)
                }
            }
            .buttonStyle(PressStyle())
            .padding(EdgeInsets(top: 8, leading: 16, bottom: 16, trailing: 16))
            .frame(maxWidth: 420)
            .background(Palette.panel.opacity(0.94), in: RoundedRectangle(cornerRadius: 18))
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    private func step(_ label: String, _ steps: Int, enabled: Bool) -> some View {
        Button { move(SubtitleTiming.move(ms, steps)) } label: {
            Text(label)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(Palette.text.opacity(enabled ? 1 : 0.3))
                .padding(.horizontal, 18)
                .frame(minHeight: 44)
                .background(Palette.raised, in: Capsule())
                .contentShape(Capsule())
        }
        .disabled(!enabled)
    }
}
