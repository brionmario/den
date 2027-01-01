// Rows with more to them than posters: what is half watched, and a numbered top ten.
import CoreText
import DenCore
import DenServices
import SwiftUI
import Perception

/// Continue watching: a tap plays at once; the two buttons under each poster open its page and its menu.
struct ContinueShelf: View {
    let items: [TitleRef]

    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var removing: TitleRef?

    var body: some View {
        WithPerceptionTracking {
            let library = app.library.state
            if !items.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    ShelfTitle("Continue watching")
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: Spacing.cards) {
                            ForEach(items, id: \.id) { item in
                                WithPerceptionTracking {
                                    ContinueCard(title: item, info: resumeInfo(library, item), width: PosterSize.width(sizeClass)) { removing = item }
                                }
                            }
                        }
                        .padding(.horizontal, Spacing.page)
                    }
                    .compatScrollClipDisabled()
                }
                .confirmationDialog(
                    removing.map { "Remove \($0.name)?" } ?? "",
                    isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                    titleVisibility: .visible,
                    presenting: removing
                ) { title in
                    Button("Remove", role: .destructive) { app.library.hideFromContinue(title.id) }
                    Button("Keep it", role: .cancel) {}
                } message: { _ in
                    Text("It leaves Continue watching but keeps its place and watched episodes. Playing it brings it back.")
                }
            }
        }
    }
}

private struct ContinueCard: View {
    let title: TitleRef
    let info: PosterInfo
    let width: CGFloat
    let remove: () -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        WithPerceptionTracking {
            let shape = CardShape()
            VStack(spacing: 0) {
                Button { app.playTitle(title) } label: {
                    ZStack(alignment: .bottom) {
                        PosterArt(title: title, width: width)
                        Image(systemName: "play.fill").font(.system(size: 19)).foregroundStyle(.white).offset(x: 1)
                            .frame(width: 50, height: 50).glass(Circle(), interactive: false)
                            .frame(maxHeight: .infinity)
                        if let badge = info.badge {
                            Text(badge).font(.caption2.weight(.semibold)).foregroundStyle(.white)
                                .padding(.horizontal, 7).padding(.vertical, 3).background(.black.opacity(0.65), in: Capsule())
                                .padding(.bottom, 8)
                        }
                    }
                    .frame(width: width, height: width * 1.5)
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(["Play \(title.name)", info.badge, info.caption].compactMap { $0 }.joined(separator: ", "))
                ProgressLine(fraction: info.progress ?? 0, square: true)
                HStack(spacing: 0) {
                    Button { app.openTitle(title) } label: { Image(systemName: "info.circle").frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle()) }
                        .buttonStyle(PressStyle())
                        .accessibilityLabel("About \(title.name)")
                    Rectangle().fill(Palette.text.opacity(0.2)).frame(width: 1, height: 22)
                    Menu {
                        Button { app.open(.resume(title)) } label: { Label("Play from beginning and more", systemImage: "arrow.counterclockwise") }
                        WatchlistMenu(title: title)
                        Button(role: .destructive, action: remove) { Label("Remove from Continue watching", systemImage: "xmark.circle") }
                    } label: { UprightDots().frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle()) }
                        .plainMenu()
                        .accessibilityLabel("More for \(title.name)")
                }
                .font(.system(size: 20, weight: .medium)).foregroundStyle(Palette.text)
            }
            .frame(width: width)
            .background(Palette.surface)
            .clipShape(shape)
        }
    }
}

/// Three dots, one above the other. SF Symbols only has them in a line.
private struct UprightDots: View {
    var body: some View {
        VStack(spacing: 3.5) {
            ForEach(0..<3, id: \.self) { _ in Circle().frame(width: 4, height: 4) }
        }
    }
}

/// A title's poster, or its name on a tile without one.
struct PosterArt: View {
    let title: TitleRef
    let width: CGFloat

    var body: some View {
        WithPerceptionTracking {
            // The name sits at the top, clear of a play button in the middle.
            ZStack(alignment: .top) {
                Palette.surfaceHigh
                Text(title.name).font(.footnote.weight(.medium)).foregroundStyle(Palette.muted)
                    .multilineTextAlignment(.center).lineLimit(3).padding(.horizontal, 8).padding(.top, 14)
                if let url = title.poster.flatMap(URL.init(string:)) { RemoteImage(url: url, points: width * 1.5) }
            }
            .frame(width: width, height: width * 1.5)
            .clipped()
        }
    }
}

struct ShelfTitle: View {
    let text: String
    var more: (() -> Void)?

    init(_ text: String, more: (() -> Void)? = nil) {
        self.text = text
        self.more = more
    }

    var body: some View {
        WithPerceptionTracking {
            HStack(alignment: .firstTextBaseline) {
                Text(text).font(.title3.weight(.semibold)).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
                Spacer()
                if let more { Button("See all", action: more).font(.subheadline).tint(Palette.accent) }
            }
            .padding(.horizontal, Spacing.page)
        }
    }
}

