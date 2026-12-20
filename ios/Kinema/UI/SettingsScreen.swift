// Settings, from android/.../ui/SettingsScreen.kt at 5570daf, laid out for iPad: a sheet that
// opens with how each account stands and the choices changed most; the rest is one tap in.
import KinemaCore
import KinemaServices
import SwiftUI
import Perception

private let INTRODB_NOTE =
    "Times come from IntroDB, a shared list kept by viewers, and also say when the credits start. It gets the IMDb ID, season and episode you play."

/// The pages one tap into Settings.
enum SettingsPage: Hashable {
    case theme, folder, keys, subtitles, catalog, about
}

/// Settings as a sheet over every tab, with its own stack of pages.
struct SettingsSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        WithPerceptionTracking {
            // Read here so a change redraws the stack; the binding itself is read later.
            let path = app.settingsPath
            PathStack(path: Binding(get: { path }, set: { app.settingsPath = $0 })) { page in
                WithPerceptionTracking {
                    switch page {
                    case .theme: ThemePage()
                    case .folder: FolderPage()
                    case .keys: KeysPage()
                    case .subtitles: SubtitlesPage()
                    case .catalog: CatalogPage()
                    case .about: AboutPage()
                    }
                }
            } root: {
                SettingsHome()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                    }
            }
            .tint(Palette.accent)
        }
    }
}

/// The first page: accounts and their state, then playback, then the rest with a summary of each.
private struct SettingsHome: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        WithPerceptionTracking {
            let prefs = app.settings.state
            SettingsForm {
                Section {
                    SettingsHeader()
                }

                Section {
                    PathLink(value: SettingsPage.folder) {
                        Labeled {
                            if !app.folder.connected {
                                Text("Set up").foregroundStyle(Palette.accent)
                            } else if case .failed = app.folderStatus {
                                Text("Not reachable").foregroundStyle(Palette.error)
                            } else {
                                Text("Connected").foregroundStyle(Palette.ok)
                            }
                        } label: {
                            IconLabel("folder") { TwoLines("My folder", app.folder.state.address?.name ?? "Play videos from your own computer") }
                        }
                    }
                    PathLink(value: SettingsPage.keys) {
                        IconLabel("key") { TwoLines("Accounts and keys", "Kept on \(app.folder.state.address?.name ?? "your computer")") }
                    }
                } header: {
                    SectionTitle("Your videos")
                }

                Section {
                    PathLink(value: SettingsPage.theme) {
                        Labeled { Text(app.theme.label) } label: { IconLabel("paintpalette") { Text("Theme") } }
                    }
                } header: {
                    SectionTitle("Appearance")
                }

                Section {
                    NavigationLink {
                        ChoicePage(title: "When you press Play", options: PlayMode.allCases, selection: binding(\.playMode), label: \.label, help: \.help)
                    } label: {
                        Labeled { Text(prefs.playMode.label) } label: { IconLabel("play.fill") { Text("When you press Play") } }
                    }
                    Toggle(isOn: binding(\.autoplayNext)) {
                        IconLabel("forward.end") { TwoLines("Play the next episode", "Counts down from 10 when the credits start.") }
                    }
                    .tint(Palette.mid)
                    NavigationLink {
                        ChoicePage(title: "Skip intros and recaps", options: SkipMode.allCases, selection: binding(\.skipMode), label: \.label, help: \.help, footer: INTRODB_NOTE)
                    } label: {
                        Labeled { Text(prefs.skipMode.label) } label: { IconLabel("forward") { Text("Skip intros and recaps") } }
                    }
                    Toggle(isOn: binding(\.externalPlayer)) {
                        IconLabel("arrow.up.forward.app") { TwoLines("External player", "VLC or Infuse. That app gets the debrid link, and progress isn't tracked.") }
                    }
                    .tint(Palette.mid)
                } header: {
                    SectionTitle("Watching")
                }

                Section {
                    PathLink(value: SettingsPage.subtitles) {
                        IconLabel("captions.bubble") { TwoLines("Subtitles and audio", subtitlesSummary(prefs)) }
                    }
                    PathLink(value: SettingsPage.catalog) {
                        IconLabel("square.grid.2x2") { TwoLines("Catalog and sources", "\((prefs.providers.first ?? .cinemeta).label) first · \(prefs.indexer.label)") }
                    }
                    PathLink(value: SettingsPage.about) {
                        IconLabel("info.circle") { Text("Credits and help") }
                    }
                } header: {
                    SectionTitle("More")
                }
            }
            .settingsPage("Settings")
        }
    }

    private func binding<T>(_ key: WritableKeyPath<Prefs, T>) -> Binding<T> {
        settingsBinding(app, key)
    }

    private func subtitlesSummary(_ prefs: Prefs) -> String {
        let names = prefs.subtitleLanguages.map(languageLabel)
        let languages = names.count > 2 ? names.prefix(2).joined(separator: ", ") + " +\(names.count - 2)" : names.joined(separator: ", ")
        return [prefs.autoSubtitles ? "On" : "Off", languages, "\(prefs.subtitleSize.label), \(prefs.subtitleStyle.label.lowercased())"]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
}

