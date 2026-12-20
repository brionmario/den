// The big-picture pieces: the featured banner on Home, wide cards, and a title's own lettering.
import KinemaCore
import KinemaServices
import SwiftUI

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

/// The one main action on a page, in the theme's accent: light in every theme, so it reads over any picture.
struct PlayPill: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(label, systemImage: "play.fill")
                .font(.headline)
                .lineLimit(1)
                .padding(.horizontal, 26)
                .frame(height: 48)
                .foregroundStyle(Palette.onAccent)
                .background(Palette.accent, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
    }
}

/// A round glass button with no words; `label` is read aloud.
struct GlassCircle: View {
    let icon: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 46, height: 46)
                .background(.ultraThinMaterial, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }
}

/// A few titles in turn across the top of Home. Swipe or tap the arrow; left alone, it moves on by itself.
struct FeaturedBanner: View {
    let items: [TitleRef]
    let height: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.scenePhase) private var scenePhase
    @State private var shown: String?

    private var index: Int { items.firstIndex { $0.id == shown } ?? 0 }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 0) {
                ForEach(items, id: \.id) { item in
                    FeaturedPage(listed: item, height: height, next: items.count > 1 ? { move(1) } : nil)
                        .containerRelativeFrame(.horizontal)
                        .id(item.id)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $shown)
        .frame(height: height)
        // A phone on its side keeps room for the camera; the next title would show there.
        .clipped()
        .overlay(alignment: .bottom) {
            if items.count > 1 { dots.padding(.bottom, 14) }
        }
        .task(id: "\(index)|\(scenePhase == .active)") {
            guard items.count > 1, scenePhase == .active, !reduceMotion, !voiceOver else { return }
            try? await Task.sleep(for: .seconds(9))
            if !Task.isCancelled { move(1) }
        }
    }

    private func move(_ by: Int) {
        let next = items[(index + by + items.count) % items.count].id
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.55)) { shown = next }
    }

    private var dots: some View {
        HStack(spacing: 8) {
            ForEach(Array(items.enumerated()), id: \.element.id) { i, _ in
                Capsule().fill(.white.opacity(i == index ? 0.95 : 0.35)).frame(width: i == index ? 20 : 7, height: 7)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(.black.opacity(0.35), in: Capsule())
        .animation(.easeOut(duration: 0.25), value: index)
        .accessibilityHidden(true)
    }
}

private struct FeaturedPage: View {
    let listed: TitleRef
    let height: CGFloat
    let next: (() -> Void)?

    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var detail: TitleDetail?
    @State private var loaded = false

    /// TMDB's lists don't give the IMDb ID that progress and the logo go by; its detail does.
    private var title: TitleRef { detail?.ref ?? listed }

    var body: some View {
        let compact = sizeClass == .compact
        let saved = app.library.state.titles.contains { $0.title.id == title.id }
        let resume = app.library.state.resumePoint(title.id)
        ZStack(alignment: .bottomLeading) {
            Backdrop(url: detail?.background ?? Artwork.backdrop(title))
                .onTapGesture { app.openTitle(title) }
            VStack(alignment: .leading, spacing: 12) {
                // Held back until the title is known, so its plain name doesn't flash before the logo.
                TitleLogo(title: title, waiting: title.imdbId == nil && !loaded, size: compact ? CGSize(width: 260, height: 96) : CGSize(width: 420, height: 140),
                          font: .system(size: compact ? 34 : 52, weight: .bold))
                Text(([title.kind == .series ? "TV Show" : "Movie"] + (detail?.genres.prefix(2) ?? [])).joined(separator: " · "))
                    .font(.subheadline.weight(.medium)).foregroundStyle(.white)
                // Two lines kept, so nothing moves when the story arrives.
                Text(detail?.description ?? " ")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.75))
                    .lineLimit(2, reservesSpace: true)
                    .frame(maxWidth: 460, alignment: .leading)
                HStack(spacing: Spacing.buttons) {
                    PlayPill(label: resume == nil ? "Play" : "Resume", action: play)
                    GlassCircle(icon: saved ? "checkmark" : "plus", label: saved ? "Remove from Watchlist" : "Add to Watchlist") { app.library.toggle(title) }
                    GlassCircle(icon: "info", label: "About \(title.name)") { app.openTitle(title) }
                    if let next, !compact {
                        Button(action: next) {
                            Image(systemName: "chevron.right").font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
                                .frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle()).accessibilityLabel("Next title")
                    }
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, Spacing.page)
            .padding(.bottom, 58)
        }
        .frame(height: height)
        .clipped()
        .task(id: listed.id) {
            detail = FolderLibrary.isUnmatched(listed) ? app.folder.detail(listed) : try? await app.catalog.detail(listed)
            if !Task.isCancelled { loaded = true }
        }
    }

    /// Straight to the video when it is clear what plays: a film, or where a show was left.
    private func play() {
        if let r = app.library.state.resumePoint(title.id) {
            app.start(PlayTarget(title: title, season: r.season, episode: r.episode))
        } else if title.kind == .movie {
            app.start(PlayTarget(title: title))
        } else if let d = detail.map(app.shaped), !d.episodes.isEmpty {
            let first = d.episodes.filter { $0.season > 0 }.min { ($0.season, $0.episode) < ($1.season, $1.episode) }
            let at = continuePoint(d, app.library.state) ?? first.map { Episode(season: $0.season, episode: $0.episode) }
            if let at { app.start(PlayTarget(title: title, season: at.season, episode: at.episode)) } else { app.openTitle(title) }
        } else {
            app.openTitle(title)
        }
    }
}

/// A picture that fills its frame and fades into the page at the bottom and the left, where words go.
struct Backdrop: View {
    let url: String?

    var body: some View {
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

/// A 16:9 card with the title's own lettering over its picture.
struct WideCard: View {
    let title: TitleRef
    var info = PosterInfo()
    let width: CGFloat

    var body: some View {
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

/// A titled row of wide cards.
struct WideShelf<Menu: View>: View {
    let title: String
    let items: [TitleRef]
    let open: (TitleRef) -> Void
    var info: (TitleRef) -> PosterInfo = { _ in PosterInfo() }
    @ViewBuilder var menu: (TitleRef) -> Menu

    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.title3.weight(.semibold)).foregroundStyle(Palette.text).padding(.horizontal, Spacing.page)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: Spacing.cards) {
                    ForEach(items, id: \.id) { item in
                        Button { open(item) } label: { WideCard(title: item, info: info(item), width: sizeClass == .compact ? 232 : 290) }
                            .buttonStyle(PressStyle())
                            .contextMenu { menu(item) }
                    }
                }
                .padding(.horizontal, Spacing.page)
            }
            .scrollClipDisabled()
        }
    }
}

extension View {
    /// Lets a page's picture run clear to the top: no bar behind the buttons, and no blur under them.
    @ViewBuilder func clearTopBar() -> some View {
        if #available(iOS 26, *) {
            toolbarBackground(.hidden, for: .navigationBar).scrollEdgeEffectHidden(true, for: .top)
        } else {
            toolbarBackground(.hidden, for: .navigationBar)
        }
    }
}
