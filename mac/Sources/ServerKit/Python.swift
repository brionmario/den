import Foundation

/// The Python that runs the server. An app doesn't get the PATH a Terminal window has, so it looks in the usual places.
public enum Python {
    static let folders = ["/opt/homebrew/bin", "/usr/local/bin", "/Library/Frameworks/Python.framework/Versions/Current/bin"]
    /// Apple's own, but only where it is really installed: the one in /usr/bin asks to install Xcode's tools otherwise.
    static let apple = ["/Library/Developer/CommandLineTools/usr/bin", "/Applications/Xcode.app/Contents/Developer/usr/bin"]

    public static func find(in places: [String]? = nil) -> URL? {
        (places ?? folders + apple).map { URL(fileURLWithPath: $0).appendingPathComponent("python3") }.first(where: isNewEnough)
    }

    static func isNewEnough(_ python: URL) -> Bool {
        guard FileManager.default.isExecutableFile(atPath: python.path) else { return false }
        let check = Process()
        check.executableURL = python
        check.arguments = ["-I", "-c", "import sys; sys.exit(sys.version_info < (3, 9))"]
        check.standardInput = FileHandle.nullDevice
        check.standardOutput = FileHandle.nullDevice
        check.standardError = FileHandle.nullDevice
        guard (try? check.run()) != nil else { return false }
        check.waitUntilExit()
        return check.terminationStatus == 0
    }

    /// The server's own scripts look for programs too, such as the ones Homebrew installs.
    static func environment(_ own: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        var env = own
        let path = (own["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin").split(separator: ":").map(String.init)
        env["PATH"] = (folders.filter { !path.contains($0) } + path).joined(separator: ":")
        env["PYTHONUTF8"] = "1"
        return env
    }
}
