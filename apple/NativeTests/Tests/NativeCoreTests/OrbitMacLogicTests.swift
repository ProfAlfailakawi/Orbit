import XCTest
@testable import OrbitLogic

/// The Mac command center's rules: what the page's answer means, what is drawn for it, and where a link may go.
final class OrbitMacLogicTests: XCTestCase {
    private func reading(loaded: Bool = true, error: String = "null", demo: Bool = false) -> String {
        """
        {"v":1,"account":"\(demo ? "demo" : "operator")","authenticated":true,"demo":\(demo),"locale":"ar","loaded":\(loaded),"stateError":\(error),
         "rows":[{"id":"a","name":"MIRAS","tone":"bad","text":"الموقع لا يستجيب","needsCopy":true,"early":false,"incidents":1},
                 {"id":"b","name":"NAHJ","tone":"ok","text":"يعمل","needsCopy":false,"early":false,"incidents":0},
                 {"id":"c","name":"Alfa","tone":"warn","text":"لم يُتحقق","needsCopy":true,"early":false,"incidents":0},
                 {"id":"d","name":"محلي","tone":"local","text":"برنامج محلي","needsCopy":false,"early":false,"incidents":0}],
         "summary":{"bad":1,"warn":1,"tone":"bad","headline":"يوجد برنامج فيه مشكلة","buttonLabel":null,"reason":null},
         "online":true,"syncing":false,"themePref":"auto"}
        """
    }

    // MARK: The page's answer

    func testNothingGarbageAndAnOlderPageAreAbsent() {
        XCTAssertEqual(OrbitMacReading.parse(nil), .absent)
        XCTAssertEqual(OrbitMacReading.parse(""), .absent)
        XCTAssertEqual(OrbitMacReading.parse("__absent__"), .absent)
        XCTAssertEqual(OrbitMacReading.parse("[1,2]"), .absent)
        XCTAssertEqual(OrbitMacReading.parse("{\"v\":1}"), .absent)
    }

    func testTheGateSaysWhetherTheSessionWasChecked() {
        XCTAssertEqual(OrbitMacReading.parse("{\"v\":1,\"gate\":\"out\",\"checked\":false}"), .gate(checked: false))
        XCTAssertEqual(OrbitMacReading.parse("{\"v\":1,\"gate\":\"out\",\"checked\":true}"), .gate(checked: true))
        // A page that does not send the field yet: signed out, as before.
        XCTAssertEqual(OrbitMacReading.parse("{\"v\":1,\"gate\":\"out\"}"), .gate(checked: true))
        // A gate never carries a reading, whatever else is in it.
        XCTAssertEqual(OrbitMacReading.parse("{\"v\":1,\"gate\":\"out\",\"account\":\"operator\",\"rows\":[]}"), .gate(checked: true))
    }

    func testAReadingIsTheSignedInPersonsData() {
        guard case .data(let d) = OrbitMacReading.parse(reading()) else { return XCTFail("expected a reading") }
        XCTAssertEqual(d.account, "operator")
        XCTAssertFalse(d.demo)
        XCTAssertEqual(d.rows.count, 4)
    }

    // MARK: What is drawn

    func testPhases() {
        let data = OData.decode(reading())!
        let waiting = OData.decode(reading(loaded: false))!
        let failed = OData.decode(reading(loaded: false, error: "\"offline\""))!
        func phase(_ r: OrbitMacReading, loaded: Bool = true, failedNav: Bool = false, waitedOut: Bool = false) -> OrbitMacPhase {
            OrbitMacPhase.resolve(pageLoaded: loaded, navigationFailed: failedNav, reading: r, waitedOut: waitedOut)
        }
        XCTAssertEqual(phase(.absent, loaded: false), .connecting)
        XCTAssertEqual(phase(.data(data), failedNav: true), .unreachable)
        XCTAssertEqual(phase(.absent), .connecting)
        XCTAssertEqual(phase(.absent, waitedOut: true), .webOnly)
        // Before the page has asked the server who is signed in, a signed-in operator must never see «سجّل الدخول».
        XCTAssertEqual(phase(.gate(checked: false)), .connecting)
        XCTAssertEqual(phase(.gate(checked: false), waitedOut: true), .connecting)
        XCTAssertEqual(phase(.gate(checked: true)), .signedOut)
        XCTAssertEqual(phase(.data(waiting)), .waiting(waiting))
        XCTAssertEqual(phase(.data(failed)), .failed(failed))
        XCTAssertEqual(phase(.data(data)), .ready(data))
    }

