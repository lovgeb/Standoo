import XCTest

@testable import StandooCore

final class ActiveUsageTrackerTests: XCTestCase {
    private func enabledBrowsers(_ bundleIDs: Set<String>) -> [BrowserTrackingPreference] {
        BrowserTrackingPreference.defaultBrowsers.map { browser in
            var copy = browser
            copy.isEnabled = bundleIDs.contains(browser.bundleIdentifier)
            return copy
        }
    }

    func testStaleCompletionRejectedAfterAppSwitch() {
        var state = BrowserDomainTrackerState()
        let prefs = enabledBrowsers(["com.apple.Safari", "com.google.Chrome"])
        let t0 = Date(timeIntervalSince1970: 1_000)

        // Start query for Safari.
        let firstAction = state.evaluateTick(frontmostBundleID: "com.apple.Safari", browserPreferences: prefs, now: t0)
        guard case .startQuery(let bid, let family, let gen1, _, _) = firstAction else {
            return XCTFail("Expected startQuery for Safari")
        }
        XCTAssertEqual(bid, "com.apple.Safari")
        XCTAssertEqual(family, .safari)
        XCTAssertTrue(state.isQueryInFlight)

        // User switches to Finder (non-browser) while Safari query is in flight.
        let switchAction = state.evaluateTick(frontmostBundleID: "com.apple.finder", browserPreferences: prefs, now: t0.addingTimeInterval(1))
        XCTAssertEqual(switchAction, .cancelAndClear)
        XCTAssertNil(state.cachedDomain)
        XCTAssertFalse(state.isQueryInFlight)

        // Late Safari completion arrives with stale generation token -> must be ignored.
        state.completeQuery(generation: gen1, result: .success(domain: "example.com"))
        XCTAssertNil(state.cachedDomain)
        XCTAssertFalse(state.isQueryInFlight)
    }

    func testAdaptiveBackoffAndResetOnBrowserSwitch() {
        var state = BrowserDomainTrackerState()
        let prefs = enabledBrowsers(["com.google.Chrome", "com.apple.Safari"])
        let t0 = Date(timeIntervalSince1970: 2_000)

        // Initial query at t=0 (interval 10s).
        guard case .startQuery(_, _, let gen1, _, _) = state.evaluateTick(frontmostBundleID: "com.google.Chrome", browserPreferences: prefs, now: t0) else {
            return XCTFail("Expected initial query")
        }
        state.completeQuery(generation: gen1, result: .success(domain: "github.com"))
        XCTAssertEqual(state.cachedDomain, "github.com")
        XCTAssertEqual(state.currentInterval, 10.0)

        // At t=9s, no new query yet.
        XCTAssertEqual(
            state.evaluateTick(frontmostBundleID: "com.google.Chrome", browserPreferences: prefs, now: t0.addingTimeInterval(9)),
            .none(cachedDomain: "github.com")
        )

        // At t=10s, query fires and returns unchanged domain -> backoff doubles to 20s.
        let tick2 = state.evaluateTick(
            frontmostBundleID: "com.google.Chrome",
            browserPreferences: prefs,
            now: t0.addingTimeInterval(10)
        )
        guard case .startQuery(_, _, let gen2, _, _) = tick2 else {
            return XCTFail("Expected second query at t=10s")
        }
        state.completeQuery(generation: gen2, result: .success(domain: "github.com"))
        XCTAssertEqual(state.currentInterval, 20.0)

        // At t=29s, still backed off.
        XCTAssertEqual(
            state.evaluateTick(frontmostBundleID: "com.google.Chrome", browserPreferences: prefs, now: t0.addingTimeInterval(29)),
            .none(cachedDomain: "github.com")
        )

        // At t=30s (20s since t=10s), unchanged again -> capped at 30s.
        let tick3 = state.evaluateTick(
            frontmostBundleID: "com.google.Chrome",
            browserPreferences: prefs,
            now: t0.addingTimeInterval(30)
        )
        guard case .startQuery(_, _, let gen3, _, _) = tick3 else {
            return XCTFail("Expected third query at t=30s")
        }
        state.completeQuery(generation: gen3, result: .success(domain: "github.com"))
        XCTAssertEqual(state.currentInterval, 30.0)

        // Switching to another enabled browser immediately resets interval to 10s and starts a fresh query.
        let switchToSafari = state.evaluateTick(frontmostBundleID: "com.apple.Safari", browserPreferences: prefs, now: t0.addingTimeInterval(31))
        guard case .startQuery(let bid, _, let gen4, let cached, let cancelPrev) = switchToSafari else {
            return XCTFail("Expected immediate query on browser switch")
        }
        XCTAssertEqual(bid, "com.apple.Safari")
        XCTAssertNil(cached)
        XCTAssertTrue(cancelPrev)
        XCTAssertEqual(state.currentInterval, 10.0)
        XCTAssertNotEqual(gen4, gen3)
    }

