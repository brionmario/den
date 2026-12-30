// The bell and the popup: how each title asked for is coming along, and what became ready.
// The words are those of web/components/Bell.tsx and Shell.tsx.
import DenCore
import DenServices
import SwiftUI
import Perception

/// Beside the profile on each tab's first page, with how many things are new or need an answer.
struct BellButton: View {
    @Environment(AppModel.self) private var app
    @State private var open = false

    var body: some View {
        WithPerceptionTracking {
            let unseen = app.requests.unseen
            Button { open = true } label: {
                Image(systemName: "bell.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Palette.text)
                    .frame(width: 36, height: 36)
                    .overlay(alignment: .topTrailing) {
                        if unseen > 0 {
                            Text(unseen > 9 ? "9+" : "\(unseen)")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Palette.onAccent)
                                .padding(.horizontal, 4)
                                .frame(minWidth: 18, minHeight: 18)
                                .background(Palette.accent, in: Capsule())
                                .overlay(Capsule().stroke(Palette.background, lineWidth: 2))
                                .offset(x: 4, y: -3)
                        }
                    }
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(unseen > 0 ? "Notifications, \(unseen) new" : "Notifications")
            .popover(isPresented: $open) {
                WithPerceptionTracking {
                    NewsPanel(close: { open = false })
                        .compatMediumAndLarge()
                        .compatPresentationBackground(Palette.panel)
                }
            }
        }
    }
}

/// The bell's panel: a popover on iPad, a sheet on iPhone.
private struct NewsPanel: View {
    let close: () -> Void
    @Environment(AppModel.self) private var app
    /// Shown once the panel has gone: two can't be up at once.
    @State private var next: AppModel.Notice?

    var body: some View {
        WithPerceptionTracking {
            let list = app.requests
            let asked = list.asked, news = list.news
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Notifications").font(.title3.weight(.bold)).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 12)
                        if !news.isEmpty {
                            Button("Clear ready") { list.clearNews() }.font(.subheadline.weight(.semibold)).foregroundStyle(Palette.accent)
                        }
                    }
                    .padding(.bottom, 8)
                    if asked.isEmpty && news.isEmpty {
                        Text("Nothing yet. When you play a title that isn't in your folder, how it is coming along shows here.")
                            .font(.subheadline).foregroundStyle(Palette.muted)
                    }
                    ForEach(asked.reversed(), id: \.key) { item in
                        WithPerceptionTracking {
                            let stage = list.stage(item.key)
                            NewsRow(title: item.ref, part: item.wanted.part.words, words: stage.percent.map { "\(stage.words) · \($0)%" } ?? stage.words, strong: stage.choose || stage.failed, bar: stage.bar) {
                                next = .following(item.wanted, failed: stage.failed)
                                close()
                            }
                        }
                    }
                    ForEach(news, id: \.key) { item in
                        NewsRow(title: item.ref, part: item.wanted.part.words, words: "Ready to watch · \(when(item.at))") {
                            close()
                            app.openTitle(item.ref)
                        }
                    }
                }
                .padding(20)
            }
            .frame(minWidth: 300, idealWidth: 380, idealHeight: 420)
            .background(Palette.panel.ignoresSafeArea())
            // What comes while it is open has been seen too.
            .task(id: list.unseen) { list.see() }
            .onAppear { app.newsUp = true }
            .onDisappear {
                app.newsUp = false
                if let next { app.notice = next }
            }
        }
    }

    private func when(_ at: Date) -> String {
        Calendar.current.isDateInToday(at) ? at.formatted(date: .omitted, time: .shortened) : at.formatted(.dateTime.day().month(.abbreviated))
    }
}

private struct NewsRow: View {
    let title: TitleRef
    /// The season or episode, when it isn't all of it.
    let part: String?
    let words: String
    var strong = false
    var bar = RequestStage.Bar.none
    let open: () -> Void

    var body: some View {
        WithPerceptionTracking {
            Button(action: open) {
                HStack(spacing: 14) {
                    ZStack {
                        Palette.surfaceHigh
                        if let poster = title.poster, let url = URL(string: poster) { RemoteImage(url: url, points: 72) }
                    }
                    .frame(width: 48, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 5) {
                        Text(title.name).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).lineLimit(2)
                        if let part { Text(part).font(.footnote).foregroundStyle(Palette.text) }
                        Text(words).font(.footnote).foregroundStyle(strong ? Palette.accent : Palette.muted)
                        RequestBar(bar: bar)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
        }
    }
}

/// How far a request is. The words beside it say the same, so it isn't read out.
private struct RequestBar: View {
    let bar: RequestStage.Bar
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        WithPerceptionTracking {
            Group {
                switch bar {
                case .none: EmptyView()
                case .at(let percent): ProgressLine(fraction: Double(percent) / 100)
                case .moving: moving
                }
            }
            .accessibilityHidden(true)
        }
    }

    private var moving: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: still)) { time in
            GeometryReader { geo in
                let at = still ? 0.5 : time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4
                let part = geo.size.width * 0.35
                WithPerceptionTracking {
                    ZStack(alignment: .leading) {
                        Color.white.opacity(0.3)
                        Capsule().fill(Palette.accent).frame(width: part).offset(x: -part + (geo.size.width + part) * at)
                    }
                }
            }
        }
        .frame(height: 4)
        .clipShape(RoundedRectangle(cornerRadius: 2))
    }
}

