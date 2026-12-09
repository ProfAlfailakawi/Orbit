import Foundation

// MARK: - The Mac command center's own rules (no AppKit, no WebKit: tested in apple/NativeTests)
//
// The Mac app holds no session of its own. The page inside its web view signs in exactly as it does in a browser and on iOS
// (`/api/auth/session`, the access code, a persisted session) and publishes the same read-only reading the iOS screens use.
// Nothing here can open the demo or sign anyone in: these rules only decide what to draw and where a link may go.

/// The sidebar: the app's real sections, in the order of the iOS tabs, then the page itself.
enum OrbitMacSection: String, CaseIterable, Identifiable {
    case orbit, programs, attention, account, website
    var id: String { rawValue }

    /// A stored section from the last run; anything unknown opens «المدار».
    static func restore(_ raw: String?) -> OrbitMacSection { OrbitMacSection(rawValue: raw ?? "") ?? .orbit }

    func title(english: Bool) -> String {
        switch self {
        case .orbit: return english ? "Orbit" : "المدار"
        case .programs: return english ? "Programs" : "برامجك"
        case .attention: return english ? "Needs attention" : "يحتاج انتباهك"
        case .account: return english ? "Account" : "الحساب"
        case .website: return english ? "Website" : "الموقع"
        }
    }
    var symbol: String {
        switch self {
        case .orbit: return "circle.circle"
        case .programs: return "square.stack.3d.up"
        case .attention: return "exclamationmark.triangle"
        case .account: return "person.crop.circle"
        case .website: return "globe"
        }
    }
    /// ⌘1 … ⌘5.
    var shortcut: Character { Character(String((Self.allCases.firstIndex(of: self) ?? 0) + 1)) }
    /// Drawn natively from the page's reading (the website is the page itself).
    var isNative: Bool { self != .website }
}

/// What the page handed over when it was last asked.
enum OrbitMacReading: Equatable {
    /// `window.__nativeData` is not there (the page is still starting, or it is an older page).
    case absent
    /// Nobody is signed in. `checked == false`: the page has not asked the server about the session yet.
    case gate(checked: Bool)
    case data(OData)

    /// What the page's JSON means. `nil`, an empty answer and garbage are all «nothing yet».
    static func parse(_ json: String?) -> OrbitMacReading {
        guard let json, let bytes = json.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any] else { return .absent }
        if (o["gate"] as? String) == "out" { return .gate(checked: (o["checked"] as? Bool) ?? true) }
        if let d = OData.decode(json) { return .data(d) }
        return .absent
    }
}

/// The one thing the native side draws.
enum OrbitMacPhase: Equatable {
    /// The page is loading, or it has not answered the session question yet.
    case connecting
    /// The page itself could not be loaded.
    case unreachable
    /// The page says nobody is signed in: sign-in happens in the page, never here.
    case signedOut
    /// The page loaded but never spoke the native protocol: only the website section can show it.
    case webOnly
    /// Signed in; the first reading of the programs has not arrived.
    case waiting(OData)
    /// Signed in; the first reading of the programs failed (offline, or the server refused).
    case failed(OData)
    case ready(OData)

    static func resolve(pageLoaded: Bool, navigationFailed: Bool, reading: OrbitMacReading, waitedOut: Bool) -> OrbitMacPhase {
        if navigationFailed { return .unreachable }
        guard pageLoaded else { return .connecting }
        switch reading {
        case .absent: return waitedOut ? .webOnly : .connecting
        case .gate(let checked): return checked ? .signedOut : .connecting
        case .data(let d):
            if d.loaded { return .ready(d) }
            return d.stateError != nil ? .failed(d) : .waiting(d)
        }
    }

    /// The signed-in person's reading, whatever state it is in.
    var data: OData? {
        switch self {
        case .waiting(let d), .failed(let d), .ready(let d): return d
        default: return nil
        }
    }
    var isSignedIn: Bool { data != nil }
}

/// The rows a section lists: most urgent first, then by name (the web's own order).
enum OrbitMacRows {
    static func sorted(_ rows: [ORow]) -> [ORow] {
        rows.sorted { $0.tone.rank == $1.tone.rank ? $0.name.localizedStandardCompare($1.name) == .orderedAscending : $0.tone.rank < $1.tone.rank }
    }
    /// «يحتاج انتباهك»: problems and things not verified. Working and local programs are not in it.
    static func attention(_ rows: [ORow]) -> [ORow] { sorted(rows.filter { $0.tone == .bad || $0.tone == .warn }) }
    static func attentionCount(_ data: OData?) -> Int { guard let data else { return 0 }; return data.count(.bad) + data.count(.warn) }
}

// MARK: - Where a link may go

enum OrbitMacNavigation {
    enum Decision: Equatable {
        /// Let WebKit carry on.
        case allow
        /// A new-window request for one of the app's own pages: load it in the one web view.
        case loadInPlace
        /// Not the app's: hand it to the person's browser or mail app, and stay where we are.
        case openExternally
        case download
        case cancel
    }

    /// The only origins the window itself may show.
    static let hosts: Set<String> = ["orbitq8.web.app", "orbitq8.firebaseapp.com"]
    private static let external: Set<String> = ["https", "http", "mailto", "tel"]
    /// What an embedded frame may load: never a local file or a custom scheme.
    private static let frameSchemes: Set<String> = ["https", "about", "blob", "data"]

    static func isOwn(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased(), hosts.contains(host) else { return false }
        return url.user == nil && url.password == nil && (url.port == nil || url.port == 443)
    }

    /// A blob or data link the page itself made for «حفظ» (a report, a file): only ever as a download, never shown in the window.
    static func isPageMade(_ url: URL) -> Bool { ["blob", "data"].contains(url.scheme?.lowercased() ?? "") }

    /// `isMainFrame == nil`: the page asked for a new window (`target=_blank`, `window.open`).
    /// The allowlist is for what the window shows, so it applies to the main frame and to new windows only: a frame inside
    /// one of the app's own pages is the page's business (its CSP), as long as it is not a local or custom scheme.
    static func decide(url: URL?, isMainFrame: Bool?, wantsDownload: Bool = false) -> Decision {
        guard let url, let scheme = url.scheme?.lowercased() else { return .cancel }
        if wantsDownload { return isOwn(url) || isPageMade(url) ? .download : .cancel }
        switch isMainFrame {
        case .some(false):
            return frameSchemes.contains(scheme) ? .allow : .cancel
        case .some(true):
            if isOwn(url) { return .allow }
            return external.contains(scheme) ? .openExternally : .cancel
        case .none:
            if isOwn(url) { return .loadInPlace }
            return external.contains(scheme) ? .openExternally : .cancel
        }
    }

    /// A file name the save panel may offer: no path, no hidden file, never empty.
    static func safeFileName(_ suggested: String?) -> String {
        let last = (suggested ?? "").components(separatedBy: CharacterSet(charactersIn: "/\\:")).last ?? ""
        var name = last.trimmingCharacters(in: .whitespacesAndNewlines).filter { !$0.isNewline && $0 != "\0" }
        while name.hasPrefix(".") { name.removeFirst() }
        return name.isEmpty ? "orbit-download" : String(name.prefix(120))
    }
}

/// A handed-off page (Handoff from the iPhone or the browser): only the app's own root pages, with nothing attached.
enum OrbitMacHandoff {
    static func accepts(_ url: URL?) -> Bool {
        guard let url, OrbitMacNavigation.isOwn(url), url.query == nil, url.fragment == nil else { return false }
        return ["", "/", "/dashboard"].contains(url.path)
    }
}
