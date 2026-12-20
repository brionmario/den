// Settings, from android/.../ui/SettingsScreen.kt at 5570daf, laid out for iPad: a sheet that
// opens with how each account stands and the choices changed most; the rest is one tap in.
import KinemaCore
import KinemaServices
import SwiftUI

private let INTRODB_NOTE =
    "Times come from IntroDB, a shared list kept by viewers, and also say when the credits start. It gets the IMDb ID, season and episode you play."

/// The pages one tap into Settings.
enum SettingsPage: Hashable {
    case theme, folder, debrid, tmdb, openSubtitles, subtitles, catalog, about
}

/// Settings as a sheet over every tab, with its own stack of pages.
struct SettingsSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var app = app
        NavigationStack(path: $app.settingsPath) {
            SettingsHome()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
                .navigationDestination(for: SettingsPage.self) { page in
                    switch page {
                    case .theme: ThemePage()
                    case .folder: FolderPage()
                    case .debrid: DebridPage()
                    case .tmdb: TmdbPage()
                    case .openSubtitles: OpenSubtitlesPage()
                    case .subtitles: SubtitlesPage()
                    case .catalog: CatalogPage()
                    case .about: AboutPage()
                    }
                }
        }
        .tint(Palette.accent)
    }
}

/// The first page: accounts and their state, then playback, then the rest with a summary of each.
private struct SettingsHome: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let prefs = app.settings.state
        let debrid = debridSecret(prefs)
        SettingsForm {
            Section {
                SettingsHeader(debrid: debrid)
            }

            Section {
                NavigationLink(value: SettingsPage.folder) {
                    LabeledContent {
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
            } header: {
                SectionTitle("Your videos")
            }

            Section {
                NavigationLink(value: SettingsPage.theme) {
                    LabeledContent { Text(app.theme.label) } label: { IconLabel("paintpalette") { Text("Theme") } }
                }
            } header: {
                SectionTitle("Appearance")
            }

            Section {
                NavigationLink(value: SettingsPage.debrid) {
                    AccountRow(name: "Debrid", detail: "\(prefs.debrid.label) · for online sources", symbol: "key", secret: debrid, needed: !app.folder.connected)
                }
                NavigationLink(value: SettingsPage.tmdb) {
                    AccountRow(name: "TMDB", detail: "Optional · richer details", symbol: "film", secret: .tmdb)
                }
                NavigationLink(value: SettingsPage.openSubtitles) {
                    AccountRow(name: "OpenSubtitles", detail: "Optional · finds missing subtitles", symbol: "captions.bubble", secret: .openSubtitlesKey)
                }
            } header: {
                SectionTitle("Accounts")
            } footer: {
                Text("Keys stay in this device's Keychain. Tap one to add, replace, check or remove it.")
            }

            Section {
                NavigationLink {
                    ChoicePage(title: "When you press Play", options: PlayMode.allCases, selection: binding(\.playMode), label: \.label, help: \.help)
                } label: {
                    LabeledContent { Text(prefs.playMode.label) } label: { IconLabel("play.fill") { Text("When you press Play") } }
                }
                Toggle(isOn: binding(\.autoplayNext)) {
                    IconLabel("forward.end") { TwoLines("Play the next episode", "Counts down from 10 when the credits start.") }
                }
                .tint(Palette.mid)
                NavigationLink {
                    ChoicePage(title: "Skip intros and recaps", options: SkipMode.allCases, selection: binding(\.skipMode), label: \.label, help: \.help, footer: INTRODB_NOTE)
                } label: {
                    LabeledContent { Text(prefs.skipMode.label) } label: { IconLabel("forward") { Text("Skip intros and recaps") } }
                }
                Toggle(isOn: binding(\.externalPlayer)) {
                    IconLabel("arrow.up.forward.app") { TwoLines("External player", "VLC or Infuse. That app gets the debrid link, and progress isn't tracked.") }
                }
                .tint(Palette.mid)
            } header: {
                SectionTitle("Watching")
            }

            Section {
                NavigationLink(value: SettingsPage.subtitles) {
                    IconLabel("captions.bubble") { TwoLines("Subtitles and audio", subtitlesSummary(prefs)) }
                }
                NavigationLink(value: SettingsPage.catalog) {
                    IconLabel("square.grid.2x2") { TwoLines("Catalog and sources", "\((prefs.providers.first ?? .cinemeta).label) first · \(prefs.indexer.label)") }
                }
                NavigationLink(value: SettingsPage.about) {
                    IconLabel("info.circle") { Text("Credits and help") }
                }
            } header: {
                SectionTitle("More")
            }
        }
        .settingsPage("Settings")
        .task(id: debrid) {
            // Check the saved keys not checked yet, side by side, so each row can say where it stands.
            for secret in [debrid, Secret.tmdb, .openSubtitlesKey] where app.secrets.has(secret) && app.accountChecks[secret] == nil {
                Task { await app.checkAccount(secret) }
            }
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

/// An account in the list: its icon, name and what it's for, then where its key stands.
private struct AccountRow: View {
    let name: String
    let detail: String
    let symbol: String
    let secret: Secret
    /// Filora can't play without it, so a missing key is shown in the accent colour.
    var needed = false

    @Environment(AppModel.self) private var app

    var body: some View {
        let _ = app.secrets.revision
        LabeledContent {
            state
        } label: {
            IconLabel(symbol) { TwoLines(name, detail) }
        }
    }

    @ViewBuilder private var state: some View {
        if !app.secrets.has(secret) {
            Text(needed ? "Not connected" : "Not added").foregroundStyle(needed ? Palette.accent : Palette.muted)
        } else {
            switch app.accountChecks[secret] {
            case .ok: Text("Connected").foregroundStyle(Palette.ok)
            case .failed: Text("Check failed").foregroundStyle(Palette.error)
            case .checking: HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Checking").foregroundStyle(Palette.muted) }
            case nil: Text("Saved").foregroundStyle(Palette.muted)
            }
        }
    }
}

/// The top of Settings: the app, its version, and whether it can play yet.
private struct SettingsHeader: View {
    let debrid: Secret

    @Environment(AppModel.self) private var app

    var body: some View {
        let _ = app.secrets.revision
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

    @ViewBuilder private var readiness: some View {
        if app.folder.connected && !app.secrets.has(debrid) {
            Pill(text: "Ready to play", color: Palette.ok, wash: Palette.ok.opacity(0.14), dot: true)
        } else if !app.secrets.has(debrid) {
            Pill(text: "Not set up yet", color: Palette.accent, wash: Palette.accentWash)
        } else {
            switch app.accountChecks[debrid] {
            case .ok: Pill(text: "Ready to play", color: Palette.ok, wash: Palette.ok.opacity(0.14), dot: true)
            case .failed: Pill(text: "Debrid check failed", color: Palette.error, wash: Palette.error.opacity(0.14), dot: true)
            case .checking, nil: Pill(text: "Checking", color: Palette.muted, wash: Palette.surfaceHigh)
            }
        }
    }
}

private struct Pill: View {
    let text: String
    let color: Color
    let wash: Color
    var dot = false

    var body: some View {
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

/// A row's label with a small tinted tile for its icon, like the system's own Settings.
struct IconLabel<Title: View>: View {
    let symbol: String
    @ViewBuilder let title: () -> Title

    init(_ symbol: String, @ViewBuilder title: @escaping () -> Title) {
        self.symbol = symbol
        self.title = title
    }

    var body: some View {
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

/// A section's quiet capitals heading.
struct SectionTitle: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.footnote.weight(.semibold)).foregroundStyle(Palette.muted).textCase(.uppercase)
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
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail).font(.footnote).foregroundStyle(Palette.muted)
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
        SettingsForm {
            Section {
                ForEach(options, id: \.self) { option in
                    Button { selection = option } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(label(option)).foregroundStyle(Palette.text)
                                Text(help(option)).font(.footnote).foregroundStyle(Palette.muted)
                            }
                            Spacer(minLength: 8)
                            if option == selection {
                                Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Palette.accent)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .accessibilityAddTraits(option == selection ? .isSelected : [])
                }
            } footer: {
                if let footer { Text(footer) }
            }
        }
        .settingsPage(title)
    }
}

/// The debrid services in one list, each with its own key's state, and the key of the one in
/// use below. A service without a key is shown below first and is used once its key connects,
/// so playback never moves to an account that doesn't work.
private struct DebridPage: View {
    @Environment(AppModel.self) private var app
    @State private var pending: DebridService?

    var body: some View {
        let _ = app.secrets.revision
        let current = app.settings.state.debrid
        let shown = pending ?? current
        SettingsForm {
            Section {
                ForEach(DebridService.allCases, id: \.self) { service in
                    Button { pick(service) } label: { DebridRow(service: service, inUse: service == current) }
                        .listRowBackground(service == current ? Palette.accentWash : Palette.surface)
                }
            } header: {
                SectionTitle("Play through")
            } footer: {
                Text("Sources play through the one you pick. Each service keeps its own key, so switching back needs no new key.")
            }
            Section {
                AccountCard(
                    secret: shown.secret,
                    help: debridHelp(shown),
                    onChanged: { [app] in app.playback.onCredentialChanged() },
                    noun: shown.noun,
                    startEditing: pending == shown,
                    onCancel: { if pending == shown { pending = nil } }
                )
                .id(shown)
            } header: {
                SectionTitle(pending == nil ? "\(shown.label) \(shown.noun)" : "\(shown.label) \(shown.noun) · not in use yet")
            }
        }
        .settingsPage("Debrid")
        .onChange(of: pending.flatMap { app.accountChecks[$0.secret] }) { _, check in
            guard check == .ok, let service = pending else { return }
            use(service)
            pending = nil
        }
    }

    private func pick(_ service: DebridService) {
        if app.secrets.has(service.secret) {
            pending = nil
            use(service)
        } else {
            pending = service
        }
    }

    private func use(_ service: DebridService) {
        app.settings.update { var p = $0; p.debrid = service; return p }
    }
}

/// One service: a tick when it's in use, its key's state, and what a tap does.
private struct DebridRow: View {
    @Environment(AppModel.self) private var app
    let service: DebridService
    let inUse: Bool

    var body: some View {
        let hasKey = app.secrets.has(service.secret)
        let (dot, status) = state(hasKey)
        HStack(spacing: 16) {
            ZStack {
                if inUse {
                    Circle().fill(Palette.accent)
                    Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Palette.onAccent)
                } else {
                    Circle().strokeBorder(Palette.outline, lineWidth: 2)
                }
            }
            .frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 3) {
                Text(service.label).font(inUse ? .body.weight(.semibold) : .body).foregroundStyle(Palette.text)
                HStack(spacing: 6) {
                    if let dot {
                        Circle().fill(dot).frame(width: 8, height: 8)
                    } else {
                        Circle().strokeBorder(Palette.muted, lineWidth: 1.5).frame(width: 8, height: 8)
                    }
                    Text(status).font(.footnote).foregroundStyle(Palette.muted)
                }
            }
            Spacer(minLength: 8)
            Text(inUse ? "In use" : hasKey ? "Use" : "Add \(service.noun)")
                .font(inUse ? .subheadline.weight(.semibold) : .subheadline)
                .foregroundStyle(inUse || !hasKey ? Palette.accent : Palette.muted)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(inUse ? .isSelected : [])
    }

    private func state(_ hasKey: Bool) -> (Color?, String) {
        guard hasKey else { return (nil, "No \(service.noun) yet") }
        switch app.accountChecks[service.secret] {
        case .ok: return (Palette.ok, "Connected")
        case .checking: return (Palette.accent, "Checking…")
        case .failed: return (Palette.error, "Check failed")
        case nil: return (Palette.accent, "\(service.noun.prefix(1).uppercased())\(service.noun.dropFirst()) saved")
        }
    }
}

private extension DebridService {
    /// What the service calls its key.
    var noun: String { self == .realDebrid ? "token" : "key" }
}

private struct TmdbPage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        SettingsForm {
            Section {
                AccountCard(
                    secret: .tmdb,
                    help: "Paste your API Key or API Read Access Token from themoviedb.org/settings/api. Either works.",
                    onChanged: { [app] in app.tmdbChanged() },
                    noun: "key"
                )
            } footer: {
                Text("Once added, TMDB runs Home, Movies, Shows and Search, and matches the videos in your folder. It adds Trending, Top rated, cast, More like this and more filters. To browse with Cinemeta first instead, change it in Catalog and sources. This product uses the TMDB API but is not endorsed or certified by TMDB.")
            }
        }
        .settingsPage("TMDB")
    }
}

