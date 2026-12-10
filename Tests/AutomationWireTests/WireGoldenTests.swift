import AutomationWire
import Foundation
import HintCore
import Testing

/// Pins the sorted encoding of the reply, so a change to the wire types cannot change what es-dev reads.
/// Record with `WIRE_GOLDEN_RECORD=1 swift test --filter WireGoldenTests`.
struct WireGoldenTests {
    static let golden = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Golden")
    static let record = ProcessInfo.processInfo.environment["WIRE_GOLDEN_RECORD"] == "1"

    static let rect = RectDump(x: 10, y: 20.5, width: 30, height: 40)

    static let scan = ScanDump(
        durationMs: 123.5, nodesRead: 456, candidatesBeforeOcclusion: 78, candidates: 9,
        apps: [
            AppScanDump(pid: 101, extrasOnly: false, roots: ["menuBar", "window:42", "statusItems", "dock"], durationMs: 12.25, nodesRead: 300, stop: nil, candidates: 5, webAreaResults: [3, 0], webFlags: ["AXEnhancedUserInterface": "set", "AXManualAccessibility": "unresponsive"]),
            AppScanDump(pid: 102, extrasOnly: true, roots: [], durationMs: 1, nodesRead: 0, stop: .budget, candidates: 0, webAreaResults: [], webFlags: [:]),
            AppScanDump(pid: 103, extrasOnly: true, roots: ["statusItems"], durationMs: 2, nodesRead: 4, stop: .unresponsive, candidates: 1, webAreaResults: [], webFlags: [:]),
            AppScanDump(pid: 104, extrasOnly: false, roots: ["window:7"], durationMs: 3, nodesRead: 5000, stop: .nodeLimit, candidates: 2, webAreaResults: [], webFlags: [:]),
        ],
        droppedStatusItems: [StatusItemDuplicateDump(frame: rect, keptPid: 101, droppedPid: 103)]
    )

    static let hints = [
        HintDump(label: "AA", pid: 101, surface: .window(WindowID(42)), frame: rect),
        HintDump(label: "AS", pid: 101, surface: .menuBar, frame: rect),
        HintDump(label: "AD", pid: 103, surface: .statusItem, frame: rect),
        HintDump(label: "AF", pid: 1, surface: .dock, frame: rect),
    ]

    static func snapshot(_ phase: SessionPhase) -> SessionSnapshot {
        SessionSnapshot(
            phase: phase, typed: phase == .showing ? "A" : "", hints: phase == .showing ? hints : [],
            overlayPanels: [rect], accessibilityTrusted: true, triggerRegistered: true,
            trigger: TriggerDump(keyCode: 49, modifiers: 3), lastScan: scan,
            lastPerform: PerformDump(pid: 101, surface: .window(WindowID(42)), plan: "raise, press", act: "press: success", frontmostBefore: false, frontmostAfter: true),
            appWindow: nil
        )
    }

    static let cases: [(name: String, value: SessionSnapshot)] =
        [SessionPhase.idle, .scanning, .showing, .performing].map { ("reply-\($0.rawValue)", snapshot($0)) }
        + [("perform-surfaces", SessionSnapshot(
            phase: .idle, typed: "", hints: [], overlayPanels: [], accessibilityTrusted: false, triggerRegistered: false,
            trigger: TriggerDump(keyCode: 0, modifiers: 0), lastScan: nil,
            lastPerform: PerformDump(pid: 1, surface: .dock, plan: "click", act: "click", frontmostBefore: nil, frontmostAfter: nil),
            appWindow: rect
        ))]

    /// The e2e log's settings. The app's reply uses a bare `JSONEncoder`, whose key order changes per
    /// process, so its bytes cannot be pinned; it is compared as parsed JSON instead.
    static func sortedEncoder() -> JSONEncoder {
        let sorted = JSONEncoder()
        sorted.outputFormatting = [.prettyPrinted, .sortedKeys]
        return sorted
    }

    static func parsed(_ data: Data) throws -> NSObject {
        try JSONSerialization.jsonObject(with: data) as! NSObject
    }

    @Test func bytesMatchGolden() throws {
        for (name, value) in Self.cases {
            let url = Self.golden.appendingPathComponent("\(name).json")
            let reply = AutomationReply(id: "r1", error: nil, snapshot: value)
            let bytes = try Self.sortedEncoder().encode(reply)
            if Self.record {
                try FileManager.default.createDirectory(at: Self.golden, withIntermediateDirectories: true)
                try bytes.write(to: url)
                continue
            }
            let expected = try Data(contentsOf: url)
            #expect(bytes == expected, "\(url.lastPathComponent) differs")
            #expect(try Self.parsed(JSONEncoder().encode(reply)) == Self.parsed(expected), "\(url.lastPathComponent) bare encoding differs")
            #expect(try JSONDecoder().decode(AutomationReply.self, from: expected) == reply)
        }
    }

    @Test func everyStopReasonRoundTrips() throws {
        for stop in StopReason.allCases {
            #expect(try JSONDecoder().decode(StopReason.self, from: JSONEncoder().encode(stop)) == stop)
        }
    }

    @Test func unknownSpellingsDoNotDecode() {
        let decoder = JSONDecoder()
        #expect(throws: DecodingError.self) { try decoder.decode(StopReason.self, from: Data(#""deadline""#.utf8)) }
        #expect(throws: DecodingError.self) { try decoder.decode(Surface.self, from: Data(#""statusItems""#.utf8)) }
        #expect(throws: DecodingError.self) { try decoder.decode(Surface.self, from: Data(#""window:x""#.utf8)) }
        #expect(throws: DecodingError.self) { try decoder.decode(SessionPhase.self, from: Data(#""Idle""#.utf8)) }
    }
}
