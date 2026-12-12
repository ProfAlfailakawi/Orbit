#if canImport(SwiftUI)
import SwiftUI
import XCTest
import ImageIO
import UniformTypeIdentifiers
@testable import OrbitLogic

// Orbit's screenshot gallery (charter 4.7). The kit's catalog is not edited for one app: this file holds Orbit's own states and the
// same picture frame, and writes PNGs only when LIVE_GALLERY_DIR names a folder (never committed). The views are the very ones the
// widget ships (Shared/OrbitIncidentViews.swift); the two buttons are drawn by their label (the widget wraps them in App Intents).
// The incident times count back from the moment of rendering, because the system timer reads the real clock (the seconds differ between runs). See apple/LiveActivityKit/GALLERY.md and apple/LIVE_ACTIVITY.md.

// The system timer counts from the real clock, so a fixed date in the future would read 0:00. The gallery counts back from now.
let orbitGalleryNow = Date()

struct OrbitGalleryEntry {
    var id: String
    var stale = false
    /// The one program's name, shown only in the expanded island of a device that allows names (a sample name).
    var name: String? = nil
    var make: (Bool) -> OrbitIncidentState
}

enum OrbitGalleryCatalog {
    private static let now = orbitGalleryNow
    private static func state(bad: Int, warn: Int = 0, working: Int, total: Int, minutes: Int = 14, recovered: Bool = false, today: Int? = nil,
                              checked: TimeInterval? = nil, english: Bool) -> OrbitIncidentState {
        var s = OrbitIncidentState(bad: bad, warn: warn, working: working, total: total, since: now.addingTimeInterval(-Double(minutes) * 60),
                                   english: english, recovered: recovered, today: today, name: nil)
        if recovered { s.minutes = minutes }
        if let checked { s.checked = now.addingTimeInterval(-checked) }
        return s
    }

    static let entries: [OrbitGalleryEntry] = [
        OrbitGalleryEntry(id: "down-one", name: "Mirasedu", make: { en in state(bad: 1, working: 8, total: 9, minutes: 14, english: en) }),
        OrbitGalleryEntry(id: "down-one-checked-today", make: { en in state(bad: 1, warn: 1, working: 7, total: 9, minutes: 41, today: 3, checked: 120, english: en) }),
        OrbitGalleryEntry(id: "down-two", make: { en in state(bad: 2, warn: 1, working: 6, total: 9, minutes: 95, english: en) }),
        OrbitGalleryEntry(id: "down-many", make: { en in state(bad: 12, working: 0, total: 12, minutes: 8, english: en) }),
        OrbitGalleryEntry(id: "recovered", make: { en in state(bad: 0, working: 9, total: 9, minutes: 14, recovered: true, english: en) }),
        OrbitGalleryEntry(id: "old-reading", stale: true, make: { en in state(bad: 2, warn: 1, working: 6, total: 9, minutes: 150, english: en) }),
    ]

    /// The bare card of one state on one surface.
    @MainActor
    static func card(_ entry: OrbitGalleryEntry, surface: LiveSurface, english: Bool) -> AnyView {
        let s = entry.make(english)
        let stale = entry.stale
        func actions() -> some View {
            OrbitActionRow(english: english) { OrbitActionLabel(role: .check, english: english) } hide: { OrbitActionLabel(role: .hide, english: english) }
        }
        switch surface {
        case .lockScreen:
            return AnyView(OrbitIncidentLockScreen(state: s, stale: stale) { actions() })
        case .alwaysOn:
            return AnyView(OrbitIncidentLockScreen(state: s, stale: stale) { actions() }.environment(\.isLuminanceReduced, true))
        case .stand:
            // The system scales the Lock Screen card up in StandBy; this is that card at 1.8x (an approximation of the system's scaling).
            return AnyView(OrbitIncidentLockScreen(state: s, stale: stale) { actions() }.frame(width: 340, height: 150).scaleEffect(1.8))
        case .small:
            return AnyView(OrbitIncidentSmall(state: s, stale: stale))
        case .expanded:
            let staleNow = stale && !s.recovered
            return AnyView(VStack(spacing: 4) {
                HStack(alignment: .top) {
                    OrbitRing(state: s, stale: staleNow).frame(width: 46, height: 46).padding(.leading, 4).liveDirection(english: english)
                    Spacer(minLength: 0)
                    OrbitIslandCenter(state: s, stale: staleNow, name: entry.name)
                    Spacer(minLength: 0)
                    OrbitIslandSince(state: s, stale: staleNow).padding(.trailing, 4)
                }
                OrbitIslandBottom(state: s, stale: staleNow) { actions() }
            }.padding(.horizontal, 14).padding(.top, 8))
        case .compact:
            return AnyView(HStack(spacing: 0) {
                OrbitIslandSymbol(state: s, stale: stale)
                Spacer(minLength: 70)
                OrbitIslandCount(state: s, stale: stale)
            }.padding(.horizontal, 14))
        case .minimal:
            return AnyView(OrbitIslandSymbol(state: s, stale: stale))
        }
    }
}

