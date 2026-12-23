import AppKit
import ServerKit
import ServiceManagement

/// Den's icon in the menu bar, and the menu under it. It has no window and no Dock icon.
///
/// What the owner sets once stays on the admin page. Only what is needed before there is one is asked here: the first folder.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private lazy var runner = ServerRunner(script: Self.server)
    /// Opened by hand, so it shows itself once it knows how it goes. At login it stays quiet.
    private var showsItself = false

    /// server/den_server.py in the folder the app was made from, which scripts/mac-install.sh writes in Info.plist.
    private static var server: URL {
        URL(fileURLWithPath: Bundle.main.object(forInfoDictionaryKey: "DenFolder") as? String ?? "/")
            .appendingPathComponent("server/den_server.py")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        showsItself = event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue != keyAELaunchedAsLogInItem
        let icon = Bundle.main.url(forResource: "menubar", withExtension: "svg").flatMap(NSImage.init(contentsOf:))
            ?? NSImage(systemSymbolName: "play.rectangle", accessibilityDescription: nil)
        icon?.isTemplate = true
        if let size = icon?.size, size.height > 0 { icon?.size = NSSize(width: 15 * size.width / size.height, height: 15) }
        item.button?.image = icon
        menu.autoenablesItems = false
        item.menu = menu
        runner.changed = { [weak self] in self?.show($0) }
        show(runner.state)
        runner.start()
    }

    /// Opened again from Finder or Spotlight: show where it is.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openMenu()
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard runner.isRunning else { return .terminateNow }
        // Common modes, as the app waits in one of its own.
        runner.stop { sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    // MARK: The menu

    private func show(_ state: ServerState) {
        let sharing: Sharing? = if case .sharing(let s) = state { s } else { nil }
        item.button?.appearsDisabled = sharing == nil
        item.button?.setAccessibilityLabel("Den, \(Self.status(state).words)")
        fill(state)
        guard showsItself else { return }
        switch state {
        case .stopped, .starting, .stopping: return
        case .problem(.noFolder):
            showsItself = false
            DispatchQueue.main.async { self.chooseFolder() }
        case .sharing, .problem:
            showsItself = false
            openMenu()
        }
    }

    private func openMenu() {
        // After this event: the menu holds up everything until it closes.
        DispatchQueue.main.async { self.item.button?.performClick(nil) }
    }

    private static func status(_ state: ServerState) -> (words: String, color: NSColor) {
        switch state {
        case .stopped: ("Stopped", .tertiaryLabelColor)
        case .starting: ("Starting…", .systemYellow)
        case .stopping: ("Stopping…", .systemYellow)
        case .sharing: ("Running", .systemGreen)
        case .problem(.noFolder): (Problem.noFolder.title, .systemYellow)
        case .problem(let problem): (problem.title, .systemRed)
        }
    }

    private func fill(_ state: ServerState) {
        menu.removeAllItems()
        let status = Self.status(state)
        add(HeaderRow(status: status.words, color: status.color))
        menu.addItem(.separator())

        switch state {
        case .sharing(let s):
            add(DetailsRow(rows: [("Pairing code", s.spacedCode), ("Address", "\(s.address):\(s.port)"), ("Sharing", s.summary)]))
            menu.addItem(.separator())
            if s.mustChange {
                add(NoteRow(words: "Choose an admin password. Until you do, it is admin / admin."))
            }
            add("Open Admin Page", "a", s.mustChange ? "exclamationmark.triangle" : "slider.horizontal.3") { Self.open(s.admin) }
            add("Open Den in Browser", "o", "play.rectangle") { Self.open(s.page) }
            add("Copy Pairing Code", "c", "doc.on.doc") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(s.code, forType: .string)
            }
            menu.addItem(.separator())
            add("Stop Server", "s", "stop.fill") { [runner] in runner.stop() }
            add(s.restart ? "Restart to Use the New Port" : "Restart Server", "r", "arrow.clockwise") { [runner] in runner.restart() }
        case .problem(let problem):
            add(NoteRow(words: problem.words))
            switch problem {
            case .noFolder:
                add("Choose Folder…", "", "folder") { [weak self] in self?.chooseFolder() }
            case .missingFolder(_, let only):
                add("Try Again", "r", "arrow.clockwise") { [runner] in runner.start() }
                // Choosing here replaces them all, so not when others are shared too.
                if only { add("Choose Another Folder…", "", "folder") { [weak self] in self?.chooseFolder() } }
            case .portTaken(let port):
                add("Try Again", "r", "arrow.clockwise") { [runner] in runner.start() }
                if port < 65535 { add("Use Port \(String(port + 1))", "", "network") { [runner] in runner.start(["--port", String(port + 1)]) } }
            case .noPython:
                add("Get Python…", "", "arrow.down.circle") { Self.open(URL(string: "https://www.python.org/downloads/macos/")) }
                add("Try Again", "r", "arrow.clockwise") { [runner] in runner.start() }
            case .alreadyRunning, .noServer, .failed:
                add("Try Again", "r", "arrow.clockwise") { [runner] in runner.start() }
            }
        case .stopped:
            add("Start Server", "s", "play.fill") { [runner] in runner.start() }
        case .starting:
            add("Stop Server", "s", "stop.fill") { [runner] in runner.stop() }
        case .stopping:
            add("Start Server", "s", "play.fill", enabled: false) {}
        }

        menu.addItem(.separator())
        let login = add("Open at Login", "", nil) { [weak self] in self?.switchLogin() }
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        add("Quit Den", "q", nil) { NSApp.terminate(nil) }
    }

    @discardableResult
    private func add(_ title: String, _ key: String, _ symbol: String?, enabled: Bool = true, _ action: @escaping () -> Void) -> NSMenuItem {
        let row = ActionItem(title, key, action)
        row.isEnabled = enabled
        row.image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
        menu.addItem(row)
        return row
    }

    private func add(_ row: some MenuRow) {
        let item = NSMenuItem()
        item.view = row.hosted
        menu.addItem(item)
    }

    // MARK: What it does

    private static func open(_ url: URL?) {
        if let url { NSWorkspace.shared.open(url) }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = "Which folder of videos should Den play from?"
        panel.prompt = "Share"
        panel.directoryURL = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        showsItself = true  // The code to type in Den comes next.
        runner.start(["--folder", folder.path])
    }

    private func switchLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            // Turned off in System Settings, where only the owner can turn it on.
            SMAppService.openSystemSettingsLoginItems()
        }
        if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        fill(runner.state)
    }
}

/// A menu item that runs a closure.
private final class ActionItem: NSMenuItem {
    private let run: () -> Void

    init(_ title: String, _ key: String, _ run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(chosen), keyEquivalent: key)
        target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    @objc private func chosen() { run() }
}
