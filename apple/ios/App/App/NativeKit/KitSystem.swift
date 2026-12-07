import SwiftUI
import Foundation
import UserNotifications
#if canImport(UIKit)
import UIKit
#endif

// MARK: - System hooks shared by the native screens: calm page changes, Handoff, notification buttons
//
// No sound, no server, no App Group. Everything here is local to the device and holds nothing secret.

/// A calm change between two screens: the new one fades in and settles from a hair smaller; none of that with Reduce Motion.
struct KitPageTransition<Key: Hashable>: ViewModifier {
    let key: Key
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content
            .id(key)
            .transition(reduceMotion ? .opacity : .asymmetric(
                insertion: .opacity.combined(with: .scale(scale: 0.985)),
                removal: .opacity))
            .animation(reduceMotion ? nil : KitMotion.spring, value: key)
    }
}

extension View {
    /// Gives a screen that is replaced when `key` changes a quiet cross-fade instead of a cut.
    func kitPage<Key: Hashable>(_ key: Key) -> some View { modifier(KitPageTransition(key: key)) }
}

// MARK: Handoff (NSUserActivity)

/// The screen a person is on, offered to their other devices. Only the destination id travels (never data), and the web address
/// is the same page the web shows, so a Mac without the app opens the site on the same screen.
enum KitHandoff {
    static let destinationKey = "destination"

    /// `<bundle id>.screen`: must also be listed under NSUserActivityTypes in Info.plist.
    static func activityType(bundleID: String? = Bundle.main.bundleIdentifier) -> String { (bundleID ?? "app") + ".screen" }

    /// Nil for any other activity, and for an id the app does not publish.
    static func destination(from activity: NSUserActivity, type: String = activityType(), known: Set<String>) -> String? {
        guard activity.activityType == type, let id = activity.userInfo?[destinationKey] as? String, known.contains(id) else { return nil }
        return id
    }

    static func webURL(base: URL, destination: String?, path: (String) -> String?) -> URL {
        guard let d = destination, let p = path(d) else { return base }
        return URL(string: p, relativeTo: base)?.absoluteURL ?? base
    }
}

extension View {
    /// Advertises the current destination for Handoff while `destination` is non-nil.
    func kitHandoff(destination: String?, title: String, webURL: URL?, type: String = KitHandoff.activityType()) -> some View {
        userActivity(type, isActive: destination != nil) { activity in
            activity.title = title
            activity.isEligibleForHandoff = true
            activity.isEligibleForSearch = false
            activity.userInfo = [KitHandoff.destinationKey: destination ?? ""]
            activity.webpageURL = webURL
            activity.requiredUserInfoKeys = [KitHandoff.destinationKey]
        }
    }
}

// MARK: Notification action buttons

/// A button a notification offers, and where it leads.
struct KitNotificationButton: Equatable {
    var id: String
    var title: String
    var symbol: String?
    /// The destination (or private route) the app opens for this button.
    var route: String
}

/// Registers one category of buttons and answers them. Every button opens the app (no work is done in the background and no
/// text is typed), so a tap can never change anything: it only goes where the person chose. The delegate that was already
/// there (the push plugin's) still gets every response and every foreground notification.
final class KitNotificationActions: NSObject, UNUserNotificationCenterDelegate {
    nonisolated(unsafe) static let shared = KitNotificationActions()

    private weak var previous: UNUserNotificationCenterDelegate?
    private var routes: [String: String] = [:]
    private var onRoute: ((String) -> Void)?
    private(set) var installed = false

    /// The route a response asks for: nil for the default tap, a dismissal, and any button that is not ours.
    static func route(actionIdentifier: String, routes: [String: String]) -> String? { routes[actionIdentifier] }

    static func category(id: String, buttons: [KitNotificationButton]) -> UNNotificationCategory {
        let actions = buttons.map { UNNotificationAction(identifier: $0.id, title: $0.title, options: [.foreground]) }
        return UNNotificationCategory(identifier: id, actions: actions, intentIdentifiers: [], options: [])
    }

    /// Call once the push plugin has taken the delegate (after the page is up). Safe to call again with new titles.
    func install(category id: String, buttons: [KitNotificationButton], onRoute: @escaping (String) -> Void) {
        routes = Dictionary(uniqueKeysWithValues: buttons.map { ($0.id, $0.route) })
        self.onRoute = onRoute
        let center = UNUserNotificationCenter.current()
        center.setNotificationCategories([Self.category(id: id, buttons: buttons)])
        if center.delegate !== self {
            previous = center.delegate
            center.delegate = self
        }
        installed = true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        if let previous, previous.responds(to: #selector(UNUserNotificationCenterDelegate.userNotificationCenter(_:willPresent:withCompletionHandler:))) {
            previous.userNotificationCenter?(center, willPresent: notification, withCompletionHandler: completionHandler)
        } else {
            completionHandler([.banner, .list])
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if let route = Self.route(actionIdentifier: response.actionIdentifier, routes: routes) {
            DispatchQueue.main.async { [onRoute] in onRoute?(route) }
            completionHandler()
            return
        }
        if let previous, previous.responds(to: #selector(UNUserNotificationCenterDelegate.userNotificationCenter(_:didReceive:withCompletionHandler:))) {
            previous.userNotificationCenter?(center, didReceive: response, withCompletionHandler: completionHandler)
        } else {
            completionHandler()
        }
    }
}
