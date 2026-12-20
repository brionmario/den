// Key and login cards, from SettingsScreen.kt's AccountCard and LoginCard at 5570daf.
// On iPad a key is pasted straight into the field; the TV's phone page isn't needed.
import KinemaCore
import KinemaServices
import SwiftUI

/// One key: its state (Not connected / Checking / Connected / Check failed), a field to paste it,
/// and Remove. A saved key not checked yet is checked when the card appears; the result is kept
/// in `AppModel.accountChecks`, which the Settings list shows too.
struct AccountCard: View {
    let secret: Secret
    let help: String
    var onChanged: @MainActor () -> Void = {}
    var noun = "token"
    var title: String? = nil
    /// Open with the token box showing, as when a service without a key is picked.
    var startEditing = false
    var onCancel: @MainActor () -> Void = {}

    @Environment(AppModel.self) private var app
    @State private var saved = false
    @State private var editing = false
    @State private var draft = ""
    @State private var show = false
    @State private var error: String?
    @State private var attempt = 0
    @State private var loaded = false

    var body: some View {
        let (dot, headline, detail) = status
        VStack(alignment: .leading, spacing: 12) {
            if let title { Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.muted) }
            HStack(spacing: 14) {
                Circle().fill(dot).frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(headline).font(.headline).foregroundStyle(Palette.text)
                    Text(detail).font(.footnote).foregroundStyle(Palette.muted).lineLimit(3)
                }
                Spacer(minLength: 8)
                if !editing {
                    Button(saved ? "Replace \(noun)" : "Add \(noun)") { editing = true; draft = ""; error = nil }
                        .buttonStyle(.bordered)
                    if case .failed = app.accountChecks[secret] {
                        Button("Check again") { attempt += 1 }.buttonStyle(.bordered)
                    }
                    if saved {
                        Button("Remove", role: .destructive) {
                            app.secrets.set(secret, nil)
                            app.accountChecks[secret] = nil
                            onChanged()
                            saved = false
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            if editing {
                VStack(alignment: .leading, spacing: 8) {
                    Text(secret.label).font(.subheadline).foregroundStyle(Palette.muted)
                    HStack(spacing: 8) {
                        Group {
                            if show {
                                TextField("Paste or type the \(noun)", text: $draft)
                            } else {
                                SecureField("Paste or type the \(noun)", text: $draft)
                            }
                        }
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.body.monospaced())
                        .padding(10)
                        .background(Palette.surfaceHigh, in: RoundedRectangle(cornerRadius: 8))
                        .onSubmit(save)
                        Button { show.toggle() } label: { Image(systemName: show ? "eye.slash" : "eye") }
                            .accessibilityLabel(show ? "Hide" : "Show")
                    }
                    if let error { Text(error).font(.footnote).foregroundStyle(Palette.error) }
                    HStack(spacing: Spacing.buttons) {
                        Button("Save and check", action: save).buttonStyle(.borderedProminent).foregroundStyle(Palette.onAccent)
                        Button("Cancel") { editing = false; draft = ""; onCancel() }.buttonStyle(.bordered)
                    }
                }
            }
            Text(help).font(.footnote).foregroundStyle(Palette.muted)
        }
        .padding(.vertical, 6)
        .onAppear {
            if !loaded {
                loaded = true
                saved = app.secrets.has(secret)
                if startEditing && !saved { editing = true }
            }
        }
        .task(id: "\(saved)#\(attempt)") { await runCheck() }
    }

    private var status: (Color, String, String) {
        let cap = noun.prefix(1).uppercased() + noun.dropFirst()
        guard saved else { return (Palette.muted, "Not connected", "No \(noun) on this device yet.") }
        switch app.accountChecks[secret] {
        case .checking: return (Palette.accent, "Checking…", "\(cap) saved on this device.")
        case .ok: return (Palette.ok, "Connected", "\(cap) saved on this device · checked just now")
        case .failed(let message): return (Palette.error, "Check failed", message)
        case nil: return (Palette.accent, "\(cap) saved", "Saved on this device.")
        }
    }

    private func save() {
        let value = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else {
            error = "Type the \(noun) first."
            return
        }
        app.secrets.set(secret, value)
        onChanged()
        draft = ""
        editing = false
        saved = true
        attempt += 1
    }

    /// Checks on appear only when nothing is known yet; after a save or Check again, always.
    private func runCheck() async {
        guard saved, attempt > 0 || app.accountChecks[secret] == nil else { return }
        await app.checkAccount(secret)
    }
}

/// OpenSubtitles sign-in: optional, but downloads need it once the anonymous allowance runs out.
struct LoginCard: View {
    @Environment(AppModel.self) private var app
    @State private var saved = false
    @State private var result: AccountCheck?
    @State private var allowance: String?
    @State private var editing = false
    @State private var user = ""
    @State private var password = ""
    @State private var error: String?
    @State private var attempt = 0
    @State private var loaded = false

