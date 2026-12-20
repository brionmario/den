import KinemaCore
import KinemaServices
import SwiftUI
import Perception

typealias Category = KinemaCore.Category

/// What a poster shows about watching it: a bar for how far, a corner badge, and the line under the name.
struct PosterInfo: Equatable {
    var progress: Double? = nil
    var badge: String? = nil
    var caption: String? = nil
    var highlight = false
}

/// Poster widths: a regular iPad row fits about six, a compact one (Slide Over, split view) about three.
@MainActor
enum PosterSize {
    /// The columns of a page of posters, and each one's width: three across a phone held upright, else as many as fit.
    static func grid(_ horizontal: UserInterfaceSizeClass?, page: CGFloat) -> (columns: [GridItem], poster: CGFloat) {
        let inner = page - 2 * Spacing.page
        guard horizontal == .compact, inner > 240 else {
            let w = width(horizontal)
            return ([GridItem(.adaptive(minimum: w, maximum: w + 24), spacing: Spacing.cards, alignment: .top)], w)
        }
        let count = max(3, Int((inner + Spacing.cards) / (140 + Spacing.cards)))
        let w = ((inner - CGFloat(count - 1) * Spacing.cards) / CGFloat(count)).rounded(.down)
        return (Array(repeating: GridItem(.fixed(w), spacing: Spacing.cards, alignment: .top), count: count), w)
    }

    static func width(_ horizontal: UserInterfaceSizeClass?) -> CGFloat { horizontal == .compact ? 118 : 150 }
}

/**
 * A 2:3 poster card; the title shows when there is no poster. The line under
 * the name is `info.caption` when there is one, else the year and the score
 * the list gave ("2019 · IMDb 8.5").
 */
struct PosterCard: View {
    let title: TitleRef
    var info = PosterInfo()
    var width: CGFloat = 150
    /// The name and a line under the poster. Rows go without, so more fits on the screen.
    var words = true

    var body: some View {
        WithPerceptionTracking {
            let outOn = Release.notOutYet(title, Release.today()) ? (Release.shortDay(title.released) ?? title.year.map { String($0.prefix(4)) }) : nil
            let fresh = outOn == nil && info.badge == nil && Self.isFresh(title.released)
            let badge = info.badge ?? outOn ?? (fresh ? "New" : nil)
            let highlight = info.highlight || fresh
            let dateBadge = info.badge == nil && outOn != nil
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .topLeading) {
                    Palette.surfaceHigh
                    Text(title.name)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Palette.muted)
                        .multilineTextAlignment(.center)
                        .lineLimit(4)
                        .padding(8)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if let poster = title.poster, let url = URL(string: poster) {
                        RemoteImage(url: url, points: width * 1.5)
                    }
                    if let badge {
                        Text(badge)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(highlight ? Palette.onAccent : dateBadge ? Palette.accent : Palette.text)
                            .lineLimit(1)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(highlight ? Palette.accent : Palette.background.opacity(0.85), in: RoundedRectangle(cornerRadius: 5))
                            .padding(6)
                    }
                    if let progress = info.progress, progress > 0 {
                        VStack {
                            Spacer()
                            GeometryReader { geo in
                                WithPerceptionTracking {
                                    ZStack(alignment: .leading) {
                                        Palette.background.opacity(0.75)
                                        Palette.accent.frame(width: geo.size.width * min(max(progress, 0), 1))
                                    }
                                }
                            }
                            .frame(height: 4)
                        }
                    }
                }
                .frame(width: width, height: width * 1.5)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .contentShape(RoundedRectangle(cornerRadius: 10))

                if words {
                    Text(title.name)
                        .font(.subheadline)
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)
                    Text(info.caption ?? outOn.map { comingCaption(title, $0) } ?? [title.year, title.score?.label].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                }
            }
            .frame(width: width, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([title.name, badge, info.caption].compactMap { $0 }.joined(separator: ", "))
        }
    }

    /// Out in the last two weeks. The day is worked out once, as many posters ask.
    private static let freshSince = String(Date(timeIntervalSinceNow: -14 * 86_400).ISO8601Format().prefix(10))
    private static func isFresh(_ released: String?) -> Bool {
        guard let day = released?.prefix(10), day.count == 10 else { return false }
        return day >= freshSince
    }

    /// "In cinemas 18 Dec" for a film, "Starts 18 Dec" for a show, "Coming 2027" with only a year.
    private func comingCaption(_ title: TitleRef, _ on: String) -> String {
        if on.count == 4 { return "Coming \(on)" }
        return title.kind == .movie ? "In cinemas \(on)" : "Starts \(on)"
    }
}

/// A poster you can tap, with an optional menu on long press, that warms its title when it appears.
struct PosterButton<Menu: View>: View {
    let title: TitleRef
    var info = PosterInfo()
    var width: CGFloat
    var words = true
    let open: (TitleRef) -> Void
    @ViewBuilder var menu: () -> Menu

    @Environment(AppModel.self) private var app