/// The small popup over the pages: a title asked for and how it is coming along, which one to get, or what is ready.
struct NoticeCard: View {
    let notice: AppModel.Notice
    @Environment(AppModel.self) private var app

    var body: some View {
        WithPerceptionTracking {
            let queued = notice.asked.flatMap { app.requests.queued($0.key) }
            let choices = queued?.choices ?? []
            ZStack {
                Color.black.opacity(0.6).ignoresSafeArea()
                    .onTapGesture { close() }
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top, spacing: 16) {
                        if let poster = (notice.asked ?? notice.ready ?? notice.want)?.ref.poster, let url = URL(string: poster) {
                            RemoteImage(url: url, points: 96).frame(width: 64, height: 96).clipShape(RoundedRectangle(cornerRadius: 10))
                                .accessibilityHidden(true)
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            Text(choices.isEmpty ? notice.title : "Choose which one to get")
                                .font(.title3.weight(.bold)).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
                            Text(choices.isEmpty ? notice.message : RequestChoice.words(notice.asked?.name ?? "", choices))
                                .foregroundStyle(Palette.muted)
                        }
                    }
                    if let asked = notice.asked {
                        if let first = choices.first {
                            Choices(id: asked.key, choices: choices).id(first.key)
                        } else if let queued {
                            // While downloads are hidden the title doesn't come up when it is here, so there is nothing more to wait for.
                            let over = app.requests.hidden && queued.state == .done
                            Progress(stage: over ? RequestStage(words: "Ready", step: RequestStage.steps.count) : app.requests.stage(asked.key)).id(asked.key)
                        }
                    }
                    if let want = notice.want { HowMuch(want: want).id(want.key) }
                    HStack(spacing: Spacing.buttons) {
                        if let ready = notice.ready {
                            button("Not now", main: false) { close() }
                            if let episode = ready.part.episode {
                                button("Play", main: true) { close(); app.start(PlayTarget(title: ready.ref, season: ready.part.season, episode: episode)) }
                            } else {
                                button("Open", main: true) { close(); app.openTitle(ready.ref) }
                            }
                        } else {
                            let plain = choices.isEmpty && notice.want == nil
                            button(plain ? "OK" : "Not now", main: plain) { close() }
                        }
                    }
                    .padding(.top, 4)
                }
                .padding(24)
                .frame(maxWidth: 440, alignment: .leading)
                .background(Palette.panel, in: RoundedRectangle(cornerRadius: 24))
                .overlay(RoundedRectangle(cornerRadius: 24).stroke(Palette.hairline, lineWidth: 1))
                .padding(24)
                .accessibilityElement(children: .contain)
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape) { close() }
            }
        }
    }

    private func close() { app.notice = nil }

    private func button(_ name: String, main: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(name).font(.headline)
                .foregroundStyle(main ? Palette.onAccent : Palette.text)
                .frame(maxWidth: .infinity).frame(height: 48)
                .background(main ? Palette.accent : Palette.surfaceHigh, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
    }
}

/// How the title is coming along.
private struct Progress: View {
    let stage: RequestStage
    @State private var pace = RequestPace()
    @State private var left: String?

    private var over: Bool { stage.step == RequestStage.steps.count }

