// swift-tools-version:6.0
// Plutus: the window for the native Wealthfolio (Gaia RFC-006 §14; spec docs/specs/g6-07-plutus-app.md).
// PlutusCore holds everything that is not AppKit or WebKit, so `swift test` covers it; Plutus is the app.
// Built and laid out as Plutus.app by build.sh (no Xcode project).
import PackageDescription

let package = Package(
    name: "Plutus",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Plutus", targets: ["Plutus"])],
    targets: [
        .target(name: "PlutusCore"),
        .executableTarget(name: "Plutus", dependencies: ["PlutusCore"]),
        .testTarget(name: "PlutusCoreTests", dependencies: ["PlutusCore"]),
    ]
)
