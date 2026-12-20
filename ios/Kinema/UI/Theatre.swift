// The big-picture pieces: the featured banner on Home, wide cards, and a title's own lettering.
import KinemaCore
import KinemaServices
import SwiftUI
import Perception

/// The title as drawn on its poster, or its name in bold when there is no such picture.
struct TitleLogo: View {
    let title: TitleRef
    var waiting = false
    var size: CGSize
    var font: Font = .largeTitle.weight(.bold)
    var alignment: Alignment = .bottomLeading

    @Environment(\.displayScale) private var scale
    @State private var image: UIImage?
    @State private var missing = false

    var body: some View {
        WithPerceptionTracking {
            ZStack(alignment: alignment) {
                if let image {
                    Image(uiImage: image).resizable().scaledToFit()
                } else if missing {
                    Text(title.name).font(font).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.7)
                        .multilineTextAlignment(.leading)
                }
            }
            .shadow(color: .black.opacity(0.5), radius: 8)
            .frame(maxWidth: size.width, maxHeight: size.height, alignment: alignment)
            .frame(height: size.height, alignment: alignment)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title.name)
            .accessibilityAddTraits(.isHeader)
            .task(id: "\(title.id)|\(waiting)") {
                image = nil
                missing = false
                guard !waiting else { return }
                guard let url = Artwork.logo(title).flatMap(URL.init(string:)) else { missing = true; return }
                let loaded = await ImagePipeline.shared.image(url, pixels: max(size.width, size.height) * scale)
                guard !Task.isCancelled else { return }
                image = loaded
                missing = loaded == nil
            }
        }
    }
}

/// The one main action on a page, in the theme's accent: light in every theme, so it reads over any picture.
struct PlayPill: View {
    let label: String
    /// As wide as its place allows, beside another like it.
    var wide = false
    let action: () -> Void

