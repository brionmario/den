// Who's watching: the profiles, shown when the app opens with more than one and from the profile menu.
import KinemaServices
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

/// A profile's name, animal and theme.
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
                                        Image(systemName: a.symbol).font(.system(size: 22)).foregroundStyle(a == profile.avatar ? Palette.accent : Palette.muted)
                                            .frame(width: 52, height: 52).background(Palette.surfaceHigh, in: Circle())
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 6)
                    } header: { SectionTitle("Animal") }
                    Section {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 54), spacing: 12)], spacing: 12) {
                            ForEach(AppTheme.allCases, id: \.self) { t in
                                WithPerceptionTracking {
                                    choice(t.label, selected: t == profile.theme) { profile.theme = t } content: {
                                        Circle().fill(LinearGradient(colors: [Color(hex: t.colors.accent), Color(hex: t.colors.mid), Color(hex: t.colors.wall)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                            .frame(width: 52, height: 52)
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 6)
                    } header: { SectionTitle("Theme · \(profile.theme.label)") }
                    if saved, profile.id != ProfileStore.firstId, profile.id != app.profiles.state.currentId {
                        Section {
                            Button("Delete profile", role: .destructive) { removing = true }
                        }
                    }
                }
                .settingsPage(saved ? "Edit profile" : "New profile")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { app.saveProfile(profile); dismiss() }.disabled(!named)
                    }
                }
                .confirmationDialog("Delete \(profile.name)?", isPresented: $removing, titleVisibility: .visible) {
                    Button("Delete profile", role: .destructive) { app.profiles.remove(profile.id); dismiss() }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Its watchlist, history and place in each title are deleted for good.")
                }
            }
            .tint(Palette.accent)
            .compatPresentationBackground(Palette.background)
            .onAppear { if !saved { naming = true } }
        }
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
                            Label(p.name, systemImage: p.avatar.symbol)
                        }
                    }
                }
            }
            Section {
                Button { app.choosingProfile = true } label: { Label("Profiles", systemImage: "person.2") }
                Button { app.openSettings(.theme) } label: { Label("Theme", systemImage: "paintpalette") }
                Button { app.openSettings() } label: { Label(needsSetup ? "Finish setting up" : "Settings", systemImage: "gearshape") }
            }
        }
    }
}
