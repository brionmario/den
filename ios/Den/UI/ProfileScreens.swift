// Who's watching: the profiles, shown when the app opens with more than one and from the profile menu.
import DenServices
import SwiftUI
import Perception

struct WhoScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.verticalSizeClass) private var heightClass
    @State private var editing = false
    @State private var draft: Profile?

    var body: some View {
        WithPerceptionTracking {
            let state = app.profiles.state
            // A phone on its side has no room for the logo.
            let low = heightClass == .compact
            VStack(spacing: 0) {
                if !low { DenLogo(width: 84).padding(.top, 36) }
                Spacer(minLength: low ? 12 : 24)
                Text(editing ? "Edit profiles" : "Who's watching?")
                    .font(.largeTitle.bold()).foregroundStyle(Palette.text)
                    .accessibilityAddTraits(.isHeader)
                ScrollView {
                    CenteredWrap(spacing: 24) {
                        ForEach(state.profiles) { p in
                            WithPerceptionTracking {
                                tile(p.name) { AvatarTile(profile: p, size: 104).overlay { if editing { pencil } } } action: {
                                    if editing { draft = p } else { app.use(p.id) }
                                }
                                .accessibilityLabel(editing ? "Edit \(p.name)" : p.name)
                            }
                        }
                        tile("Add") {
                            Image(systemName: "plus").font(.system(size: 34, weight: .medium)).foregroundStyle(Palette.text)
                                .frame(width: 104, height: 104).glass(RoundedRectangle(cornerRadius: 27))
                        } action: { draft = app.profiles.draft() }
                        .accessibilityLabel("Add profile")
                    }
                    .padding(.vertical, low ? 18 : 32)
                    .frame(maxWidth: 620)
                    .frame(maxWidth: .infinity)
                }
                .compatBounceBasedOnSize()
                .frame(maxHeight: 430)
                Spacer(minLength: low ? 8 : 24)
                Button { withAnimation(.easeOut(duration: 0.2)) { editing.toggle() } } label: {
                    Label(editing ? "Done" : "Edit profiles", systemImage: editing ? "checkmark" : "pencil").modifier(GlassChip())
                }
                .buttonStyle(.plain)
                .padding(.bottom, low ? 12 : 28)
            }
            .padding(.horizontal, Spacing.page)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                ZStack {
                    Palette.background
                    RadialGradient(colors: [Palette.track.opacity(0.85), Palette.track.opacity(0)], center: .top, startRadius: 0, endRadius: 620)
                }
                .ignoresSafeArea()
            }
            .sheet(item: $draft) { item in WithPerceptionTracking { ProfileEditor(profile: item) } }
        }
    }

    private var pencil: some View {
        RoundedRectangle(cornerRadius: 27).fill(.black.opacity(0.45))
            .overlay { Image(systemName: "pencil").font(.system(size: 30, weight: .semibold)).foregroundStyle(.white) }
    }

    private func tile(_ name: String, @ViewBuilder picture: () -> some View, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 12) {
                picture()
                Text(name).font(.headline).foregroundStyle(Palette.text).lineLimit(1).frame(width: 116)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }
}

/// Children in centred lines; on iPadOS 15, which has no custom layouts, a grid of the same tiles.
private struct CenteredWrap<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        WithPerceptionTracking {
            if #available(iOS 16, *) {
                WrapCentered(spacing: spacing) { content }
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: spacing)], spacing: spacing) { content }
            }
        }
    }
}

/// Children in centred lines, as many on each as fit.
@available(iOS 16, *)
private struct WrapCentered: Layout {
    let spacing: CGFloat

    private func lines(_ width: CGFloat, _ sizes: [CGSize]) -> [[Int]] {
        var out: [[Int]] = [[]], x: CGFloat = 0
        for (i, s) in sizes.enumerated() {
            if x > 0, x + s.width > width { out.append([]); x = 0 }
            out[out.count - 1].append(i)
            x += s.width + spacing
        }
        return out
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let width = proposal.width ?? 620
        let rows = lines(width, sizes).map { $0.map { sizes[$0].height }.max() ?? 0 }
        return CGSize(width: width, height: rows.reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        var y = bounds.minY
        for line in lines(bounds.width, sizes) {
            let total = line.map { sizes[$0].width }.reduce(0, +) + spacing * CGFloat(max(line.count - 1, 0))
            var x = bounds.midX - total / 2
            for i in line {
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sizes[i]))
                x += sizes[i].width + spacing
            }
            y += (line.map { sizes[$0].height }.max() ?? 0) + spacing
        }
    }
}

