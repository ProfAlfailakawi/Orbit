// swift-tools-version:5.9
// Unit tests for the native screens' logic: the kit (cookies/session, JSON decoding, cache), the page's data models,
// and the web's own phrases (last check, spans, add-form checks, monogram hue) against values the web code produces.
// The sources are symlinks to the app's own files, so the tests run the code that ships.
// Run: cd apple/NativeTests && swift test
import PackageDescription

let package = Package(
    name: "NativeCore",
    platforms: [.macOS(.v13), .iOS(.v16)],
    targets: [
        .target(name: "NativeKit", path: "Sources/NativeKit"),
        .target(name: "OrbitLogic", path: "Sources/OrbitLogic"),
        // What the iPhone hands the Apple Watch and what the watch makes of it (apple/WatchKit/Sources/Core with apple/watch/Shared).
        .target(name: "WatchLogic", path: "Sources/WatchLogic"),
        .testTarget(name: "NativeCoreTests", dependencies: ["NativeKit", "OrbitLogic", "WatchLogic"], path: "Tests/NativeCoreTests",
                    exclude: ["orbit-live-contract.json"]),
    ]
)
