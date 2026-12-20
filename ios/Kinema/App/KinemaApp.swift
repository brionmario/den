import Perception
import SwiftUI
import UIKit

@main
struct KinemaApp: App {
    @State private var app = AppModel()

    init() {
        // iPadOS 15 can't hide a form's own background from SwiftUI (scrollContentBackground is
        // iOS 16), so Settings would sit on the system's grey instead of the theme.
        if #unavailable(iOS 16) {
            UITableView.appearance().backgroundColor = .clear
        }
    }

    var body: some Scene {
        WindowGroup {
            // Tracked, so a new theme retints the app on iPadOS 15 and 16 too.
            WithPerceptionTracking {
                RootView()
                    .environment(app)
                    .preferredColorScheme(.dark)
                    .tint(Palette.accent)
            }
        }
    }
}