    var body: some View {
        WithPerceptionTracking {
            Button(action: action) {
                Label(label, systemImage: "play.fill")
                    .font(.headline)
                    .lineLimit(1)
                    .padding(.horizontal, wide ? 8 : 26)
                    .frame(maxWidth: wide ? .infinity : nil)
                    .frame(height: 48)
                    .foregroundStyle(Palette.onAccent)
                    .background(Palette.accent, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(PressStyle())
        }
    }
}

/// The action beside Play, in glass.
struct GlassPill: View {
    let label: String
    let icon: String
    var wide = false
    let action: () -> Void

    var body: some View {
        WithPerceptionTracking {
            Button(action: action) {
                Label(label, systemImage: icon)
                    .font(.headline).lineLimit(1).foregroundStyle(.white)
                    .padding(.horizontal, wide ? 8 : 24)
                    .frame(maxWidth: wide ? .infinity : nil).frame(height: 48)
                    .contentShape(Capsule())
                    .glass(Capsule())
            }
            .buttonStyle(PressStyle())
        }
    }
}

/// A few titles in turn at the top of Home, each a card set in from the screen's edges. Swipe for
/// the next; left alone, it moves on by itself. `shown` is the one in view, for the page's colour.
struct FeaturedBanner: View {
    let items: [TitleRef]
    let height: CGFloat
    @Binding var shown: String?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.scenePhase) private var scenePhase

    private var index: Int { items.firstIndex { $0.id == shown } ?? 0 }

    var body: some View {
        WithPerceptionTracking {
            VStack(spacing: 14) {
                cards
                    .frame(height: height)
                if items.count > 1 { dots }
            }
            .task(id: "\(index)|\(scenePhase == .active)") {
                guard items.count > 1, scenePhase == .active, !reduceMotion, !voiceOver else { return }
                try? await sleep(seconds: 9)
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.55)) { shown = items[(index + 1) % items.count].id }
            }
        }
    }

    @ViewBuilder private var cards: some View {
        if #available(iOS 17, *) {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(items, id: \.id) { item in
                        WithPerceptionTracking {
                            FeaturedCard(listed: item, height: height)
                                .containerRelativeFrame(.horizontal)
                                .id(item.id)
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, Spacing.page - 4, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
            .scrollPosition(id: $shown)
            .scrollClipDisabled()
        } else {
            // iPadOS 15 and 16: the system's paging, one card a page.
            TabView(selection: Binding(get: { shown ?? items.first?.id }, set: { shown = $0 })) {
                ForEach(items, id: \.id) { item in
                    WithPerceptionTracking {
                        FeaturedCard(listed: item, height: height)
                            .padding(.horizontal, Spacing.page - 4)
                    }
                    .tag(Optional(item.id))
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
    }

    private var dots: some View {
        HStack(spacing: 7) {
            ForEach(Array(items.enumerated()), id: \.element.id) { i, _ in
                WithPerceptionTracking {
                    Capsule().fill(Palette.text.opacity(i == index ? 0.9 : 0.3)).frame(width: i == index ? 18 : 6, height: 6)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.easeOut(duration: 0.25), value: index)
        .accessibilityHidden(true)
    }
}

private struct FeaturedCard: View {
    let listed: TitleRef
    let height: CGFloat

    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var detail: TitleDetail?
    @State private var loaded = false

    /// TMDB's lists don't give the IMDb ID that progress and the logo go by; its detail does.
    private var title: TitleRef { detail?.ref ?? listed }

    var body: some View {
        WithPerceptionTracking {
            let compact = sizeClass == .compact
            let short = height < 300
            let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)
            ZStack(alignment: compact ? .bottom : .bottomLeading) {
                Palette.surface
                    .overlay { if let link = (detail?.background ?? Artwork.backdrop(title)).flatMap(URL.init(string:)) { RemoteImage(url: link, points: 1280) } }
                    .overlay {
                        LinearGradient(stops: [.init(color: .clear, location: 0.35), .init(color: .black.opacity(0.55), location: 0.68), .init(color: .black.opacity(0.88), location: 1)],
                                       startPoint: .top, endPoint: .bottom)
                    }
                    .overlay {
                        // On a wide card the words run down the left, over any part of the picture.
                        if !compact { LinearGradient(colors: [.black.opacity(0.75), .clear], startPoint: .leading, endPoint: UnitPoint(x: 0.62, y: 0.5)) }
                    }
                    .clipped()
                    .contentShape(Rectangle())
                    .onTapGesture { app.openTitle(title) }
                    .accessibilityHidden(true)
                words(compact)
                    .padding(compact ? 18 : short ? 22 : 32)
            }
            .frame(height: height)
            .clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(0.16), lineWidth: 1))
            .contextMenu { WatchlistMenu(title: title) }
            .task(id: listed.id) {
                detail = FolderLibrary.isUnmatched(listed) ? app.folder.detail(listed) : try? await app.catalog.detail(listed)
                if !Task.isCancelled { loaded = true }
            }
        }
    }

    private func words(_ compact: Bool) -> some View {
        let saved = app.library.state.titles.contains { $0.title.id == title.id }
        let resume = app.library.state.resumePoint(title.id)
        return VStack(alignment: compact ? .center : .leading, spacing: 12) {
            // Held back until the title is known, so its plain name doesn't flash before the logo.
            TitleLogo(title: title, waiting: title.imdbId == nil && !loaded, size: compact ? CGSize(width: 250, height: 92) : CGSize(width: 420, height: height < 300 ? 84 : 130),
                      font: .system(size: compact ? 32 : 48, weight: .bold), alignment: compact ? .bottom : .bottomLeading)
            Text(([title.kind == .series ? "Show" : "Movie"] + (detail?.genres.prefix(2) ?? [])).joined(separator: " • "))
                .font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.9)).lineLimit(1)
            if !compact, height >= 300 {
                // Two lines kept, so nothing moves when the story arrives.
                Text(detail?.description ?? " ").font(.subheadline).foregroundStyle(.white.opacity(0.8))
                    .compatTwoLines().frame(maxWidth: 480, alignment: .leading)
            }
            HStack(spacing: Spacing.buttons) {
                PlayPill(label: resume == nil ? "Play" : "Resume", wide: compact) { app.playTitle(title, detail: detail) }
                GlassPill(label: "Watchlist", icon: saved ? "checkmark" : "plus", wide: compact) { app.library.toggle(title) }
                    .accessibilityLabel(saved ? "Remove from Watchlist" : "Add to Watchlist")
            }
            .padding(.top, 2)
        }
    }
}

/// The page's top, washed with the colour of the picture in view.
struct ArtWash: View {
    let title: TitleRef?
    @State private var tint: Color?