enum OrbitGalleryChrome {
    static let accessibilitySizes: [(name: String, size: DynamicTypeSize)] = [("ax1", .accessibility1), ("ax3", .accessibility3)]
    static let accessibilitySurfaces: [LiveSurface] = [.lockScreen, .expanded, .small, .stand]

    @MainActor
    static func framed(_ card: AnyView, surface: LiveSurface, english: Bool, scheme: ColorScheme, typeSize: DynamicTypeSize = .large) -> AnyView {
        let size = surface.designSize
        // A Live Activity banner may be up to 160 points tall (the system's cap); with the row of buttons the card uses that room.
        let height = [.lockScreen, .expanded, .alwaysOn].contains(surface) ? 160 : size.height
        // The Lock Screen card is Orbit's own dark field in both appearances (the widget sets it as the activity background).
        let ground: Color = surface == .small ? Color(white: 0.09) : (surface.forcesDark ? .black : OrbitPalette.ground)
        return AnyView(card.frame(width: size.width, height: height).background(ground)
            .foregroundStyle(OrbitPalette.ink)
            .liveCardLanguage(english: english)
            .environment(\.colorScheme, surface.forcesDark ? .dark : scheme)
            .environment(\.dynamicTypeSize, typeSize))
    }
}

enum OrbitGalleryRenderer {
    @MainActor
    static func png(_ view: some View, scale: CGFloat = 2) -> Data? {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        guard let image = renderer.cgImage else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    /// `<state>/<surface>-<light|dark>-<ar|en>.png` (+ `-ax1|ax3`), and `index.html`. Returns the PNG count.
    @MainActor
    static func writeAll(to dir: URL) throws -> Int {
        let fm = FileManager.default
        var count = 0
        var html = "<!doctype html><meta charset=utf-8><title>Orbit Live Activity gallery</title><style>body{font:13px system-ui;margin:16px;background:#888}h2{margin:24px 0 4px}table{border-collapse:collapse}td,th{padding:4px;vertical-align:top}img{display:block;max-width:420px}</style><h1>Orbit Live Activity gallery</h1>"
        for entry in OrbitGalleryCatalog.entries {
            let folder = dir.appendingPathComponent(entry.id)
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            html += "<h2>\(entry.id)</h2><table><tr><th>surface</th><th>light ar</th><th>light en</th><th>dark ar</th><th>dark en</th></tr>"
            for surface in LiveSurface.allCases {
                html += "<tr><th>\(surface.rawValue)</th>"
                for scheme in [ColorScheme.light, .dark] {
                    for english in [false, true] {
                        let name = "\(surface.rawValue)-\(scheme == .dark ? "dark" : "light")-\(english ? "en" : "ar").png"
                        let view = OrbitGalleryChrome.framed(OrbitGalleryCatalog.card(entry, surface: surface, english: english), surface: surface, english: english, scheme: scheme)
                        guard let data = png(view) else { throw CocoaError(.fileWriteUnknown) }
                        try data.write(to: folder.appendingPathComponent(name))
                        html += "<td><img src=\"\(entry.id)/\(name)\"></td>"
                        count += 1
                    }
                }
                html += "</tr>"
            }
            for (name, size) in OrbitGalleryChrome.accessibilitySizes {
                for surface in OrbitGalleryChrome.accessibilitySurfaces {
                    html += "<tr><th>\(surface.rawValue) \(name)</th>"
                    for english in [false, true] {
                        let file = "\(surface.rawValue)-light-\(english ? "en" : "ar")-\(name).png"
                        let view = OrbitGalleryChrome.framed(OrbitGalleryCatalog.card(entry, surface: surface, english: english), surface: surface, english: english, scheme: .light, typeSize: size)
                        guard let data = png(view) else { throw CocoaError(.fileWriteUnknown) }
                        try data.write(to: folder.appendingPathComponent(file))
                        html += "<td><img src=\"\(entry.id)/\(file)\"></td>"
                        count += 1
                    }
                    html += "</tr>"
                }
            }
            html += "</table>"
        }
        try html.write(to: dir.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
        return count
    }
}

final class OrbitLiveGalleryTests: XCTestCase {
    @MainActor
    func testWriteTheOrbitGallery() throws {
        guard let path = ProcessInfo.processInfo.environment["LIVE_GALLERY_DIR"], !path.isEmpty else {
            throw XCTSkip("Set LIVE_GALLERY_DIR to a scratch folder to write Orbit's gallery.")
        }
        let n = try OrbitGalleryRenderer.writeAll(to: URL(fileURLWithPath: path, isDirectory: true))
        let perEntry = LiveSurface.allCases.count * 4 + OrbitGalleryChrome.accessibilitySizes.count * OrbitGalleryChrome.accessibilitySurfaces.count * 2
        XCTAssertEqual(n, OrbitGalleryCatalog.entries.count * perEntry)
    }

    /// Every Orbit state renders on every surface in both languages, each picture is a real PNG that is not blank.
    @MainActor
    func testEveryOrbitStateRendersOnEverySurfaceInBothLanguages() throws {
        XCTAssertEqual(Set(OrbitGalleryCatalog.entries.map(\.id)).count, OrbitGalleryCatalog.entries.count)
        for entry in OrbitGalleryCatalog.entries {
            for surface in LiveSurface.allCases {
                var seen: [Bool: Data] = [:]
                for english in [false, true] {
                    let view = OrbitGalleryChrome.framed(OrbitGalleryCatalog.card(entry, surface: surface, english: english), surface: surface, english: english, scheme: .light)
                    let data = try XCTUnwrap(OrbitGalleryRenderer.png(view, scale: 1), "\(entry.id) \(surface) \(english)")
                    XCTAssertEqual(Array(data.prefix(4)), [0x89, 0x50, 0x4E, 0x47])
                    XCTAssertGreaterThan(Self.distinctColours(data), 2, "blank: \(entry.id) \(surface) english=\(english)")
                    seen[english] = data
                }
                if surface == .lockScreen { XCTAssertNotEqual(seen[true], seen[false], "\(entry.id): Arabic and English look the same") }
            }
        }
    }

    /// The accessibility sizes render too, and the card still draws something in its frame.
    @MainActor
    func testAccessibilitySizesRender() throws {
        for entry in OrbitGalleryCatalog.entries {
            for (name, size) in OrbitGalleryChrome.accessibilitySizes {
                for surface in OrbitGalleryChrome.accessibilitySurfaces {
                    for english in [false, true] {
                        let view = OrbitGalleryChrome.framed(OrbitGalleryCatalog.card(entry, surface: surface, english: english), surface: surface, english: english, scheme: .light, typeSize: size)
                        let data = try XCTUnwrap(OrbitGalleryRenderer.png(view, scale: 1), "\(entry.id) \(surface) \(name)")
                        XCTAssertGreaterThan(Self.distinctColours(data), 2, "blank: \(entry.id) \(surface) \(name)")
                    }
                }
            }
        }
    }

    /// The catalog covers an open incident, a recovery and an old reading, and in no state does a clock read 0:00 or a name, link,
    /// amount or account appear in the words of the Lock Screen.
    func testCatalogCoversTheStatesAndShowsNothingPrivate() {
        XCTAssertTrue(OrbitGalleryCatalog.entries.contains { $0.make(false).recovered })
        XCTAssertTrue(OrbitGalleryCatalog.entries.contains { $0.stale })
        XCTAssertTrue(OrbitGalleryCatalog.entries.contains { $0.make(false).bad == 1 })
        for entry in OrbitGalleryCatalog.entries {
            for english in [false, true] {
                let s = entry.make(english)
                let words = [OrbitLivePhrase.headline(bad: s.bad, recovered: s.recovered, english: english), OrbitLivePhrase.second(s),
                             OrbitLivePhrase.spoken(s, stale: entry.stale, withName: false)].joined(separator: " | ")
                XCTAssertNil(words.range(of: "(^|[^0-9])0:00", options: .regularExpression), "\(entry.id): \(words)")
                XCTAssertFalse(words.contains("Mirasedu"), "the name is for the unlocked island only: \(entry.id)")
                for secret in ["KD", "د.ك", "@", "http"] { XCTAssertFalse(words.contains(secret), "\(entry.id): \(secret)") }
            }
        }
    }

    private static func distinctColours(_ png: Data) -> Int {
        guard let src = CGImageSourceCreateWithData(png as CFData, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil),
              let bytes = img.dataProvider?.data as Data? else { return 0 }
        var seen = Set<UInt32>()
        let step = max(4, (bytes.count / 4000) * 4)
        var i = 0
        while i + 3 < bytes.count {
            seen.insert(UInt32(bytes[i]) << 16 | UInt32(bytes[i + 1]) << 8 | UInt32(bytes[i + 2]))
            i += step
            if seen.count > 8 { break }
        }
        return seen.count
    }
}
#endif
