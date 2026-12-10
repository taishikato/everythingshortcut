import Foundation

/// Where the sharing switch and the install id live. The app keeps them in `UserDefaults`; tests keep them in memory.
@MainActor
package protocol DiagnosticsSettings: AnyObject {
    var shareDiagnostics: Bool { get set }
    /// Made on the first read and kept, so records from one Mac can be told apart and nothing more.
    var installID: String { get }
}

/// The one gate between the app and the sink. It forwards a record only while the user shares diagnostics.
/// Without a sink it holds nothing, reports nothing, and never reads or makes an install id.
@MainActor
package struct DiagnosticsGate {
    private struct Link {
        let sink: any DiagnosticsSink
        let settings: any DiagnosticsSettings
        let installID: String
    }

    private let link: Link?
    private let appVersion: String
    package private(set) var sharing: Bool

    package init(sink: (any DiagnosticsSink)?, settings: any DiagnosticsSettings, appVersion: String) {
        self.appVersion = appVersion
        guard let sink else {
            link = nil
            sharing = false
            return
        }
        let link = Link(sink: sink, settings: settings, installID: settings.installID)
        self.link = link
        sharing = settings.shareDiagnostics
        sink.setSharing(sharing, installID: link.installID)
    }

    /// Nil without a sink, which is what hides the Diagnostics section.
    package var privacyPolicy: URL? { link?.sink.privacyPolicy }

    package mutating func setSharing(_ on: Bool) {
        guard let link else { return }
        sharing = on
        link.settings.shareDiagnostics = on
        link.sink.setSharing(on, installID: link.installID)
    }

    package func report(_ event: UsageEvent) {
        guard let link, sharing else { return }
        link.sink.record(event.record(appVersion: appVersion))
    }
}
