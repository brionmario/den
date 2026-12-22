import DenServices
import SwiftUI
import Perception

/// A profile's animal, drawn on a square of 100. The same shapes as `face` in Android's Profiles.kt and web/components/Avatar.tsx.
private struct Face {
    let context: CGContext
    let colors: AvatarColors

    private func cg(_ hex: UInt32) -> CGColor { UIColor(Color(hex: hex)).cgColor }
    private var dark: UInt32 { colors.dark }
    private var shade: UInt32 { colors.shade }

    private func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: UInt32? = nil) {
        context.setFillColor(cg(c ?? colors.fur))
        context.fillEllipse(in: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h))
    }
    private func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ c: UInt32? = nil) { oval(x, y, r * 2, r * 2, c) }
    private func round(_ box: CGRect, _ radius: CGFloat, _ c: UInt32) {
        context.setFillColor(cg(c))
        context.addPath(CGPath(roundedRect: box, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.fillPath()
    }
    private func bar(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: UInt32? = nil) {
        round(CGRect(x: x - w / 2, y: y, width: w, height: h), w / 2, c ?? colors.fur)
    }
    private func shape(_ c: UInt32, _ points: (CGFloat, CGFloat)...) {
        context.setFillColor(cg(c))
        context.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
        context.closePath()
        context.fillPath()
    }
    private func eyes(_ y: CGFloat, _ apart: CGFloat = 9) { dot(50 - apart, y, 3.5, dark); dot(50 + apart, y, 3.5, dark) }
    private func nose(_ y: CGFloat) { oval(50, y, 10, 7, dark) }
    private func ear(_ x: CGFloat, degrees: CGFloat) {
        context.saveGState()
        context.translateBy(x: x, y: 34)
        context.rotate(by: degrees * .pi / 180)
        context.translateBy(x: -x, y: -34)
        bar(x, 30, 15, 38, shade)
        context.restoreGState()
    }

    func draw(_ avatar: Avatar) {
        let fur = colors.fur
        switch avatar {
        case .bear: dot(32, 34, 12); dot(68, 34, 12); dot(50, 54, 27); eyes(52); nose(61)
        case .cat: shape(fur, (25, 24), (46, 40), (25, 58)); shape(fur, (75, 24), (54, 40), (75, 58)); oval(50, 55, 52, 46); eyes(53, 10); nose(62)
        case .hare: bar(38, 14, 13, 44); bar(62, 14, 13, 44); dot(50, 60, 22); eyes(59, 8); nose(68)
        case .dog: dot(50, 53, 25); ear(28, degrees: 14); ear(72, degrees: -14); eyes(50); oval(50, 61, 13, 9, dark)
        case .fox:
            shape(fur, (22, 22), (48, 38), (26, 56)); shape(fur, (78, 22), (52, 38), (74, 56))
            shape(fur, (24, 44), (76, 44), (50, 82)); oval(50, 45, 52, 26)
            eyes(49, 11); dot(50, 77, 5, dark)
        case .owl:
            shape(fur, (27, 22), (50, 36), (27, 50)); shape(fur, (73, 22), (50, 36), (73, 50)); oval(50, 54, 50, 54)
            dot(40, 48, 10, dark); dot(60, 48, 10, dark); dot(40, 48, 4); dot(60, 48, 4)
            shape(shade, (45, 59), (55, 59), (50, 68))
        case .panda:
            dot(31, 33, 11, dark); dot(69, 33, 11, dark); dot(50, 54, 27)
            oval(40, 52, 13, 16, dark); oval(60, 52, 13, 16, dark); dot(41, 51, 3); dot(59, 51, 3); nose(64)
        case .frog:
            dot(34, 35, 13); dot(66, 35, 13); oval(50, 57, 58, 44)
            dot(34, 35, 5.5, dark); dot(66, 35, 5.5, dark); round(CGRect(x: 34, y: 62, width: 32, height: 5), 2.5, dark)
        case .chick: bar(44, 18, 6, 16); bar(54, 16, 6, 18); dot(50, 55, 27); eyes(50, 12); shape(shade, (42, 57), (58, 57), (50, 68))
        case .mouse: dot(29, 35, 16); dot(71, 35, 16); dot(29, 35, 9, shade); dot(71, 35, 9, shade); oval(50, 58, 46, 44); eyes(55, 8); dot(50, 68, 4.5, dark)
        }
    }
}

/// The animal alone, for a tile or a disc in its colours.
struct AnimalFace: View {
    let avatar: Avatar

    var body: some View {
        Canvas { context, size in
            context.withCGContext { c in
                c.scaleBy(x: size.width / 100, y: size.height / 100)
                Face(context: c, colors: avatar.colors).draw(avatar)
            }
        }
        .accessibilityHidden(true)
    }
}

extension Avatar {
    var gradient: LinearGradient {
        LinearGradient(colors: [Color(hex: colors.top), Color(hex: colors.bottom)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// The animal on a disc, for a menu, which draws only pictures.
    @MainActor var menuIcon: Image {
        let box = CGRect(x: 0, y: 0, width: 26, height: 26)
        let picture = UIGraphicsImageRenderer(bounds: box).image { r in
            UIColor(Color(hex: colors.top)).setFill()
            r.cgContext.fillEllipse(in: box)
            r.cgContext.scaleBy(x: box.width / 100, y: box.height / 100)
            Face(context: r.cgContext, colors: colors).draw(self)
        }
        return Image(uiImage: picture.withRenderingMode(.alwaysOriginal))
    }
}

/// A profile's animal on a tile in the animal's own colours.
struct AvatarTile: View {
    let profile: Profile
    let size: CGFloat

    var body: some View {
        WithPerceptionTracking {
            AnimalFace(avatar: profile.avatar)
                .frame(width: size, height: size)
                .background(profile.avatar.gradient, in: RoundedRectangle(cornerRadius: size * 0.26))
        }
    }
}