    var body: some View {
        WithPerceptionTracking {
            LinearGradient(colors: [tint ?? Palette.track.opacity(0.55), Palette.background], startPoint: .top, endPoint: .bottom)
                .frame(height: 640)
                // Goes on above the page's first line, behind the bar and when the page is pulled down.
                .background(alignment: .top) { (tint ?? Palette.track.opacity(0.55)).frame(height: 600).offset(y: -600) }
                // And past the sides, under the camera on a phone held sideways.
                .padding(.horizontal, -120)
                .animation(.easeInOut(duration: 0.6), value: tint)
                .accessibilityHidden(true)
                .task(id: title?.id) {
                    guard let url = title.flatMap({ Artwork.backdrop($0) ?? $0.poster }).flatMap(URL.init(string:)),
                          let image = await ImagePipeline.shared.image(url, pixels: 320), !Task.isCancelled else { return }
                    tint = image.wash
                }
        }
    }
}

private extension UIImage {
    /// The picture's average colour, kept dark enough for white words on it.
    var wash: Color? {
        guard let cgImage else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0
        UIColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[2]) / 255, alpha: 1).getHue(&h, saturation: &s, brightness: &b, alpha: nil)
        return Color(hue: h, saturation: min(s * 1.5, 0.75), brightness: min(max(b, 0.22), 0.36))
    }
}

/// A picture that fills its frame and fades into the page at the bottom and the left, where words go.
struct Backdrop: View {
    let url: String?

    var body: some View {
        WithPerceptionTracking {
            Palette.background
                .overlay { if let url, let link = URL(string: url) { RemoteImage(url: link, points: 1280) } }
                .overlay {
                    LinearGradient(stops: [
                        .init(color: .black.opacity(0.45), location: 0),
                        .init(color: .clear, location: 0.25),
                        .init(color: Palette.background.opacity(0.55), location: 0.65),
                        .init(color: Palette.background, location: 1),
                    ], startPoint: .top, endPoint: .bottom)
                }
                .overlay {
                    LinearGradient(colors: [Palette.background.opacity(0.6), .clear], startPoint: .leading, endPoint: .center)
                }
                .clipped()
                .contentShape(Rectangle())
                .accessibilityHidden(true)
        }
    }
}

/// A 16:9 card with the title's own lettering over its picture.
struct WideCard: View {
    let title: TitleRef
    var info = PosterInfo()
    let width: CGFloat

    var body: some View {
        WithPerceptionTracking {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .bottomLeading) {
                    Palette.surfaceHigh
                    if let url = (Artwork.backdrop(title) ?? title.poster).flatMap(URL.init(string:)) {
                        RemoteImage(url: url, points: width, fallback: title.poster.flatMap(URL.init(string:)))
                        LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
                    }
                    TitleLogo(title: title, size: CGSize(width: width * 0.6, height: width * 0.2), font: .headline)
                        .padding(12)
                        .padding(.bottom, info.progress == nil ? 0 : 6)
                    if let progress = info.progress {
                        ProgressLine(fraction: progress).padding(.horizontal, 12).padding(.bottom, 8)
                    }
                }
                .frame(width: width, height: width * 9 / 16)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                let line = [info.badge, info.caption ?? title.year].compactMap { $0 }.joined(separator: " · ")
                Text(line.isEmpty ? " " : line).font(.caption).foregroundStyle(Palette.muted).lineLimit(1)
            }
            .frame(width: width)
            .contentShape(Rectangle())
        }
    }
}

/// A titled row of wide cards.
struct WideShelf<Menu: View>: View {
    let title: String
    let items: [TitleRef]
    let open: (TitleRef) -> Void
    var info: (TitleRef) -> PosterInfo = { _ in PosterInfo() }
    @ViewBuilder var menu: (TitleRef) -> Menu

    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        WithPerceptionTracking {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.title3.weight(.semibold)).foregroundStyle(Palette.text).padding(.horizontal, Spacing.page)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: Spacing.cards) {
                        ForEach(items, id: \.id) { item in
                            WithPerceptionTracking {
                                Button { open(item) } label: { WideCard(title: item, info: info(item), width: sizeClass == .compact ? 232 : 290) }
                                    .buttonStyle(PressStyle())
                                    .contextMenu { menu(item) }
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

extension View {
    /// Rows fade out under the bar instead of meeting an edge.
    @ViewBuilder func softTopEdge() -> some View {
        if #available(iOS 26, *) { scrollEdgeEffectStyle(.soft, for: .top) } else { self }
    }

    /// Lets a page's picture run clear to the top: no bar behind the buttons, and no blur under them.
    @ViewBuilder func clearTopBar() -> some View {
        if #available(iOS 26, *) {
            toolbarBackground(.hidden, for: .navigationBar).scrollEdgeEffectHidden(true, for: .top)
        } else {
            compatHiddenBarBackground()
        }
    }
}