/// The first ten of a list, each beside its place in it.
struct TopTenShelf: View {
    let title: String
    let items: [TitleRef]

    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        WithPerceptionTracking {
            let width = PosterSize.width(sizeClass)
            VStack(alignment: .leading, spacing: 10) {
                ShelfTitle(title)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 18) {
                        ForEach(Array(items.prefix(10).enumerated()), id: \.element.id) { i, item in
                            WithPerceptionTracking {
                                Button { app.openTitle(item) } label: {
                                    HStack(alignment: .bottom, spacing: 0) {
                                        NumeralMark(value: i + 1)
                                            .frame(width: width * (i == 9 ? 0.98 : 0.6), height: width * 1.02)
                                            .padding(.bottom, 4)
                                        PosterArt(title: item, width: width)
                                            .clipShape(RoundedRectangle(cornerRadius: 10))
                                            .padding(.leading, -width * 0.07)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(PressStyle())
                                .contextMenu { WatchlistMenu(title: item) }
                                .accessibilityLabel("Number \(i + 1), \(item.name)")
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

/// The Continue card's outline: rounder at the bottom. One radius on iPadOS 15.
private struct CardShape: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        if #available(iOS 16, *) {
            return UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 14, bottomTrailingRadius: 14, topTrailingRadius: 10).path(in: rect)
        }
        return RoundedRectangle(cornerRadius: 12, style: .continuous).path(in: rect)
    }
}

/// A rank's number: filled with the page's colour and outlined in the accent.
private struct NumeralMark: View {
    let value: Int

    var body: some View {
        WithPerceptionTracking {
            ZStack {
                Numeral(value: value).fill(Palette.background)
                Numeral(value: value).stroke(Palette.accent.opacity(0.85), style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))
            }
        }
    }
}

/// A number's outline, scaled to the height and set against the trailing edge.
private struct Numeral: Shape {
    let value: Int

    nonisolated func path(in rect: CGRect) -> Path {
        let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, 200, nil) ?? CTFontCreateWithName("Helvetica-Bold" as CFString, 200, nil)
        let digits = Array(String(value).utf16)
        var glyphs = [CGGlyph](repeating: 0, count: digits.count)
        CTFontGetGlyphsForCharacters(font, digits, &glyphs, digits.count)
        let whole = CGMutablePath()
        var x: CGFloat = 0
        for var glyph in glyphs {
            if let outline = CTFontCreatePathForGlyph(font, glyph, nil) { whole.addPath(outline, transform: CGAffineTransform(translationX: x, y: 0)) }
            x += CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, nil, 1) * 0.9
        }
        let box = whole.boundingBoxOfPath
        guard box.height > 0, box.width > 0 else { return Path() }
        let scale = min(rect.height / box.height, rect.width / box.width)
        let at = CGAffineTransform(translationX: rect.maxX - box.maxX * scale, y: rect.maxY + box.minY * scale).scaledBy(x: scale, y: -scale)
        // Joined up, so a digit drawn from crossing strokes has one clean edge.
        if #available(iOS 16, *) {
            return Path(whole.normalized()).applying(at)
        }
        return Path(whole).applying(at)
    }
}

/// Titles down the page: a wide picture, the name, and a button that plays it, or keeps it when nothing here can play it.
struct TitleRows: View {
    let title: String
    let items: [TitleRef]
    /// Told when one is opened, such as to keep the search that found it.
    var opened: () -> Void = {}
    @Environment(AppModel.self) private var app

    var body: some View {
        WithPerceptionTracking {
            VStack(alignment: .leading, spacing: 12) {
                ShelfTitle(title)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 330), spacing: 28)], spacing: 12) {
                    ForEach(items, id: \.id) { item in
                        WithPerceptionTracking {
                            HStack(spacing: 14) {
                                Button { opened(); app.openTitle(item) } label: {
                                    HStack(spacing: 14) {
                                        Palette.surfaceHigh
                                            .overlay {
                                                if let url = (Artwork.backdrop(item) ?? item.poster).flatMap(URL.init(string:)) { RemoteImage(url: url, points: 140) }
                                            }
                                            .frame(width: 138, height: 78)
                                            .clipShape(RoundedRectangle(cornerRadius: 10))
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(item.name).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).lineLimit(2).multilineTextAlignment(.leading)
                                            Text([item.year.map { String($0.prefix(4)) }, item.kind == .movie ? "Movie" : "Show"].compactMap { $0 }.joined(separator: " · "))
                                                .font(.caption).foregroundStyle(Palette.muted)
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(PressStyle())
                                .contextMenu { WatchlistMenu(title: item) }
                                let plays = app.debridConnected || app.folder.title(item.id) != nil
                                let saved = app.library.state.titles.contains { $0.title.id == item.id }
                                Button { if plays { app.playTitle(item) } else { app.library.toggle(item) } } label: {
                                    Image(systemName: plays ? "play.fill" : saved ? "checkmark" : "plus")
                                        .font(.system(size: plays ? 14 : 16, weight: .semibold)).foregroundStyle(Palette.text)
                                        .frame(width: 44, height: 44).contentShape(Circle()).glass(Circle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(plays ? "Play \(item.name)" : saved ? "Remove \(item.name) from Watchlist" : "Add \(item.name) to Watchlist")
                            }
                        }
                    }
                }
                .padding(.horizontal, Spacing.page)
            }
        }
    }
}
