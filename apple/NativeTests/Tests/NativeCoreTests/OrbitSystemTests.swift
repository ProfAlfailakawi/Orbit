import XCTest
@testable import NativeKit
@testable import OrbitLogic

/// Widgets, Spotlight, Handoff, notification buttons and the shell's words in English.
final class OrbitSystemTests: XCTestCase {
    private func data(rows: [ORow], summary: OSummary = OSummary(tone: "ok", headline: "كل البرامج تعمل"), loaded: Bool = true,
                      error: OStateError? = nil, locale: String = "ar") -> OData {
        OData(account: "operator", locale: locale, loaded: loaded, stateError: error, rows: rows, summary: summary)
    }

    func testBriefingOrdersWorstFirstAndLimitsToThree() {
        let rows = [ORow(id: "1", name: "A", tone: .warn, text: "بطيء"), ORow(id: "2", name: "B", tone: .bad, text: "لا يستجيب"),
                    ORow(id: "3", name: "C", tone: .ok, text: "يعمل"), ORow(id: "4", name: "D", tone: .warn, text: "x"),
                    ORow(id: "5", name: "E", tone: .bad, text: "y"), ORow(id: "6", name: "F", tone: .local, text: "محلي")]
        let b = OrbitBriefingBuild.make(from: data(rows: rows, summary: OSummary(bad: 2, warn: 2, tone: "bad", headline: "يوجد مشاكل")))
        XCTAssertEqual(b?.problems.map(\.name), ["B", "E", "A"])
        XCTAssertEqual(b?.tone, "bad")
        XCTAssertEqual(b?.bad, 2); XCTAssertEqual(b?.warn, 2); XCTAssertEqual(b?.working, 1); XCTAssertEqual(b?.total, 5)
        XCTAssertEqual(b?.destination, "roster")
        XCTAssertEqual(b?.headline, "يوجد مشاكل")
    }

    func testBriefingAllWorkingOpensTheOrbit() {
        let b = OrbitBriefingBuild.make(from: data(rows: [ORow(id: "1", name: "A", tone: .ok, text: "يعمل")]))
        XCTAssertEqual(b?.tone, "ok"); XCTAssertEqual(b?.destination, "orbit"); XCTAssertTrue(b?.problems.isEmpty ?? false)
    }

    func testBriefingNeverBlanksAGoodReadingWithAFailedOne() {
        XCTAssertNil(OrbitBriefingBuild.make(from: data(rows: [], loaded: false)))
        XCTAssertNil(OrbitBriefingBuild.make(from: data(rows: [], error: .offline)))
        XCTAssertEqual(OrbitBriefingBuild.make(from: data(rows: []))?.tone, "none")
    }

    func testBriefingFollowsThePageLanguage() {
        XCTAssertEqual(OrbitBriefingBuild.make(from: data(rows: [], summary: OSummary(), locale: "en"))?.english, true)
        XCTAssertEqual(OrbitBriefingBuild.make(from: data(rows: [], summary: OSummary()))?.headline, "أوربت")
        XCTAssertEqual(OrbitBriefingBuild.make(from: data(rows: [], summary: OSummary(), locale: "en"))?.headline, "Orbit")
    }

    func testBriefingRoundTripsThroughTheSharedEncoding() throws {
        let b = OrbitBriefingBuild.make(from: data(rows: [ORow(id: "1", name: "A", tone: .bad, text: "x")], summary: OSummary(bad: 1, tone: "bad", headline: "h")), now: Date(timeIntervalSince1970: 1_800_000_000))!
        let back = OrbitShared.decode(try XCTUnwrap(OrbitShared.encode(b)))
        XCTAssertEqual(back, b)
    }

    func testSameReadingIgnoresTheTimeStampOnly() {
        let rows = [ORow(id: "1", name: "A", tone: .bad, text: "x")]
        let a = OrbitBriefingBuild.make(from: data(rows: rows), now: Date(timeIntervalSince1970: 1))
        let b = OrbitBriefingBuild.make(from: data(rows: rows), now: Date(timeIntervalSince1970: 999))
        let c = OrbitBriefingBuild.make(from: data(rows: rows + [ORow(id: "2", name: "B", tone: .ok, text: "y")]), now: Date(timeIntervalSince1970: 1))
        XCTAssertTrue(OrbitSpotlight.sameReading(a, b))
        XCTAssertFalse(OrbitSpotlight.sameReading(a, c))
        XCTAssertFalse(OrbitSpotlight.sameReading(a, nil))
        XCTAssertTrue(OrbitSpotlight.sameReading(nil, nil))
    }

