import Foundation
import WidgetKit

/// The app's half of the widgets: a key once the signed-in page has asked for it, a fresh reading while the app is open, and
/// nothing left behind after sign-out or another account.
@MainActor
final class OrbitWidgetLink {
    static let shared = OrbitWidgetLink()
    /// Sends the enrollment through the page, which holds the session; answers the HTTP status.
    typealias Ask = @MainActor ([String: Any]) async -> Int?

    private var ask: Ask?
    private var refreshedAt = Date.distantPast
    private let deviceKey = "orbit.widget.device"

    private lazy var enrollment: GlanceEnrollment<OrbitGlance> = {
        var source = GlanceSource<OrbitGlance>.orbit
        let direct = source.send
        source.send = { [weak self] request in
            guard request.url?.lastPathComponent == "enroll" else { return await direct(request) }
            guard let body = request.httpBody.flatMap({ try? JSONSerialization.jsonObject(with: $0) }) as? [String: String],
                  let status = await self?.ask?(body) else { return nil }
            return (status, Data())
        }
        return GlanceEnrollment(source: source, prefix: "orbit")
    }()

    private var deviceID: String {
        if let id = UserDefaults.standard.string(forKey: deviceKey) { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: deviceKey)
        return id
    }

    /// A fresh reading of a signed-in person (never the demo).
    func update(_ d: OData, ask: @escaping Ask) {
        guard OrbitLive.usable(d) else { return }
        self.ask = ask
        var proof = ["deviceId": deviceID, "language": d.english ? "en" : "ar"]
        if let device = GlanceSilent.deviceToken { proof["device"] = device }
        Task {
            _ = await enrollment.enroll(owner: d.identity, proof: proof)
            _ = await refresh()
        }
    }

    /// The server's reading, at most once a minute unless a push asked for it.
    @discardableResult func refresh(force: Bool = false) async -> Bool {
        guard force || Date().timeIntervalSince(refreshedAt) > 60 else { return false }
        refreshedAt = Date()
        switch await GlanceSource<OrbitGlance>.orbit.renew() {
        case .reading?: WidgetCenter.shared.reloadAllTimelines(); return true
        case .refused?: WidgetCenter.shared.reloadAllTimelines(); return false
        default: return false
        }
    }

    /// Nothing of the last person stays: the reading goes at once, then the key is withdrawn (told to the server until it answers).
    func signedOut() {
        refreshedAt = .distantPast
        GlanceSource<OrbitGlance>.orbit.vault.set(.reading, nil)
        WidgetCenter.shared.reloadAllTimelines()
        Task { await enrollment.withdraw(); WidgetCenter.shared.reloadAllTimelines() }
    }
}