private struct OpenSubtitlesPage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let _ = app.secrets.revision
        SettingsForm {
            Section {
                AccountCard(
                    secret: .openSubtitlesKey,
                    help: "Finds subtitles from the player when a video has none in your language. Uses your own free API key, from API consumers in your opensubtitles.com profile.",
                    onChanged: { [app] in app.openSubtitles.reset() },
                    noun: "key"
                )
            }
            if app.secrets.has(.openSubtitlesKey) {
                Section {
                    LoginCard()
                } header: {
                    SectionTitle("Sign in")
                }
            }
        }
        .settingsPage("OpenSubtitles")
    }
}

private struct SubtitlesPage: View {
    var body: some View {
        SettingsForm { SubtitlesSection() }.settingsPage("Subtitles and audio")
    }
}

private struct CatalogPage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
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

private struct AboutPage: View {
    var body: some View {
        SettingsForm { Section { AboutCard() } }.settingsPage("About The Den")
    }
}

/// A Settings page's form: rows on Filora's own surface colour.
struct SettingsForm<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        Form { content().listRowBackground(Palette.surface) }
    }
}

extension View {
    /// The look every Settings page shares.
    func settingsPage(_ title: String) -> some View {
        formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background(Palette.background)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }
}

@MainActor func settingsBinding<T>(_ app: AppModel, _ key: WritableKeyPath<Prefs, T>) -> Binding<T> {
    Binding(
        get: { app.settings.state[keyPath: key] },
        set: { value in app.settings.update { var p = $0; p[keyPath: key] = value; return p } }
    )
}

private func debridSecret(_ prefs: Prefs) -> Secret {
    prefs.debrid.secret
}

private func debridHelp(_ service: DebridService) -> String {
    switch service {
    case .realDebrid: return "Get your token at real-debrid.com/apitoken, then paste it here."
    case .allDebrid: return "Create an API key at alldebrid.com/apikeys, then paste it here."
    case .torBox: return "Copy your API key from torbox.app/settings, then paste it here."
    }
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
                HStack {
                    Text("\(i + 1)").foregroundStyle(Palette.muted).frame(width: 22)
                    Text(name(code))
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
                    StyleTile(style: style, selected: prefs.subtitleStyle == style) { update { $0.subtitleStyle = style } }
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
        NavigationStack {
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

/// A picture-like tile that shows the subtitle style it selects.
private struct StyleTile: View {
    let style: SubtitleStyle
    let selected: Bool
    let action: () -> Void

    var body: some View {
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