    var body: some View {
        let (dot, headline, detail) = status
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Circle().fill(dot).frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(headline).font(.headline).foregroundStyle(Palette.text)
                    Text(detail).font(.footnote).foregroundStyle(Palette.muted).lineLimit(3)
                }
                Spacer(minLength: 8)
                if !editing {
                    Button(saved ? "Change login" : "Sign in") { editing = true; error = nil }.buttonStyle(.bordered)
                    if case .failed = result { Button("Try again") { attempt += 1 }.buttonStyle(.bordered) }
                    if saved {
                        Button("Sign out", role: .destructive) {
                            app.secrets.set(.openSubtitlesUser, nil)
                            app.secrets.set(.openSubtitlesPassword, nil)
                            app.openSubtitles.reset()
                            saved = false
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            if editing {
                VStack(alignment: .leading, spacing: 8) {
                    TextField("OpenSubtitles username", text: $user)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(10)
                        .background(Palette.surfaceHigh, in: RoundedRectangle(cornerRadius: 8))
                    SecureField("OpenSubtitles password", text: $password)
                        .textContentType(.password)
                        .padding(10)
                        .background(Palette.surfaceHigh, in: RoundedRectangle(cornerRadius: 8))
                        .onSubmit(save)
                    if let error { Text(error).font(.footnote).foregroundStyle(Palette.error) }
                    HStack(spacing: Spacing.buttons) {
                        Button("Sign in", action: save).buttonStyle(.borderedProminent).foregroundStyle(Palette.onAccent)
                        Button("Cancel") { editing = false; password = "" }.buttonStyle(.bordered)
                    }
                }
            }
        }
        .padding(.vertical, 6)
        .onAppear {
            if !loaded {
                loaded = true
                saved = app.secrets.has(.openSubtitlesUser) && app.secrets.has(.openSubtitlesPassword)
            }
        }
        .task(id: "\(saved)#\(attempt)") { await runCheck() }
    }

    private var status: (Color, String, String) {
        guard saved else { return (Palette.muted, "Not signed in", "Optional. Signing in raises the daily download allowance.") }
        switch result {
        case .checking: return (Palette.accent, "Signing in…", "Login saved on this device.")
        case .ok: return (Palette.ok, "Signed in", allowance ?? "Login saved on this device.")
        case .failed(let message): return (Palette.error, "Sign-in failed", message)
        case nil: return (Palette.accent, "Login saved", "Saved on this device.")
        }
    }

    private func save() {
        let name = String(user.trimmingCharacters(in: .whitespacesAndNewlines).prefix(256))
        guard !name.isEmpty, !password.isEmpty else {
            error = "Type both the username and the password."
            return
        }
        app.secrets.set(.openSubtitlesUser, name)
        app.secrets.set(.openSubtitlesPassword, String(password.prefix(256)))
        app.openSubtitles.reset()
        password = ""
        editing = false
        saved = true
        attempt += 1
    }

    private func runCheck() async {
        guard saved else {
            result = nil
            return
        }
        result = .checking
        do {
            let a = try await app.openSubtitles.checkLogin(fresh: attempt > 0)
            if let remaining = a.remaining, let allowed = a.allowed {
                allowance = "\(remaining) of \(allowed) downloads left today."
            } else if let remaining = a.remaining {
                allowance = "\(remaining) downloads left today."
            } else {
                allowance = nil
            }
            if !Task.isCancelled { result = .ok }
        } catch is CancellationError {
        } catch {
            if !Task.isCancelled { result = .failed(error.localizedDescription.isEmpty ? "OpenSubtitles didn't accept it." : error.localizedDescription) }
        }
    }
}