    func testOnlyASignedInPhaseHasData() {
        let data = OData.decode(reading())!
        XCTAssertNil(OrbitMacPhase.connecting.data)
        XCTAssertNil(OrbitMacPhase.signedOut.data)
        XCTAssertNil(OrbitMacPhase.unreachable.data)
        XCTAssertNil(OrbitMacPhase.webOnly.data)
        XCTAssertFalse(OrbitMacPhase.signedOut.isSignedIn)
        XCTAssertEqual(OrbitMacPhase.ready(data).data, data)
        XCTAssertTrue(OrbitMacPhase.waiting(data).isSignedIn)
    }

    func testNoRuleEverProducesADemoByItself() {
        // The demo only exists when the page says so (the reviewer typed the code in the page's own login field).
        guard case .data(let d) = OrbitMacReading.parse(reading(demo: true)) else { return XCTFail("expected a reading") }
        XCTAssertTrue(d.demo)
        guard case .data(let real) = OrbitMacReading.parse(reading()) else { return XCTFail("expected a reading") }
        XCTAssertFalse(real.demo)
    }

    // MARK: Sections and rows

    func testSections() {
        XCTAssertEqual(OrbitMacSection.allCases.map(\.shortcut), ["1", "2", "3", "4", "5"])
        XCTAssertEqual(OrbitMacSection.restore("account"), .account)
        XCTAssertEqual(OrbitMacSection.restore("nonsense"), .orbit)
        XCTAssertEqual(OrbitMacSection.restore(nil), .orbit)
        XCTAssertEqual(OrbitMacSection.orbit.title(english: false), "المدار")
        XCTAssertEqual(OrbitMacSection.programs.title(english: false), "برامجك")
        XCTAssertEqual(OrbitMacSection.allCases.filter { !$0.isNative }, [.website])
    }

    func testRowsAreSortedByUrgencyAndAttentionKeepsOnlyWhatNeedsIt() {
        let data = OData.decode(reading())!
        XCTAssertEqual(OrbitMacRows.sorted(data.rows).map(\.id), ["a", "c", "b", "d"])
        XCTAssertEqual(OrbitMacRows.attention(data.rows).map(\.id), ["a", "c"])
        XCTAssertEqual(OrbitMacRows.attentionCount(data), 2)
        XCTAssertEqual(OrbitMacRows.attentionCount(nil), 0)
    }

    // MARK: Where a link may go

    private func decide(_ s: String, main: Bool?, download: Bool = false) -> OrbitMacNavigation.Decision {
        OrbitMacNavigation.decide(url: URL(string: s), isMainFrame: main, wantsDownload: download)
    }

    func testTheWindowOnlyShowsTheAppsOwnPages() {
        XCTAssertEqual(decide("https://orbitq8.web.app/", main: true), .allow)
        XCTAssertEqual(decide("https://orbitq8.firebaseapp.com/x?y=1", main: true), .allow)
        XCTAssertEqual(decide("https://ORBITQ8.web.app/", main: true), .allow)
        XCTAssertEqual(decide("https://github.com/owner/repo", main: true), .openExternally)
        XCTAssertEqual(decide("mailto:someone@example.com", main: true), .openExternally)
        XCTAssertEqual(decide("http://orbitq8.web.app/", main: true), .openExternally)
        XCTAssertEqual(decide("https://orbitq8.web.app.evil.example/", main: true), .openExternally)
        XCTAssertEqual(decide("https://user:pw@orbitq8.web.app/", main: true), .openExternally)
        XCTAssertEqual(decide("https://orbitq8.web.app:8443/", main: true), .openExternally)
        XCTAssertEqual(decide("file:///etc/passwd", main: true), .cancel)
        XCTAssertEqual(decide("javascript:alert(1)", main: true), .cancel)
        XCTAssertEqual(decide("about:blank", main: true), .cancel)
        XCTAssertEqual(OrbitMacNavigation.decide(url: nil, isMainFrame: true), .cancel)
    }

