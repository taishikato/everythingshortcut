import Diagnostics
import Foundation
import Observation

/// The one gate between the app and the sink. It forwards a record only while the user shares diagnostics.
/// Without a sink it holds nothing, reports nothing, and never makes an install id.
@MainActor
@Observable
final class DiagnosticsReporter {
    private struct Link {
        let sink: any DiagnosticsSink
        let installID: String
    }

    @ObservationIgnored private let link: Link?
    @ObservationIgnored private let appVersion: String
    private var shares: Bool

    init(sink: (any DiagnosticsSink)?, appVersion: String) {
        self.appVersion = appVersion
        guard let sink else {
            link = nil
            shares = false
            return
        }
        let link = Link(sink: sink, installID: SettingsStore.installID)
        self.link = link
        shares = SettingsStore.shareDiagnostics
        sink.setSharing(shares, installID: link.installID)
    }

    /// Nil without a sink, which is what hides the Diagnostics section.
    var privacyPolicy: URL? { link?.sink.privacyPolicy }

    var sharing: Bool {
        get { shares }
        set {
            guard let link else { return }
            shares = newValue
            SettingsStore.shareDiagnostics = newValue
            link.sink.setSharing(newValue, installID: link.installID)
        }
    }

    func report(_ event: UsageEvent) {
        guard let link, shares else { return }
        link.sink.record(event.record(appVersion: appVersion))
    }
}
