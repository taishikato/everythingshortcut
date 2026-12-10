import Foundation
import Testing
import Diagnostics

@MainActor
private final class FakeSettings: DiagnosticsSettings {
    var shareDiagnostics: Bool
    private(set) var installIDReads = 0
    init(sharing: Bool) { shareDiagnostics = sharing }
    var installID: String {
        installIDReads += 1
        return "00000000-0000-0000-0000-000000000001"
    }
}

@MainActor
private final class FakeSink: DiagnosticsSink {
    let privacyPolicy = URL(string: "https://example.com/privacy")!
    private(set) var sharingCalls: [(on: Bool, installID: String)] = []
    private(set) var records: [DiagnosticRecord] = []
    func setSharing(_ on: Bool, installID: String) { sharingCalls.append((on, installID)) }
    func record(_ record: DiagnosticRecord) { records.append(record) }
}

@MainActor
struct DiagnosticsGateTests {
    @Test func withoutASinkNothingIsSentAndNoInstallIDIsRead() {
        let settings = FakeSettings(sharing: true)
        var gate = DiagnosticsGate(sink: nil, settings: settings, appVersion: "1.2.3")
        #expect(!gate.sharing, "a stored true does not turn sharing on without a sink")
        gate.report(.appLaunched)
        gate.setSharing(false)
        #expect(settings.shareDiagnostics, "no write without a sink")
        gate.setSharing(true)
        #expect(!gate.sharing, "turning sharing on does nothing without a sink")
        #expect(settings.shareDiagnostics)
        #expect(gate.privacyPolicy == nil)
        #expect(settings.installIDReads == 0)
    }

    @Test func sharingOnForwardsEachRecord() {
        let settings = FakeSettings(sharing: true)
        let sink = FakeSink()
        let gate = DiagnosticsGate(sink: sink, settings: settings, appVersion: "1.2.3")
        gate.report(.appLaunched)
        #expect(sink.sharingCalls.map(\.on) == [true])
        #expect(sink.records.map(\.name) == ["app_launched"])
    }

    /// Today's behavior, pinned on purpose: with a sink, the install id is read (and so made) once at launch
    /// even when sharing is off, because `setSharing(false, installID:)` takes one.
    /// Changing that is a product decision, so a change to it edits this test.
    @Test func withASinkTheInstallIDIsReadOnceEvenWhenSharingIsOff() {
        let settings = FakeSettings(sharing: false)
        let sink = FakeSink()
        let gate = DiagnosticsGate(sink: sink, settings: settings, appVersion: "1.2.3")
        gate.report(.appLaunched)
        #expect(sink.records.isEmpty)
        #expect(sink.sharingCalls.map(\.on) == [false])
        #expect(sink.sharingCalls.map(\.installID) == ["00000000-0000-0000-0000-000000000001"])
        #expect(settings.installIDReads == 1)
    }

    @Test func turningSharingOffStopsRecordsAndIsStored() {
        let settings = FakeSettings(sharing: true)
        let sink = FakeSink()
        var gate = DiagnosticsGate(sink: sink, settings: settings, appVersion: "1.2.3")
        gate.setSharing(false)
        gate.report(.appLaunched)
        #expect(sink.records.isEmpty)
        #expect(!settings.shareDiagnostics)
        #expect(sink.sharingCalls.map(\.on) == [true, false])
        #expect(settings.installIDReads == 1)
    }
}
