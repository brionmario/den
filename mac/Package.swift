// swift-tools-version: 5.10
import PackageDescription

// Den for the Mac: a menu in the menu bar that runs server/den_server.py.
// scripts/mac-install.sh makes the app out of it.
let package = Package(
    name: "DenServer",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "ServerKit"),
        .executableTarget(name: "DenServer", dependencies: ["ServerKit"]),
        .testTarget(name: "ServerKitTests", dependencies: ["ServerKit"]),
    ]
)
