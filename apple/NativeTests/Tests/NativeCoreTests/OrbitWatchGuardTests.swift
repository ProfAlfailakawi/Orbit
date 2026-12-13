import XCTest

/// What must never reach Orbit's wrist, scanned over every shipped file of the watch app, its widgets, the shared kit and the
/// iPhone's sender (the scan is `WatchGuard`, the kit's own file, copied here byte for byte).
final class OrbitWatchGuardTests: XCTestCase {
    private let apple: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private var wrist: [URL] { [apple.appendingPathComponent("watch"), apple.appendingPathComponent("WatchKit/Sources")] }
    private var link: URL { apple.appendingPathComponent("ios/App/App/OrbitWatchLink.swift") }
    private var roots: [URL] { wrist + [link] }

    func testTheShippedWatchFilesAreFound() throws {
        let names = try WatchGuard.swiftFiles(under: roots).map(\.lastPathComponent)
        for expected in ["OrbitWatchApp.swift", "OrbitWristViews.swift", "OrbitWristEngine.swift", "OrbitWatchWidgets.swift",
                         "OrbitWrist.swift", "OrbitWristCues.swift", "OrbitWristText.swift", "WatchKitSnapshot.swift", "OrbitWatchLink.swift"] {
            XCTAssertTrue(names.contains(expected), "\(expected) is scanned")
        }
    }

    func testNoMoneyScoresSpeechLoudEffectsOrNetworkOnTheWrist() throws {
        XCTAssertEqual(try WatchGuard.violations(under: roots), [])
    }

    func testOnlyTheKitsOneFunctionTapsTheWrist() throws {
        XCTAssertEqual(try WatchGuard.deviceCallSites(under: roots), ["WatchKitHapticPlayer.swift": 1])
    }

    /// The copy in this folder is the kit's own scan, not a looser one.
    func testTheGuardIsTheKitsOwn() throws {
        let mine = try Data(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("WatchGuard.swift"))
        let kits = try Data(contentsOf: apple.appendingPathComponent("WatchKit/Tests/WatchKitTests/WatchGuard.swift"))
        XCTAssertEqual(mine, kits)
    }

    /// The iPhone hands over counts, names of programs and three moments: never the account, a credential, a link, the server's
    /// own sentences (a row's text or detail, the explanation, a banner) or a logo.
    func testTheIPhoneSendsNoAccountNoCredentialNoServerTextNoLogo() throws {
        let code = try WatchGuard.code(of: link)
        for word in ["account", "identity", "cookie", "password", "token", "passkey", "explanation", "logo", "banner",
                     ".text", ".detail", "summary", "push", "mine", "URL("] {
            XCTAssertFalse(code.contains(word), "OrbitWatchLink never touches \(word)")
        }
    }

    /// No person, phone number, email, street address or sum of money in what the watch files say or carry.
    func testNoPersonalDetailOnTheWrist() throws {
        let personal = try NSRegularExpression(pattern: #"(?i)\b(email|e-mail|address|street|phoneNumber|mobile|password|cookie|account)\b|@[a-z0-9-]+\.[a-z]|\+965|البريد|العنوان|الهاتف|الجوال|كلمة المرور"#)
        for url in try WatchGuard.swiftFiles(under: [apple.appendingPathComponent("watch")]) {
            let code = try WatchGuard.code(of: url)
            let hit = personal.firstMatch(in: code, range: NSRange(code.startIndex..., in: code))
            XCTAssertNil(hit, "\(url.lastPathComponent): \(hit.map { (code as NSString).substring(with: $0.range) } ?? "")")
        }
    }

    /// The watch never asks the network or the iPhone's web page for anything: it only reads what the iPhone sent.
    func testTheWatchMakesNoNetworkCall() throws {
        for url in try WatchGuard.swiftFiles(under: [apple.appendingPathComponent("watch")]) {
            let code = try WatchGuard.code(of: url)
            for word in ["URLSession", "WKWebView", "http://", "https://", "sendMessage"] {
                XCTAssertFalse(code.contains(word), "\(url.lastPathComponent) never uses \(word)")
            }
        }
    }

    /// No extended runtime session: none of Apple's four types (self-care, mindfulness, physical therapy, alarm) is a server monitor.
    func testNoExtendedRuntimeSessionIsDeclared() throws {
        let plist = try String(contentsOf: apple.appendingPathComponent("watch/App/Info.plist"), encoding: .utf8)
        XCTAssertFalse(plist.contains("WKBackgroundModes"))
        let engine = try WatchGuard.code(of: apple.appendingPathComponent("watch/App/OrbitWristEngine.swift"))
        XCTAssertFalse(engine.contains("WKExtendedRuntimeSession"))
    }
}