/// The top of Settings: the app, its version, and whether it can play yet.
private struct SettingsHeader: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        WithPerceptionTracking {
            HStack(spacing: 16) {
                DenTile()
                VStack(alignment: .leading, spacing: 2) {
                    Text("The Den").font(.title2.bold())
                    Text("Version \(appVersion)").font(.subheadline).foregroundStyle(Palette.muted)
                }
                Spacer(minLength: 12)
                readiness
            }
            .padding(.vertical, 6)
        }
    }

    @ViewBuilder private var readiness: some View {
        if app.folder.connected {
            Pill(text: "Ready to play", color: Palette.ok, wash: Palette.ok.opacity(0.14), dot: true)
        } else {
            Pill(text: "Not set up yet", color: Palette.accent, wash: Palette.accentWash)
        }
    }
}

private struct Pill: View {
    let text: String
    let color: Color
    let wash: Color
    var dot = false

    var body: some View {
        WithPerceptionTracking {
            HStack(spacing: 8) {
                if dot { Circle().fill(color).frame(width: 8, height: 8) }
                Text(text).font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(color)
            .padding(.horizontal, 14)
            .frame(height: 34)
            .background(wash, in: Capsule())
        }
    }
}

/// A row's label with a small tinted tile for its icon, like the system's own Settings.
struct IconLabel<Title: View>: View {
    let symbol: String
    @ViewBuilder let title: () -> Title

    init(_ symbol: String, @ViewBuilder title: @escaping () -> Title) {
        self.symbol = symbol
        self.title = title
    }

    var body: some View {
        WithPerceptionTracking {
            Label {
                title()
            } icon: {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.accent)
                    .frame(width: 32, height: 32)
                    .background(Palette.accentWash, in: RoundedRectangle(cornerRadius: 9))
            }
        }
    }
}

/// A section's quiet capitals heading.
struct SectionTitle: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        WithPerceptionTracking {
            Text(text).font(.footnote.weight(.semibold)).foregroundStyle(Palette.muted).textCase(.uppercase)
        }
    }
}

/// A title with a quieter line under it.
struct TwoLines: View {
    let title: String
    let detail: String

    init(_ title: String, _ detail: String) {
        self.title = title
        self.detail = detail
    }

    var body: some View {
        WithPerceptionTracking {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.footnote).foregroundStyle(Palette.muted)
            }
        }
    }
}

/// One choice out of a few, each with a line saying what it does.
private struct ChoicePage<Option: Hashable>: View {
    let title: String
    let options: [Option]
    @Binding var selection: Option
    let label: (Option) -> String
    let help: (Option) -> String
    var footer: String? = nil

    var body: some View {
        WithPerceptionTracking {
            SettingsForm {
                Section {
                    ForEach(options, id: \.self) { option in
                        WithPerceptionTracking {
                            Button { selection = option } label: {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(label(option)).foregroundStyle(Palette.text)
                                        Text(help(option)).font(.footnote).foregroundStyle(Palette.muted)
                                    }
                                    Spacer(minLength: 8)
                                    if option == selection {
                                        Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(Palette.accent)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .accessibilityAddTraits(option == selection ? .isSelected : [])
                        }
                    }
                } footer: {
                    if let footer { Text(footer) }
                }
            }
            .settingsPage(title)
        }
    }
}

/// Every key is on the computer, added on its admin page: this only says what is there.
private struct KeysPage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        WithPerceptionTracking {
            let keys = app.folder.state.settings.keys
            SettingsForm {
                if let at = app.folder.state.address {
                    Section {
                        row(app.folder.state.settings.service?.label ?? "Debrid account", "Plays what isn't in your folder", app.folder.debrid != nil)
                        row("TMDB", "Cast, Trending, Top rated and better matches", keys.tmdb)
                        row("OpenSubtitles", "Subtitles for videos that have none beside them", keys.opensubtitles)
                    } header: {
                        SectionTitle("On \(at.name)")
                    } footer: {
                        Text("Keys are kept on \(at.name) and never on this device. This product uses the TMDB API but is not endorsed or certified by TMDB.")
                    }
                    Section {
                        if let admin = at.admin { Link(destination: admin) { Text("Open the admin page") } }
                        Button(app.folderStatus == .loading ? "Checking…" : "Check again") { Task { await app.refreshFolder(now: true) } }
                            .disabled(app.folderStatus == .loading)
                    } footer: {
                        if case .failed(let message) = app.folderStatus { Text(message).foregroundStyle(Palette.error) }
                        else { Text("Add or change a key on the admin page, from this device or the computer.") }
                    }
                } else {
                    Section {
                        PathLink(value: SettingsPage.folder) { Text("Connect to your computer") }
                    } footer: {
                        Text("Keys are kept on the computer that shares your folder, so you add each one once.")
                    }
                }
            }
            .settingsPage("Accounts and keys")
        }
    }

    private func row(_ name: String, _ what: String, _ set: Bool) -> some View {
        HStack(spacing: 12) {
            TwoLines(name, what)
            Spacer(minLength: 8)
            Text(set ? "Added" : "Not added").foregroundStyle(set ? Palette.ok : Palette.muted).fixedSize()
        }
        .accessibilityElement(children: .combine)
    }
}