    func testFailureBackoffCapsAtSixtySeconds() {
        var state = BrowserDomainTrackerState()
        let prefs = enabledBrowsers(["com.apple.Safari"])
        var now = Date(timeIntervalSince1970: 5_000)

        // 10 -> 20 -> 40 -> 60 -> 60
        let expectedIntervals: [TimeInterval] = [20.0, 40.0, 60.0, 60.0]
        for expected in expectedIntervals {
            guard case .startQuery(_, _, let gen, _, _) = state.evaluateTick(frontmostBundleID: "com.apple.Safari", browserPreferences: prefs, now: now) else {
                return XCTFail("Expected query to start")
            }
            state.completeQuery(generation: gen, result: .failure)
            XCTAssertEqual(state.currentInterval, expected)
            now = now.addingTimeInterval(expected)
        }
    }

    func testStaticAppleScriptTemplatesAndHostnameExtraction() {
        let safariScript = BrowserDomainTrackerState.staticAppleScript(for: .safari)
        let chromiumScript = BrowserDomainTrackerState.staticAppleScript(for: .chromium)
        let firefoxScript = BrowserDomainTrackerState.staticAppleScript(for: .firefox)

        XCTAssertNotNil(safariScript)
        XCTAssertNotNil(chromiumScript)
        XCTAssertNil(firefoxScript)

        XCTAssertTrue(safariScript?.contains("on run argv") == true)
        XCTAssertTrue(safariScript?.contains("tell application id targetBundleID") == true)
        XCTAssertTrue(chromiumScript?.contains("on run argv") == true)
        XCTAssertTrue(chromiumScript?.contains("tell application id targetBundleID") == true)

        XCTAssertEqual(BrowserDomainTrackerState.extractHostname(from: "https://www.Example.COM/path?q=1\n"), "example.com")
        XCTAssertEqual(BrowserDomainTrackerState.extractHostname(from: "https://docs.swift.org/swift-book"), "docs.swift.org")
        XCTAssertNil(BrowserDomainTrackerState.extractHostname(from: ""))
        XCTAssertNil(BrowserDomainTrackerState.extractHostname(from: "not a url"))
    }

    func testBrowserTrackingNormalizationSanitizesInjectionAndUnknownEntries() throws {
        let maliciousPrefs = [
            BrowserTrackingPreference(
                bundleIdentifier: "com.apple.Safari",
                displayName: "Safari\" & do shell script \"id\" & \"",
                isEnabled: true,
                family: .chromium
            ),
            BrowserTrackingPreference(
                bundleIdentifier: "com.evil.InjectedBrowser",
                displayName: "Evil",
                isEnabled: true,
                family: .safari
            )
        ]

        let normalized = BrowserTrackingPreference.normalized(maliciousPrefs)
        XCTAssertEqual(normalized.count, BrowserTrackingPreference.defaultBrowsers.count)

        let safari = try XCTUnwrap(normalized.first(where: { $0.bundleIdentifier == "com.apple.Safari" }))
        XCTAssertEqual(safari.displayName, "Safari")
        XCTAssertEqual(safari.family, .safari)
        XCTAssertTrue(safari.isEnabled)

        XCTAssertFalse(normalized.contains(where: { $0.bundleIdentifier == "com.evil.InjectedBrowser" }))

        // Verify SettingsStore.load() applies normalization to persisted settings.json.
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("standoo-settings-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = SettingsStore(baseDirectory: tempDir)
        var settings = AppSettings.default
        settings.browserTracking = maliciousPrefs
        store.save(settings)
        store.flush()

        let reloaded = store.load()
        let reloadedSafari = try XCTUnwrap(reloaded.browserTracking.first(where: { $0.bundleIdentifier == "com.apple.Safari" }))
        XCTAssertEqual(reloadedSafari.displayName, "Safari")
        XCTAssertEqual(reloadedSafari.family, .safari)
        XCTAssertTrue(reloadedSafari.isEnabled)
        XCTAssertFalse(reloaded.browserTracking.contains(where: { $0.bundleIdentifier == "com.evil.InjectedBrowser" }))
    }

    func testChromiumScriptFiltersIncognitoAndOversizedHostnameExtraction() {
        let chromiumScript = BrowserDomainTrackerState.staticAppleScript(for: .chromium) ?? ""
        XCTAssertTrue(chromiumScript.contains("try"))
        XCTAssertTrue(chromiumScript.contains("mode of front window is \"incognito\""))
        XCTAssertTrue(chromiumScript.contains("end try"))

        let hugePath = String(repeating: "a", count: 10_000)
        let hugeURL = "https://www.Example.org/\(hugePath)"
        XCTAssertEqual(BrowserDomainTrackerState.extractHostname(from: hugeURL), "example.org")
    }
}
