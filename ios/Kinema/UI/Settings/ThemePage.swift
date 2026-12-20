// Settings › Theme: every theme as a small picture of the app. A tap changes the whole app at once.
import KinemaServices
import SwiftUI
import Perception

struct ThemePage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        WithPerceptionTracking {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 240), spacing: Spacing.cards)], spacing: 20) {
                    ForEach(AppTheme.allCases, id: \.self) { theme in
                        WithPerceptionTracking {
                            ThemeCard(theme: theme, selected: theme == app.theme) {
                                withAnimation(.easeInOut(duration: 0.25)) { app.theme = theme }
                            }
                        }
                    }
                }
                .padding(20)
            }
            .background(Palette.background)
            .navigationTitle("Theme")
            .navigationBarTitleDisplayMode(.inline)
            .compatSelectionFeedback(trigger: app.theme)
        }
    }
}

private struct ThemeCard: View {
    let theme: AppTheme
    let selected: Bool
    let action: () -> Void

    var body: some View {
        WithPerceptionTracking {
            Button(action: action) {
                VStack(alignment: .leading, spacing: 10) {
                    preview
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(selected ? Palette.accent : Palette.outline, lineWidth: selected ? 3 : 1))
                    HStack(alignment: .top, spacing: 6) {
                        TwoLines(theme.label, theme.help).foregroundStyle(Palette.text).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.accent) }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(theme.label). \(theme.help)")
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        }
    }

    /// The logo, a Play button and a row of posters, in the theme's own colours.
    private var preview: some View {
        let c = theme.colors
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                DenLogo(width: 58, colors: c)
                Spacer(minLength: 8)
                Image(systemName: "play.fill").font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color(hex: c.onAccent))
                    .frame(width: 42, height: 26)
                    .background(Color(hex: c.accent), in: Capsule())
            }
            HStack(spacing: 7) {
                ForEach([c.wall, c.mid, ThemeColors.mix(c.mid, c.accent, 0.5)], id: \.self) { hex in
                    WithPerceptionTracking {
                        RoundedRectangle(cornerRadius: 6).fill(Color(hex: hex)).frame(height: 46)
                    }
                }
            }
        }
        .padding(14)
        .background(Color(hex: c.background))
    }
}
