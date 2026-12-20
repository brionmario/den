// Connecting to the viewer's own folder: start the server, pick the computer, type its code.
import KinemaCore
import KinemaServices
import SwiftUI
import Perception

struct FolderPage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        WithPerceptionTracking {
            if app.folder.connected { FolderConnected() } else { FolderSetup() }
        }
    }
}

private struct FolderSetup: View {
    /// The computer whose code is being asked for.
    private struct Place: Identifiable, Equatable {
        let name: String
        let host: String
        let port: Int
        var id: String { "\(host):\(port)" }
    }

    @State private var finder = FolderFinder()
    @State private var typed = ""
    @State private var reaching: String?
    @State private var error: String?
    @State private var place: Place?

    var body: some View {
        WithPerceptionTracking {
            SettingsForm {
                Section {
                    Text("On the computer with your videos, open The Den's server folder and double-click **Start The Den Server**. Choose your videos folder when it asks.")
                    Text("On Windows or Linux, run `python3 filora_server.py` there instead.").font(.footnote).foregroundStyle(Palette.muted)
                } header: {
                    SectionTitle("1. Start sharing")
                }
                Section {
                    ForEach(finder.found) { f in
                        WithPerceptionTracking {
                            Button { pick(f) } label: {
                                HStack(spacing: 14) {
                                    Image(systemName: "desktopcomputer").foregroundStyle(Palette.accent).frame(width: 28)
                                    Text(f.name).foregroundStyle(Palette.text)
                                    Spacer()
                                    if reaching == f.id { ProgressView() } else { Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Palette.muted) }
                                }
                            }
                        }
                    }
                    if finder.found.isEmpty {
                        HStack(spacing: 12) {
                            if !finder.blocked { ProgressView() }
                            Text(finder.blocked ? "The Den can't look on your network. Allow Local Network for it in the Settings app." : "Looking for your computer…")
                                .foregroundStyle(Palette.muted)
                        }
                    }
                    if let error { Text(error).font(.footnote).foregroundStyle(Palette.error) }
                } header: {
                    SectionTitle("2. Pick your computer")
                }
                Section {
                    HStack {
                        TextField("192.168.1.20:8642", text: $typed)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .onSubmit(reach)
                        if reaching == "typed" { ProgressView() } else { Button("Connect", action: reach).disabled(typed.isEmpty) }
                    }
                } header: {
                    SectionTitle("Not listed? Type its address")
                } footer: {
                    Text("The address is shown beside the code on your computer. Both need to be on the same network.")
                }
            }
            .settingsPage("My folder")
            .onAppear { finder.start() }
            .onDisappear { finder.stop() }
            .sheet(item: $place) { p in WithPerceptionTracking { CodeEntry(name: p.name, host: p.host, port: p.port) } }
        }
    }

    private func pick(_ f: FolderFinder.Found) {
        guard reaching == nil else { return }
        reaching = f.id
        error = nil
        Task {
            defer { reaching = nil }
            if let at = await FolderFinder.address(f.endpoint) {
                place = Place(name: f.name, host: at.host, port: at.port)
            } else {
                error = "\(f.name) didn't answer. Check that its firewall allows Python, then try again."
            }
        }
    }

    private func reach() {
        guard reaching == nil else { return }
        guard let at = FolderAddress.parse(typed) else { error = "That isn't an address. It looks like 192.168.1.20:8642."; return }
        reaching = "typed"
        error = nil
        Task {
            defer { reaching = nil }
            do {
                let info = try await FolderServer.info(host: at.host, port: at.port)
                place = Place(name: info.name, host: at.host, port: at.port)
            } catch ProviderException.network {
                error = "Nothing answered at that address. Check it, and that the server is running."
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

/// The six digits from the computer's screen; the last one sends them.
private struct CodeEntry: View {
    let name: String
    let host: String
    let port: Int

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var busy = false
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        WithPerceptionTracking {
            VStack(spacing: 22) {
                Text("Enter the code shown on \(name)").font(.title3.weight(.semibold)).foregroundStyle(Palette.text).multilineTextAlignment(.center)
                ZStack {
                    HStack(spacing: 8) {
                        let digits = Array(code)
                        ForEach(0..<6, id: \.self) { i in
                            WithPerceptionTracking {
                                Text(i < digits.count ? String(digits[i]) : " ")
                                    .font(.title.weight(.semibold).monospacedDigit()).foregroundStyle(Palette.text)
                                    .frame(width: 44, height: 56)
                                    .background(Palette.surfaceHigh, in: RoundedRectangle(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(i == digits.count && focused ? Color.white : .clear, lineWidth: 2))
                                    .padding(.trailing, i == 2 ? 10 : 0)
                            }
                        }
                    }
                    .accessibilityHidden(true)
                    // Stays enabled while connecting: a disabled field drops the keyboard for the next try.
                    TextField("", text: $code)
                        .accessibilityLabel("Code")
                        .keyboardType(.numberPad).textContentType(.oneTimeCode).focused($focused)
                        .foregroundStyle(.clear).tint(.clear)
                        .frame(width: 320, height: 56)
                }
                if busy { ProgressView() } else if let error {
                    Text(error).font(.footnote).foregroundStyle(Palette.error).multilineTextAlignment(.center)
                }
                Button("Cancel") { dismiss() }
            }
            .padding(28)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.panel)
            .compatMediumAndLarge()
            .onAppear { focused = true }
            .compatOnChange(of: code) { now in
                let digits = String(now.filter { $0.isASCII && $0.isNumber }.prefix(6))
                if digits != now { code = digits } else if digits.count == 6 { pair() } else if !digits.isEmpty { error = nil }
            }
        }
    }

    private func pair() {
        guard !busy else { return }
        busy = true
        Task {
            do {
                try await app.folder.pair(host: host, port: port, code: code)
                // With no debrid account nothing else can play, so start with the folder alone.
                dismiss()
                await app.refreshFolder(now: true)
            } catch {
                self.error = error.localizedDescription
                code = ""
                busy = false
                focused = true
            }
        }
    }
}

private struct FolderConnected: View {
    @Environment(AppModel.self) private var app
    @State private var leaving = false

    var body: some View {
        WithPerceptionTracking {
            let movies = app.folder.titles(.movie).count, shows = app.folder.titles(.series).count
            let name = app.folder.state.address?.name ?? "Your computer"
            SettingsForm {
                Section {
                    Labeled {
                        switch app.folderStatus {
                        case .idle: Text("Connected").foregroundStyle(Palette.ok)
                        case .loading: ProgressView()
                        case .failed: Text("Not reachable").foregroundStyle(Palette.error)
                        }
                    } label: {
                        IconLabel("desktopcomputer") { TwoLines(name, "\(movies) \(movies == 1 ? "movie" : "movies") · \(shows) \(shows == 1 ? "show" : "shows")") }
                    }
                    if case .failed(let message) = app.folderStatus { Text(message).font(.footnote).foregroundStyle(Palette.muted) }
                    Button("Look for new videos") { Task { await app.refreshFolder(now: true) } }.disabled(app.folderStatus == .loading)
                } footer: {
                    Text("To share a different folder, change it on the admin page.")
                }
                Section {
                    if let admin = app.folder.state.address?.admin { Link(destination: admin) { Text("Open the admin page") } }
                } header: {
                    SectionTitle("Managing it")
                } footer: {
                    Text("Folders, keys, and whether only your folder is shown are set on your computer's admin page, for every device at once.")
                }
                Section {
                    Button("Disconnect", role: .destructive) { leaving = true }
                } footer: {
                    Text("Names like \"Film (2019).mkv\" and \"Show S01E02.mkv\" get their poster and details: the title is looked up in your catalog. A name that can't be matched for certain is shown as it is. To settle one, choose its title on the admin page.")
                }
            }
            .settingsPage("My folder")
            .confirmationDialog("Disconnect from \(name)?", isPresented: $leaving, titleVisibility: .visible) {
                Button("Disconnect", role: .destructive) { app.folder.disconnect() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your files and watch progress stay. You'll need a new code to connect again.")
            }
        }
    }
}