    func testTheAllowlistIsForTheMainFrameOnly() {
        // A frame inside the app's own page is not a place the window goes: it is not sent to the browser and not blocked.
        XCTAssertEqual(decide("https://www.youtube-nocookie.com/embed/x", main: false), .allow)
        XCTAssertEqual(decide("about:blank", main: false), .allow)
        XCTAssertEqual(decide("about:srcdoc", main: false), .allow)
        XCTAssertEqual(decide("blob:https://orbitq8.web.app/1", main: false), .allow)
        XCTAssertEqual(decide("file:///etc/passwd", main: false), .cancel)
        XCTAssertEqual(decide("http://insecure.example/", main: false), .cancel)
        XCTAssertEqual(decide("custom-scheme://x", main: false), .cancel)
    }

    func testANewWindowNeverOpensASecondWebView() {
        XCTAssertEqual(decide("https://orbitq8.web.app/dashboard", main: nil), .loadInPlace)
        XCTAssertEqual(decide("https://claude.ai/new", main: nil), .openExternally)
        XCTAssertEqual(decide("about:blank", main: nil), .cancel)
        XCTAssertEqual(decide("file:///x", main: nil), .cancel)
    }

    func testDownloadsComeOnlyFromThePage() {
        XCTAssertEqual(decide("https://orbitq8.web.app/api/weekly-report", main: true, download: true), .download)
        XCTAssertEqual(decide("blob:https://orbitq8.web.app/1", main: true, download: true), .download)
        XCTAssertEqual(decide("data:text/plain;base64,QQ==", main: true, download: true), .download)
        XCTAssertEqual(decide("https://example.com/file.zip", main: true, download: true), .cancel)
        // Without a download, a blob is never shown in the window.
        XCTAssertEqual(decide("blob:https://orbitq8.web.app/1", main: true), .cancel)
    }

    func testSafeFileNames() {
        XCTAssertEqual(OrbitMacNavigation.safeFileName("report.txt"), "report.txt")
        XCTAssertEqual(OrbitMacNavigation.safeFileName("../../.ssh/authorized_keys"), "authorized_keys")
        XCTAssertEqual(OrbitMacNavigation.safeFileName("..\\..\\.zshrc"), "zshrc")
        XCTAssertEqual(OrbitMacNavigation.safeFileName(""), "orbit-download")
        XCTAssertEqual(OrbitMacNavigation.safeFileName(nil), "orbit-download")
        XCTAssertEqual(OrbitMacNavigation.safeFileName("تقرير الأسبوع.txt"), "تقرير الأسبوع.txt")
        XCTAssertEqual(OrbitMacNavigation.safeFileName(String(repeating: "a", count: 400)).count, 120)
    }

    func testHandoffAcceptsOnlyTheAppsRootPages() {
        XCTAssertTrue(OrbitMacHandoff.accepts(URL(string: "https://orbitq8.web.app/")))
        XCTAssertTrue(OrbitMacHandoff.accepts(URL(string: "https://orbitq8.web.app/dashboard")))
        XCTAssertFalse(OrbitMacHandoff.accepts(URL(string: "https://orbitq8.web.app/?next=https://evil.example")))
        XCTAssertFalse(OrbitMacHandoff.accepts(URL(string: "https://orbitq8.web.app/api/auth/logout")))
        XCTAssertFalse(OrbitMacHandoff.accepts(URL(string: "https://evil.example/")))
        XCTAssertFalse(OrbitMacHandoff.accepts(nil))
    }
}