private struct SubtitlesPage: View {
    var body: some View {
        WithPerceptionTracking {
            SettingsForm { SubtitlesSection() }.settingsPage("Subtitles and audio")
        }
    }
}

private struct CatalogPage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        WithPerceptionTracking {
            let prefs = app.settings.state
            SettingsForm {
                Section {
                    Picker("Browse and search with", selection: Binding(
                        get: { prefs.providers.first ?? .cinemeta },
                        set: { first in app.settings.update { var p = $0; p.providers = [first] + p.providers.filter { $0 != first }; return p } }
                    )) {
                        ForEach(MetadataProvider.allCases, id: \.self) { Text("\($0.label) first").tag($0) }
                    }
                } header: {
                    SectionTitle("Catalog")
                } footer: {
                    Text("The first provider runs browse and search; the other only fills in missing details.")
                }
                Section {
                    Picker("Indexer", selection: settingsBinding(app, \.indexer)) {
                        ForEach(Indexer.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                } header: {
                    SectionTitle("Sources")
                } footer: {
                    Text("One public indexer is asked for streams. No account details are sent to it.")
                }
            }
            .settingsPage("Catalog and sources")
        }
    }
}

private struct AboutPage: View {
    var body: some View {
        WithPerceptionTracking {
            SettingsForm { Section { AboutCard() } }.settingsPage("About The Den")
        }
    }
}

/// A Settings page's form: rows on Filora's own surface colour.
struct SettingsForm<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        WithPerceptionTracking {
            Form { content().listRowBackground(Palette.surface) }
        }
    }
}

extension View {
    /// The look every Settings page shares.
    func settingsPage(_ title: String) -> some View {
        compatGroupedForm()
            .compatHiddenScrollBackground()
            .background(Palette.background)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }
}

@MainActor func settingsBinding<T>(_ app: AppModel, _ key: WritableKeyPath<Prefs, T>) -> Binding<T> {
    // Read now, inside the view's tracking: a toggle reads its binding later, outside it, so on
    // iPadOS 15 and 16 the view would otherwise not redraw when the setting changes.
    _ = app.settings.state[keyPath: key]
    return Binding(
        get: { app.settings.state[keyPath: key] },
        set: { value in app.settings.update { var p = $0; p[keyPath: key] = value; return p } }
    )
}

private var appVersion: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
}

private func languageLabel(_ code: String) -> String {
    commonLanguages().first { $0.code == code }?.name ?? languageName(code) ?? code.uppercased()
}

/// Subtitles and audio: on or off, languages in order, the audio language and the style.
private struct SubtitlesSection: View {
    @Environment(AppModel.self) private var app
    @State private var picking: Picking?

    private enum Picking: String, Identifiable {
        case subtitle, audio
        var id: String { rawValue }
    }

