// swift-tools-version: 5.9
import PackageDescription

// Local package for the iPhone app and the share extension.
//
// The Mac menu bar target does not depend on this package. Its HistoryStore
// and AuthManager stay where they are so the Mac build Carey is testing does
// not change. A later change can point the Mac target here. The types below
// already decode the Mac JSON keys (`content`, `timestamp`) so that move
// does not need a second file format.
let package = Package(
    name: "ClipboardCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "ClipboardCore", targets: ["ClipboardCore"]),
        // Auth is a separate product so the share extension does not link
        // LocalAuthentication. The extension only writes history.
        .library(name: "ClipboardAuth", targets: ["ClipboardAuth"])
    ],
    targets: [
        .target(name: "ClipboardCore"),
        .target(name: "ClipboardAuth", dependencies: ["ClipboardCore"]),
        .testTarget(name: "ClipboardCoreTests", dependencies: ["ClipboardCore"])
    ]
)