/// A profile's name, animal and accent colour.
struct ProfileEditor: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State var profile: Profile
    @State private var removing = false
    @FocusState private var naming: Bool

    private var saved: Bool { app.profiles.state.profiles.contains { $0.id == profile.id } }
    private var named: Bool { !profile.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        WithPerceptionTracking {
            PlainStack {
                SettingsForm {
                    Section {
                        VStack(spacing: 18) {
                            AvatarTile(profile: profile, size: 112)
                            TextField("Name", text: $profile.name)
                                .font(.title2.weight(.semibold)).multilineTextAlignment(.center)
                                .textContentType(.givenName).submitLabel(.done).focused($naming)
                                .compatOnChange(of: profile.name) { new in
                                    if new.count > ProfileStore.nameLimit { profile.name = String(new.prefix(ProfileStore.nameLimit)) }
                                }
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                    }
                    Section {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 54), spacing: 12)], spacing: 12) {
                            ForEach(Avatar.allCases, id: \.self) { a in
                                WithPerceptionTracking {
                                    choice(a.label, selected: a == profile.avatar) { profile.avatar = a } content: {
                                        AnimalFace(avatar: a).frame(width: 52, height: 52).background(a.gradient, in: Circle())
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 6)
                    } header: { SectionTitle("Animal") }
                    accents
                    if profile.id == app.profiles.state.currentId, app.account.state.rules.private { MoreOptions() }
                    if app.removable(profile.id) {
                        Section {
                            Button("Remove this profile", role: .destructive) { removing = true }
                        }
                    }
                }
                .settingsPage(saved ? "Edit profile" : "New profile")
                .sheetBar(done: "Save", ready: named, cancel: { dismiss() }) { app.saveProfile(profile); dismiss() }
                .confirmationDialog("Remove \(profile.name)?", isPresented: $removing, titleVisibility: .visible) {
                    Button("Remove", role: .destructive) { app.profiles.remove(profile.id); dismiss() }
                    Button("Keep", role: .cancel) {}
                } message: {
                    Text("Their watchlist, history and place in each title go too, on every device. This can’t be undone.")
                }
            }
            .tint(Palette.accent)
            .compatPresentationBackground(Palette.background)
            .onAppear { if !saved { naming = true } }
        }
    }

    /// Big circles across the page. Ink's is its near-black ground, as its accent is white.
    private var accents: some View {
        Section {
            HStack(alignment: .top, spacing: 8) {
                ForEach(Accent.allCases, id: \.self) { a in
                    WithPerceptionTracking {
                        let c = AppTheme.default.colors(a), on = a == profile.accent
                        Button { profile.accent = a } label: {
                            VStack(spacing: 8) {
                                Circle()
                                    .fill(LinearGradient(colors: a == .ink ? [Color(hex: c.background)] : [Color(hex: c.accent), Color(hex: c.mid)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .overlay(Circle().stroke(Palette.outline, lineWidth: 1))
                                    .padding(5)
                                    .overlay(Circle().strokeBorder(on ? Palette.accent : .clear, lineWidth: 3))
                                Text(a.label).font(.footnote.weight(on ? .semibold : .regular)).foregroundStyle(on ? Palette.text : Palette.muted)
                                    .lineLimit(1).minimumScaleFactor(0.7)
                            }
                            .frame(maxWidth: 88)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityLabel(a.label)
                        .accessibilityAddTraits(on ? .isSelected : [])
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            .listRowBackground(Color.clear)
        } header: { SectionTitle("Accent colour") }
    }

    private func choice(_ label: String, selected: Bool, pick: @escaping () -> Void, @ViewBuilder content: () -> some View) -> some View {
        Button(action: pick) {
            content().padding(3).overlay(Circle().stroke(selected ? Palette.accent : .clear, lineWidth: 2.5))
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The end of a private profile: its password shows what it keeps. Nothing here says so until it is typed, and the
/// computer checks it. The words stay plain on purpose. Each switch counts at once, as switches do in iOS.
private struct MoreOptions: View {
    @Environment(AppModel.self) private var app
    @State private var asking = false

    var body: some View {
        WithPerceptionTracking {
            let state = app.account.state
            Section {
                Toggle("More options", isOn: Binding(get: { asking || state.open }, set: turn))
                    .tint(Palette.mid)
                    .sheet(isPresented: $asking) { WithPerceptionTracking { PasswordSheet() } }
                if state.open {
                    part("Last watched", "Continue watching, and your place in each video.", state.showing.history) { $0.history = $1 }
                    part("Downloads", "What you asked for, and how it is coming along.", state.showing.downloads) { $0.downloads = $1 }
                    part("Searches", "Your last few searches.", state.showing.searches) { $0.searches = $1 }
                }
            }
        }
    }

    private func part(_ name: String, _ about: String, _ now: Bool, _ set: @escaping (inout Account.Showing, Bool) -> Void) -> some View {
        Toggle(isOn: Binding(get: { now }, set: { next in app.showInAccount { set(&$0, next) } })) {
            TwoLines(name, about)
        }
        .tint(Palette.mid)
    }

    /// Without the right password the switch goes back by itself when the sheet closes.
    private func turn(_ next: Bool) {
        if next { asking = true } else { app.closeAccount() }
    }
}

/// Asks for the password on a page of its own, so its tick can't be taken for the profile's. It closes once the password is right.
private struct PasswordSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var visible = false
    @State private var problem: String?
    @State private var busy = false
    @FocusState private var typing: Bool

    var body: some View {
        WithPerceptionTracking {
            PlainStack {
                SettingsForm {
                    Section {
                        HStack {
                            Group {
                                if visible {
                                    TextField("Password", text: $password).textContentType(.password)
                                        .textInputAutocapitalization(.never).disableAutocorrection(true)
                                } else {
                                    SecureField("Password", text: $password)
                                }
                            }
                            .focused($typing).submitLabel(.done).onSubmit(submit)
                            Button(action: look) {
                                Image(systemName: visible ? "eye.slash" : "eye").foregroundStyle(Palette.muted)
                                    .frame(width: 44, height: 44).contentShape(Rectangle())
                            }
                            .buttonStyle(PressStyle())
                            .accessibilityLabel(visible ? "Hide password" : "Show password")
                        }
                    } footer: {
                        if let problem { Text(problem).foregroundStyle(Palette.error) }
                    }
                }
                .settingsPage("More options")
                .sheetBar(done: "Continue", ready: !busy && !password.isEmpty, cancel: { dismiss() }, finish: submit)
            }
            .tint(Palette.accent)
            .compatPresentationBackground(Palette.background)
            .onAppear { typing = true }
        }
    }

    /// Shows or hides what was typed. It is another box each time, so the keyboard has to follow.
    private func look() {
        let was = typing
        visible.toggle()
        if was { DispatchQueue.main.async { typing = true } }
    }

    private func submit() {
        guard !busy, !password.isEmpty else { return }
        busy = true
        visible = false
        Task {
            problem = await app.openAccount(password)
            password = ""
            busy = false
            if problem == nil { dismiss() } else { typing = true }
        }
    }
}

/// The profile menu's rows: the others to switch to, then editing and Settings.
struct ProfileMenu: View {
    let needsSetup: Bool
    @Environment(AppModel.self) private var app

    var body: some View {
        WithPerceptionTracking {
            let state = app.profiles.state
            Section {
                ForEach(state.profiles) { p in
                    WithPerceptionTracking {
                        Toggle(isOn: Binding(get: { p.id == state.currentId }, set: { _ in if p.id != state.currentId { app.use(p.id) } })) {
                            Label { Text(p.name) } icon: { p.avatar.menuIcon }
                        }
                    }
                }
            }
            Section {
                Button { app.choosingProfile = true } label: { Label("Profiles", systemImage: "person.2") }
                Button { app.editing = state.current } label: { Label("Edit profile", systemImage: "pencil") }
                Button { app.openSettings() } label: { Label(needsSetup ? "Finish setting up" : "Settings", systemImage: "gearshape") }
            }
        }
    }
}
