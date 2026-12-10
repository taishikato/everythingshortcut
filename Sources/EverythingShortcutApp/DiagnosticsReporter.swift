import Diagnostics
import Foundation
import Observation

/// The app's observable face of `DiagnosticsGate`, which decides what reaches the sink.
@MainActor
@Observable
final class DiagnosticsReporter {
    private var gate: DiagnosticsGate

    init(sink: (any DiagnosticsSink)?, appVersion: String) {
        gate = DiagnosticsGate(sink: sink, settings: StoredDiagnosticsSettings(), appVersion: appVersion)
    }

    /// Nil without a sink, which is what hides the Diagnostics section.
    var privacyPolicy: URL? { gate.privacyPolicy }

    var sharing: Bool {
        get { gate.sharing }
        set { gate.setSharing(newValue) }
    }

    func report(_ event: UsageEvent) { gate.report(event) }
}

@MainActor
private final class StoredDiagnosticsSettings: DiagnosticsSettings {
    var shareDiagnostics: Bool {
        get { SettingsStore.shareDiagnostics }
        set { SettingsStore.shareDiagnostics = newValue }
    }

    var installID: String { SettingsStore.installID }
}