    var body: some View {
        WithPerceptionTracking {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(stage.words).foregroundStyle(Palette.text)
                    if let left { Text(left).font(.footnote).foregroundStyle(Palette.muted) }
                    Spacer(minLength: 12)
                    if let percent = stage.percent { Text("\(percent)%").fontWeight(.semibold).foregroundStyle(Palette.text).monospacedDigit() }
                }
                .font(.subheadline)
                .accessibilityElement(children: .combine)
                if let now = stage.step { steps(now) }
                if !stage.failed, !over {
                    Text("You can close this. Den says when it is ready to watch.").font(.footnote).foregroundStyle(Palette.muted)
                }
            }
            .task(id: stage.percent) { left = pace.left(stage.percent) }
        }
    }

    /// Find it, Get it, Ready: those behind are full, and the one it is at moves.
    private func steps(_ now: Int) -> some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(Array(RequestStage.steps.enumerated()), id: \.offset) { n, name in
                WithPerceptionTracking {
                    VStack(alignment: .leading, spacing: 6) {
                        RequestBar(bar: n < now ? .at(100) : n == now ? stage.bar : .at(0))
                        HStack(spacing: 4) {
                            if n < now { Image(systemName: "checkmark").font(.caption2.weight(.bold)) }
                            Text(name)
                        }
                        .font(.caption.weight(n == now ? .semibold : .regular))
                        .foregroundStyle(n <= now ? Palette.text : Palette.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        // The words above say the same.
        .accessibilityHidden(true)
    }
}

/// One episode, its season or the whole show. What is on the request list already can't be asked for again.
private struct HowMuch: View {
    let want: Wanted
    @Environment(AppModel.self) private var app
    @State private var busy = false

    var body: some View {
        WithPerceptionTracking {
            VStack(spacing: 8) {
                ForEach(want.part.choices, id: \.self) { part in
                    WithPerceptionTracking {
                        let listed = app.requests.coming(want.ref, part) != nil
                        Button {
                            busy = true
                            app.ask(for: Wanted(want.ref, part))
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(part.choiceName).font(.subheadline.weight(.medium)).foregroundStyle(listed ? Palette.muted : Palette.text)
                                Text(listed ? "On the request list" : part.words ?? "Every season").font(.footnote).foregroundStyle(Palette.muted)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .frame(minHeight: 48)
                            .background(Palette.surfaceHigh, in: RoundedRectangle(cornerRadius: 12))
                            .contentShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(PressStyle())
                        .disabled(busy || listed)
                    }
                }
            }
        }
    }
}

/// What the computer found for a title when it can't decide between them.
private struct Choices: View {
    let id: String
    let choices: [RequestChoice]
    @Environment(AppModel.self) private var app
    @State private var open: Set<String> = []
    @State private var busy = false
    @State private var problem: String?

    var body: some View {
        WithPerceptionTracking {
            VStack(alignment: .leading, spacing: 8) {
                let sections = RequestChoice.sections(choices)
                // Only what is open counts, so closed sections leave no empty space.
                let shown = sections.reduce(0) { $0 + ($1.name.isEmpty ? 0 : 1) + (isOpen($1, of: sections) ? $1.choices.count : 0) }
                if shown > 4 { ScrollView { list(sections) }.frame(maxHeight: 300) } else { list(sections) }
                if let problem { Text(problem).font(.footnote).foregroundStyle(Palette.error) }
            }
        }
    }

    /// Several start closed: a long one would push the rest out of sight.
    private func isOpen(_ section: RequestChoice.Section, of sections: [RequestChoice.Section]) -> Bool {
        // `open` holds those that were pressed, so the only one can be closed too.
        section.name.isEmpty || (sections.count == 1) != open.contains(section.name)
    }

    private func list(_ sections: [RequestChoice.Section]) -> some View {
        VStack(spacing: 8) {
            ForEach(sections) { section in
                let isOpen = isOpen(section, of: sections)
                if !section.name.isEmpty { heading(section, isOpen) }
                if isOpen { rows(section.choices) }
            }
        }
    }

    private func heading(_ section: RequestChoice.Section, _ isOpen: Bool) -> some View {
        Button { open.formSymmetricDifference([section.name]) } label: {
            HStack(spacing: 8) {
                Text(section.name).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text)
                Text("\(section.choices.count)").font(.footnote).monospacedDigit().foregroundStyle(Palette.muted)
                Spacer(minLength: 8)
                Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Palette.muted)
                    .rotationEffect(.degrees(isOpen ? 180 : 0)).accessibilityHidden(true)
            }
            .padding(.horizontal, 6)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityValue(isOpen ? "Open" : "Closed")
    }

    private func rows(_ choices: [RequestChoice]) -> some View {
        VStack(spacing: 8) {
            ForEach(choices) { choice in
                Button { pick(choice.key) } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(choice.name).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text).lineLimit(3).multilineTextAlignment(.leading)
                            if let line = choice.line { Text(line).font(.footnote).foregroundStyle(Palette.muted).multilineTextAlignment(.leading) }
                        }
                        Spacer(minLength: 8)
                        if let size = formatSize(choice.size) { Text(size).font(.footnote).foregroundStyle(Palette.muted).fixedSize() }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .frame(minHeight: 48)
                    .background(Palette.surfaceHigh, in: RoundedRectangle(cornerRadius: 12))
                    .contentShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(PressStyle())
                .disabled(busy)
            }
        }
    }

    private func pick(_ key: String) {
        busy = true
        Task {
            problem = await app.choose(id, key)
            busy = false
        }
    }
}
