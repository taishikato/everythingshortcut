import Foundation

/// The transport the official build links in. A source build has none.
@MainActor
public protocol DiagnosticsSink: AnyObject {
    /// The official build's privacy policy. Settings links to it.
    var privacyPolicy: URL { get }
    /// Called once at launch before any record, and again each time the user flips the switch.
    /// Off means send nothing from then on, crash reports included.
    func setSharing(_ on: Bool, installID: String)
    /// Called only while sharing is on.
    func record(_ record: DiagnosticRecord)
}