    var body: some View {
        WithPerceptionTracking {
            let prefs = app.settings.state
            let codes = prefs.subtitleLanguages
            Section {
                Toggle(isOn: Binding(get: { prefs.autoSubtitles }, set: { on in update { $0.autoSubtitles = on } })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Subtitles on when available")
                        Text("Forced subtitles for foreign dialogue always show.").font(.footnote).foregroundStyle(Palette.muted)
                    }
                }
                .tint(Palette.mid)
            } footer: {
                Text("While watching, change tracks with the captions button in the player controls.")
            }

            Section {
                ForEach(Array(codes.enumerated()), id: \.element) { i, code in
                    WithPerceptionTracking {
                        HStack {
                            Text("\(i + 1)").foregroundStyle(Palette.muted).frame(width: 22)
                            Text(name(code))
                        }
                    }
                }
                .onMove { from, to in
                    update { p in
                        var list = p.subtitleLanguages
                        list.move(fromOffsets: from, toOffset: to)
                        p.subtitleLanguages = list
                    }
                }
                .onDelete { offsets in
                    // At least one language stays: search needs one.
                    update { p in
                        var list = p.subtitleLanguages
                        list.remove(atOffsets: offsets)
                        if !list.isEmpty { p.subtitleLanguages = list }
                    }
                }
                .deleteDisabled(codes.count <= 1)
                Button { picking = .subtitle } label: { Label("Add language", systemImage: "plus") }
            } header: {
                SectionTitle("Subtitle languages, most wanted first")
            } footer: {
                Text("Drag to reorder; swipe to remove.")
            }
            .environment(\.editMode, .constant(.active))

            Section {
                let shown: [String?] = [nil] + uniq(codes + [prefs.audioLanguage].compactMap { $0 })
                Picker("Audio language", selection: Binding(get: { prefs.audioLanguage }, set: { code in update { $0.audioLanguage = code } })) {
                    ForEach(shown, id: \.self) { code in
                        Text(code.map(name) ?? "Video's default").tag(code)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
                Button { picking = .audio } label: { Label("Other", systemImage: "globe") }
            } header: {
                SectionTitle("Audio language")
            }

            Section {
                HStack(spacing: Spacing.buttons) {
                    ForEach(SubtitleStyle.allCases, id: \.self) { style in
                        WithPerceptionTracking {
                            StyleTile(style: style, selected: prefs.subtitleStyle == style) { update { $0.subtitleStyle = style } }
                        }
                    }
                }
                .padding(.vertical, 6)
                Picker("Size", selection: Binding(get: { prefs.subtitleSize }, set: { size in update { $0.subtitleSize = size } })) {
                    ForEach(SubtitleSize.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
            } header: {
                SectionTitle("Subtitle style")
            }
            .sheet(item: $picking) { which in
                WithPerceptionTracking {
                    LanguagePicker(
                        options: commonLanguages().filter { l in
                            which == .subtitle ? !codes.contains(l.code) : (l.code != prefs.audioLanguage && !codes.contains(l.code))
                        },
                        title: which == .subtitle ? "Add a subtitle language" : "Audio language"
                    ) { code in
                        if which == .subtitle {
                            update { $0.subtitleLanguages = uniq($0.subtitleLanguages + [code]) }
                        } else {
                            update { $0.audioLanguage = code }
                        }
                    }
                }
            }
        }
    }

    private func name(_ code: String) -> String { languageLabel(code) }

    private func update(_ change: @escaping (inout Prefs) -> Void) {
        app.settings.update { var p = $0; change(&p); return p }
    }

    private func uniq(_ list: [String]) -> [String] {
        var seen = Set<String>()
        return list.filter { seen.insert($0).inserted }
    }
}

/// A searchable list of languages; picking one closes it.
private struct LanguagePicker: View {
    let options: [Language]
    let title: String
    let pick: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        WithPerceptionTracking {
            PlainStack {
                List(options.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }, id: \.code) { l in
                    Button {
                        pick(l.code)
                        dismiss()
                    } label: {
                        Text(l.name).foregroundStyle(Palette.text)
                    }
                }
                .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always))
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            }
        }
    }
}

/// A picture-like tile that shows the subtitle style it selects.
private struct StyleTile: View {
    let style: SubtitleStyle
    let selected: Bool
    let action: () -> Void

    var body: some View {
        WithPerceptionTracking {
            Button(action: action) {
                ZStack(alignment: .bottom) {
                    LinearGradient(colors: [Color(hex: 0x5E6B4A), Color(hex: 0x9DA98A)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Group {
                        if style == .shadow {
                            Text(style.label).font(.subheadline.bold()).foregroundStyle(.white)
                                .shadow(color: .black.opacity(0.8), radius: 4, y: 2)
                        } else {
                            Text(style.label).font(.subheadline).foregroundStyle(.white)
                                .padding(.horizontal, 8).padding(.vertical, 2).background(.black)
                        }
                    }
                    .padding(.bottom, 10)
                }
                .frame(width: 180, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(selected ? Palette.accent : Palette.outline, lineWidth: selected ? 2.5 : 1))
            }
            .buttonStyle(PressStyle())
        }
    }
}