    var body: some View {
        WithPerceptionTracking {
            Button { open(title) } label: {
                PosterCard(title: title, info: info, width: width, words: words)
            }
            .buttonStyle(PressStyle())
            .contextMenu { menu() }
            // A poster that stays on screen a moment starts loading its title; scrolling past cancels it.
            .task(id: title.id) {
                try? await sleep(seconds: 0.7)
                guard !Task.isCancelled else { return }
                app.prefetch(title)
            }
        }
    }
}

extension PosterButton where Menu == EmptyView {
    init(title: TitleRef, info: PosterInfo = PosterInfo(), width: CGFloat, open: @escaping (TitleRef) -> Void) {
        self.init(title: title, info: info, width: width, open: open, menu: { EmptyView() })
    }
}

/// Shrinks a little while pressed, as cards do on iPad.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// A titled row of posters that scrolls sideways.
struct Shelf<Menu: View>: View {
    let title: String
    let items: [TitleRef]
    let open: (TitleRef) -> Void
    var info: (TitleRef) -> PosterInfo = { _ in PosterInfo() }
    var more: (() -> Void)? = nil
    @ViewBuilder var menu: (TitleRef) -> Menu

    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        WithPerceptionTracking {
            VStack(alignment: .leading, spacing: 10) {
                ShelfTitle(title, more: more)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: Spacing.cards) {
                        ForEach(items, id: \.id) { item in
                            WithPerceptionTracking {
                                PosterButton(title: item, info: info(item), width: PosterSize.width(sizeClass), words: false, open: open) { menu(item) }
                            }
                        }
                    }
                    .padding(.horizontal, Spacing.page)
                }
                .compatScrollClipDisabled()
            }
        }
    }
}

extension Shelf where Menu == EmptyView {
    init(title: String, items: [TitleRef], open: @escaping (TitleRef) -> Void, info: @escaping (TitleRef) -> PosterInfo = { _ in PosterInfo() }, more: (() -> Void)? = nil) {
        self.init(title: title, items: items, open: open, info: info, more: more, menu: { _ in EmptyView() })
    }
}

/// A grid of posters that fills the width, for category pages, search results and the watchlist.
struct PosterGrid<Footer: View>: View {
    let items: [TitleRef]
    let open: (TitleRef) -> Void
    var info: (TitleRef) -> PosterInfo = { _ in PosterInfo() }
    var onAppearLast: (() -> Void)? = nil
    @ViewBuilder var footer: () -> Footer

    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var page: CGFloat = 0

    var body: some View {
        WithPerceptionTracking {
            let (columns, width) = PosterSize.grid(sizeClass, page: page)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 22) {
                ForEach(items, id: \.id) { item in
                    WithPerceptionTracking {
                        PosterButton(title: item, info: info(item), width: width, open: open)
                            .onAppear { if item.id == items.last?.id { onAppearLast?() } }
                    }
                }
            }
            .padding(.horizontal, Spacing.page)
            .frame(maxWidth: .infinity, alignment: .leading)
            .compatOnGeometryChange({ $0.size.width }) { page = $0 }
            footer()
        }
    }
}

extension PosterGrid where Footer == EmptyView {
    init(items: [TitleRef], open: @escaping (TitleRef) -> Void, info: @escaping (TitleRef) -> PosterInfo = { _ in PosterInfo() }, onAppearLast: (() -> Void)? = nil) {
        self.init(items: items, open: open, info: info, onAppearLast: onAppearLast, footer: { EmptyView() })
    }
}

/// A page-sized message: a title, a line of help, and at most one button.
struct Message: View {
    let title: String
    var body_: String? = nil
    var action: String? = nil
    var onAction: (() -> Void)? = nil

    init(_ title: String, body: String? = nil, action: String? = nil, onAction: (() -> Void)? = nil) {
        self.title = title
        self.body_ = body
        self.action = action
        self.onAction = onAction
    }

    var body: some View {
        WithPerceptionTracking {
            VStack(spacing: 12) {
                Text(title).font(.title2.weight(.semibold)).foregroundStyle(Palette.text)
                if let body_ {
                    Text(body_).font(.body).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
                }
                if let action, let onAction {
                    Button(action, action: onAction).buttonStyle(.borderedProminent).tint(Palette.accent).foregroundStyle(Palette.onAccent)
                }
            }
            .frame(maxWidth: 520)
            .padding(40)
            .frame(maxWidth: .infinity)
        }
    }
}

struct Loading: View {
    var label = "Loading…"
    var body: some View {
        WithPerceptionTracking {
            HStack(spacing: 10) {
                ProgressView().tint(Palette.muted)
                Text(label).foregroundStyle(Palette.muted)
            }
            .frame(maxWidth: .infinity)
            .padding(40)
        }
    }
}

/// "4.2 GB" or "850 MB".
func formatSize(_ bytes: Int?) -> String? {
    guard let bytes, bytes > 0 else { return nil }
    let gb = Double(bytes) / 1e9
    return gb >= 1 ? String(format: "%.1f GB", gb) : String(format: "%.0f MB", Double(bytes) / 1e6)
}