    func testWidgetLinkOnlyOpensKnownDestinations() {
        XCTAssertEqual(OrbitLink.destination(from: URL(string: "orbit://open/roster")!), "roster")
        XCTAssertEqual(OrbitLink.url("orbit").absoluteString, "orbit://open/orbit")
        XCTAssertNil(OrbitLink.destination(from: URL(string: "orbit://open/../admin")!))
        XCTAssertNil(OrbitLink.destination(from: URL(string: "orbit://open/secret")!))
        XCTAssertNil(OrbitLink.destination(from: URL(string: "https://open/roster")!))
        XCTAssertNil(OrbitLink.destination(from: URL(string: "orbit://other/roster")!))
    }

    func testSpotlightEntriesAreTheRowsTheyAreCappedAndCarryNoToken() {
        let rows = (0..<150).map { ORow(id: "p\($0)", name: "N\($0)", tone: .ok, text: "t\($0)") }
        let e = OrbitSpotlight.entries(from: data(rows: rows))
        XCTAssertEqual(e.count, OrbitSpotlight.limit)
        XCTAssertEqual(e.first?.id, "p0"); XCTAssertEqual(e.first?.title, "N0"); XCTAssertEqual(e.first?.detail, "t0")
        XCTAssertEqual(Array(e.first?.keywords.prefix(3) ?? []), ["N0", "Orbit", "أوربت"])
    }

    func testShellWordsFollowThePageLanguage() {
        XCTAssertEqual(OrbitShellText.label(id: "orbit", fallback: "المدار", english: true), "Orbit")
        XCTAssertEqual(OrbitShellText.label(id: "roster", fallback: "برامجك", english: true), "Programs")
        XCTAssertEqual(OrbitShellText.label(id: "account", fallback: "الحساب", english: true), "Account")
        XCTAssertEqual(OrbitShellText.label(id: "roster", fallback: "برامجك", english: false), "برامجك")
        XCTAssertEqual(OrbitShellText.label(id: "other", fallback: "شيء", english: true), "شيء")
    }

    func testNotificationButtonsRouteOnlyOurOwnActions() {
        let routes = ["orbit.open.roster": "roster", "orbit.check": "check"]
        XCTAssertEqual(KitNotificationActions.route(actionIdentifier: "orbit.open.roster", routes: routes), "roster")
        XCTAssertNil(KitNotificationActions.route(actionIdentifier: "com.apple.UNNotificationDefaultActionIdentifier", routes: routes))
        XCTAssertNil(KitNotificationActions.route(actionIdentifier: "com.apple.UNNotificationDismissActionIdentifier", routes: routes))
        XCTAssertNil(KitNotificationActions.route(actionIdentifier: "evil", routes: routes))
    }

    func testNotificationCategoryHasForegroundButtonsOnly() {
        let c = KitNotificationActions.category(id: OrbitSpotlight.notificationCategory, buttons: [
            KitNotificationButton(id: "a", title: "A", symbol: nil, route: "orbit"), KitNotificationButton(id: "b", title: "B", symbol: nil, route: "roster")])
        XCTAssertEqual(c.identifier, "ORBIT_ALERT")
        XCTAssertEqual(c.actions.map(\.identifier), ["a", "b"])
        XCTAssertTrue(c.actions.allSatisfy { $0.options.contains(.foreground) && !$0.options.contains(.destructive) })
    }

    func testHandoffAcceptsOnlyItsOwnTypeAndKnownDestinations() {
        let type = KitHandoff.activityType(bundleID: "com.dralfailakawi.orbit")
        XCTAssertEqual(type, "com.dralfailakawi.orbit.screen")
        let a = NSUserActivity(activityType: type); a.userInfo = [KitHandoff.destinationKey: "roster"]
        XCTAssertEqual(KitHandoff.destination(from: a, type: type, known: ["orbit", "roster"]), "roster")
        a.userInfo = [KitHandoff.destinationKey: "admin"]
        XCTAssertNil(KitHandoff.destination(from: a, type: type, known: ["orbit", "roster"]))
        let other = NSUserActivity(activityType: "x"); other.userInfo = [KitHandoff.destinationKey: "roster"]
        XCTAssertNil(KitHandoff.destination(from: other, type: type, known: ["roster"]))
    }

    func testHandoffWebAddressKeepsToTheBaseWhenThereIsNoPath() {
        let base = URL(string: "https://orbitq8.web.app")!
        XCTAssertEqual(KitHandoff.webURL(base: base, destination: "roster", path: { _ in nil }), base)
        XCTAssertEqual(KitHandoff.webURL(base: base, destination: nil, path: { _ in "/x" }), base)
        XCTAssertEqual(KitHandoff.webURL(base: base, destination: "roster", path: { "/#\($0)" }).absoluteString, "https://orbitq8.web.app/#roster")
    }
}
