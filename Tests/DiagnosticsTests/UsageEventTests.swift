import Testing
import Diagnostics
import HintCore

private func record(_ event: UsageEvent) -> DiagnosticRecord {
    event.record(appVersion: "1.2.3")
}

private let version: [String: DiagnosticValue] = ["app_version": .string("1.2.3")]

struct UsageEventTests {
    @Test func appLaunchedCarriesOnlyTheVersion() {
        let r = record(.appLaunched)
        #expect(r.name == "app_launched")
        #expect(r.properties == version)
    }

    @Test func aChosenLabelCarriesItsSurfaceKindHintCountAndScanCost() {
        let r = record(.session(.chose(.statusItem, hints: 42), scan: ScanSummary(milliseconds: 250, apps: 7)))
        #expect(r.name == "labels_session")
        #expect(r.properties == version.merging([
            "outcome": .string("chose"), "surface": .string("status_item"), "hints": .int(42),
            "scan_ms": .int(250), "scan_apps": .int(7),
        ]) { $1 })
    }

    @Test func aWindowSurfaceLeavesItsWindowIDBehind() {
        let r = record(.session(.chose(.window(WindowID(987_654)), hints: 3), scan: nil))
        #expect(r.properties == version.merging(["outcome": .string("chose"), "surface": .string("window"), "hints": .int(3)]) { $1 })
        #expect(!r.properties.values.contains { $0 == .int(987_654) || $0 == .string("987654") })
    }

    @Test func everySurfaceHasItsOwnName() {
        let surfaces: [(Surface, String)] = [(.window(WindowID(1)), "window"), (.menuBar, "menu_bar"), (.statusItem, "status_item"), (.dock, "dock")]
        for (surface, name) in surfaces {
            #expect(record(.session(.chose(surface, hints: 1), scan: nil)).properties["surface"] == .string(name))
        }
    }

    @Test func aCancelledSessionCarriesItsStageAndCause() {
        let r = record(.session(.cancelled(.showing, by: .mouse), scan: ScanSummary(milliseconds: 90, apps: 2)))
        #expect(r.name == "labels_session")
        #expect(r.properties == version.merging([
            "outcome": .string("cancelled"), "stage": .string("showing"), "cancelled_by": .string("mouse"),
            "scan_ms": .int(90), "scan_apps": .int(2),
        ]) { $1 })
        #expect(record(.session(.cancelled(.scanning, by: .shortcut), scan: nil)).properties == version.merging([
            "outcome": .string("cancelled"), "stage": .string("scanning"), "cancelled_by": .string("shortcut"),
        ]) { $1 })
        #expect(record(.session(.cancelled(.scanning, by: .escape), scan: nil)).properties["cancelled_by"] == .string("escape"))
    }

    @Test func anEmptyScanCarriesOnlyItsOutcomeAndCost() {
        let r = record(.session(.noHints, scan: ScanSummary(milliseconds: 30, apps: 1)))
        #expect(r.name == "labels_session")
        #expect(r.properties == version.merging(["outcome": .string("no_hints"), "scan_ms": .int(30), "scan_apps": .int(1)]) { $1 })
    }

    @Test func aRefusedTriggerCarriesItsReason() {
        let r = record(.session(.refused(.needsAccessibility), scan: nil))
        #expect(r.name == "labels_session")
        #expect(r.properties == version.merging(["outcome": .string("refused"), "refused_because": .string("accessibility")]) { $1 })
        let reasons: [(Alert, String)] = [
            (.secureInputActive, "secure_input"), (.noHints, "no_hints"), (.noMatch, "no_match"), (.keyCaptureLost, "key_capture_lost"),
        ]
        for (alert, reason) in reasons {
            #expect(record(.session(.refused(alert), scan: nil)).properties["refused_because"] == .string(reason))
        }
    }

    @Test func aLostKeyCaptureCarriesTheStageItInterrupted() {
        let r = record(.session(.keyCaptureLost(.scanning), scan: nil))
        #expect(r.name == "labels_session")
        #expect(r.properties == version.merging(["outcome": .string("key_capture_lost"), "stage": .string("scanning")]) { $1 })
    }

    @Test func shortcutChangedSaysOnlyWhetherItIsTheStandardOne() {
        let r = record(.shortcutChanged(isStandard: false))
        #expect(r.name == "shortcut_changed")
        #expect(r.properties == version.merging(["standard": .bool(false)]) { $1 })
    }

    @Test func launchAtLoginChangedCarriesTheNewState() {
        let r = record(.launchAtLoginChanged(enabled: true))
        #expect(r.name == "launch_at_login_changed")
        #expect(r.properties == version.merging(["enabled": .bool(true)]) { $1 })
    }

    @Test func setupClosedCarriesBothChecklistFacts() {
        let r = record(.setupClosed(SetupFacts(trusted: true, shortcutWorks: false)))
        #expect(r.name == "setup_closed")
        #expect(r.properties == version.merging(["accessibility": .bool(true), "shortcut_works": .bool(false)]) { $1 })
    }
}
