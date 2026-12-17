import Foundation

extension GlanceSource where Reading == OrbitGlance {
    /// The app and its widgets open the same drawer of the shared keychain group.
    static var orbit: GlanceSource<OrbitGlance> {
        GlanceSource(vault: GlanceVault(service: OrbitShared.service, accessGroup: OrbitShared.accessGroup),
                     baseURL: URL(string: "https://orbitq8.web.app")!, path: "/api/widget")
    }
}
