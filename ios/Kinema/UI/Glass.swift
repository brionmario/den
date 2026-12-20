// Liquid Glass on iOS 26 and later, and the system's blur before it.
import KinemaServices
import SwiftUI
import Perception

extension View {
    @ViewBuilder func glass<S: Shape>(_ shape: S, interactive: Bool = true) -> some View {
        if #available(iOS 26, *) {
            glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(.white.opacity(0.14), lineWidth: 1))
        }
    }
}

/// A glass capsule for a row of shortcuts.
struct GlassChip: ViewModifier {
    func body(content: Content) -> some View {
        WithPerceptionTracking {
            content
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Palette.text)
                .padding(.horizontal, 18)
                .frame(height: 40)
                .contentShape(Capsule())
                .glass(Capsule())
        }
    }
}

/// A profile's animal on a tile in that profile's own colours.
struct AvatarTile: View {
    let profile: Profile
    let size: CGFloat

    var body: some View {
        WithPerceptionTracking {
            let c = profile.theme.colors
            Image(systemName: profile.avatar.symbol)
                .font(.system(size: size * 0.46, weight: .semibold))
                .foregroundStyle(Color(hex: c.accent))
                .frame(width: size, height: size)
                .background(
                    LinearGradient(colors: [Color(hex: c.mid), Color(hex: c.wall)], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: size * 0.26)
                )
                .accessibilityHidden(true)
        }
    }
}
