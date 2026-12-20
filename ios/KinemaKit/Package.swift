// swift-tools-version: 6.1
import PackageDescription

// Rules and services for Kinema on iPad, ported from the Android app's
// model/, core/, providers/ and data/ (see docs/upstream.md). No UI here, so
// `swift test` runs on the Mac.
let package = Package(
    name: "KinemaKit",
    platforms: [.iOS(.v15), .macOS("14.4")],
    products: [
        .library(name: "KinemaCore", targets: ["KinemaCore"]),
        .library(name: "KinemaServices", targets: ["KinemaServices"]),
    ],
    // Observation for iPadOS 15: the same tracking as Apple's on iOS 17 and later, its own before.
    dependencies: [
        .package(url: "https://github.com/pointfreeco/swift-perception", from: "2.0.12"),
    ],
    targets: [
        // Plain rules: models, release parsing, file choice, ranking, episodes, tracks. Foundation only.
        .target(name: "KinemaCore"),
        // Providers (Cinemeta, TMDB, indexers, debrid, IntroDB, OpenSubtitles) and the data layer.
        .target(name: "KinemaServices", dependencies: ["KinemaCore", .product(name: "Perception", package: "swift-perception")]),
        .testTarget(name: "KinemaCoreTests", dependencies: ["KinemaCore"]),
        .testTarget(name: "KinemaServicesTests", dependencies: ["KinemaServices"]),
    ],
    swiftLanguageModes: [.v6]
)
