# Orbit for macOS

The standalone SwiftUI target hosts the first-party Orbit workspace in a sandboxed WebKit view. The menu bar shows aggregate status from the authenticated page only. The status is cleared on navigation, sign-out, sleep and stale readings. Demo data is excluded.

Build locally with `xcodebuild -project apple/macos/OrbitMac.xcodeproj -scheme OrbitMac -destination 'generic/platform=macOS' CODE_SIGNING_ALLOWED=NO build`. Set a temporary derived-data path for local builds.

The web page publishes its existing native snapshot to the Mac WebKit handler. The handler accepts main-frame messages from the Orbit origin only. Existing iOS and Android interfaces remain unchanged.
