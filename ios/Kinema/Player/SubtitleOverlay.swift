import AetherEngine
import KinemaServices
import SwiftUI
import Perception

/**
 * Draws the subtitles in the chosen style, ignoring the file's own fonts and
 * sizes so every video looks the same (italics and colours stay). `lift` raises
 * them above whatever sits along the bottom, such as the controls.
 */
struct SubtitleOverlay: View {
    let cues: [SubtitleCue]
    let time: Double
    let style: SubtitleStyle
    let size: SubtitleSize
    var lift: CGFloat = 0

    var body: some View {
        WithPerceptionTracking {
            GeometryReader { geo in
                WithPerceptionTracking {
                    let showing = cues.filter { $0.startTime <= time && time < $0.endTime }
                    let base = max(18, min(geo.size.width, geo.size.height * 16 / 9) * 0.032) * size.scale
                    ZStack {
                        ForEach(showing) { cue in
                            WithPerceptionTracking {
                                switch cue.body {
                                case .image(let image):
                                    picture(image, in: geo.size)
                                case .text(let text):
                                    line(Text(text), base: base, placement: cue.placement, in: geo.size)
                                case .richText(let runs):
                                    line(runs.reduce(Text("")) { $0 + styled($1) }, base: base, placement: cue.placement, in: geo.size)
                                }
                            }
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                }
            }
            .allowsHitTesting(false)
            .animation(.easeOut(duration: 0.2), value: lift)
        }
    }

    private func styled(_ run: SubtitleTextRun) -> Text {
        var t = Text(run.text)
        if run.isItalic { t = t.italic() }
        if run.isUnderlined { t = t.underline() }
        if run.isStruckThrough { t = t.strikethrough() }
        if let c = run.color, !(c.r == 255 && c.g == 255 && c.b == 255) {
            t = t.foregroundColor(Color(red: Double(c.r) / 255, green: Double(c.g) / 255, blue: Double(c.b) / 255))
        }
        return t
    }

    @ViewBuilder
    private func line(_ text: Text, base: CGFloat, placement: SubtitleTextPlacement?, in size: CGSize) -> some View {
        let top = placement?.alignment.map { $0 >= 7 } ?? false
        let styledText = text
            .font(.system(size: base, weight: style == .shadow ? .bold : .medium))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .lineSpacing(base * 0.08)
        VStack {
            if !top { Spacer(minLength: 0) }
            Group {
                switch style {
                case .shadow:
                    styledText
                        .shadow(color: .black.opacity(0.85), radius: 2, x: 0, y: 1)
                        .shadow(color: .black.opacity(0.6), radius: 6)
                case .box:
                    styledText
                        .padding(.horizontal, base * 0.35)
                        .padding(.vertical, base * 0.12)
                        .background(Color.black, in: RoundedRectangle(cornerRadius: 3))
                }
            }
            .frame(maxWidth: size.width * 0.86)
            if top { Spacer(minLength: 0) }
        }
        .padding(.bottom, top ? 0 : max(lift, size.height * 0.06))
        .padding(.top, top ? size.height * 0.06 : 0)
        .frame(width: size.width, height: size.height)
    }

    /// A picture subtitle (PGS, VobSub) where the disc put it, scaled with the frame.
    private func picture(_ image: SubtitleImage, in size: CGSize) -> some View {
        let canvas = image.canvasSize.width > 0 ? image.canvasSize : size
        let scale = min(size.width / canvas.width, size.height / canvas.height)
        let offsetX = (size.width - canvas.width * scale) / 2
        let offsetY = (size.height - canvas.height * scale) / 2
        let rect = CGRect(
            x: offsetX + image.position.minX * scale,
            y: offsetY + image.position.minY * scale - (lift > 0 ? lift * 0.5 : 0),
            width: image.position.width * scale,
            height: image.position.height * scale
        )
        return Image(decorative: image.cgImage, scale: 1)
            .resizable()
            .frame(width: rect.width, height: rect.height)
            .position(x: rect.midX, y: rect.midY)
    }
}
