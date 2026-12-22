// Liquid Glass on iOS 26 and later, and the system's blur before it.
import DenServices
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
