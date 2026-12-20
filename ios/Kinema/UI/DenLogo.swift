import KinemaServices
import SwiftUI
import Perception

/// The word "den" over a half-watched bar, in the theme's colours or in `colors`.
struct DenLogo: View {
    var width: CGFloat
    var colors: ThemeColors?

    var body: some View {
        WithPerceptionTracking {
            let c = colors ?? Palette.current.colors
            // The same proportions as docs/brand/icon.svg, whose logo is 166 wide and 114 high.
            let unit = width / 166
            Image("Mark")
                .resizable()
                .foregroundStyle(Color(hex: c.text))
                .overlay(alignment: .bottomLeading) {
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color(hex: c.wall))
                        Capsule().fill(Color(hex: c.mid)).frame(width: 103 * unit)
                    }
                    .frame(height: 14 * unit)
                }
                .frame(width: width, height: 114 * unit)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("The Den")
        }
    }
}

/// The logo on a small rounded tile, as at the top of Settings.
struct DenTile: View {
    var body: some View {
        WithPerceptionTracking {
            DenLogo(width: 38)
                .frame(width: 56, height: 56)
                .background(Palette.background, in: RoundedRectangle(cornerRadius: 14))
                .accessibilityHidden(true)
        }
    }
}
