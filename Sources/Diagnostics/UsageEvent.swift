import HintCore

public enum DiagnosticValue: Hashable, Sendable {
    case string(String)
    case int(Int)
    case bool(Bool)
}

/// One anonymous usage record, ready for a sink. Its init is fileprivate, so only this file can build one,
/// and this file is the whole list of what can leave the Mac.
public struct DiagnosticRecord: Hashable, Sendable {
    // Stored privately, so an extension in another file cannot build one by assigning them.
    private let storedName: String
    private let storedProperties: [String: DiagnosticValue]
    public var name: String { storedName }
    public var properties: [String: DiagnosticValue] { storedProperties }

    fileprivate init(name: String, properties: [String: DiagnosticValue]) {
        storedName = name
        storedProperties = properties
    }
}

/// What one scan cost, with nothing about what it found.
public struct ScanSummary: Hashable, Sendable {
    public let milliseconds: Int
    public let apps: Int

    public init(milliseconds: Int, apps: Int) {
        self.milliseconds = milliseconds
        self.apps = apps
    }
}

/// Everything the app can report. Nothing derived from Accessibility ever leaves: no labels,
/// no element or window titles, no window ids, no app names or bundle ids, and no keystrokes.
/// Only the cases and fields below exist, and each one is a count, a flag or a fixed name.
public enum UsageEvent: Hashable, Sendable {
    case appLaunched
    case session(SessionOutcome, scan: ScanSummary?)
    case shortcutChanged(isStandard: Bool)
    case launchAtLoginChanged(enabled: Bool)
    case setupClosed(SetupFacts)

    public func record(appVersion: String) -> DiagnosticRecord {
        var properties: [String: DiagnosticValue] = ["app_version": .string(appVersion)]
        let name: String
        switch self {
        case .appLaunched:
            name = "app_launched"
        case .session(let outcome, let scan):
            name = "labels_session"
            properties.merge(Self.properties(of: outcome)) { $1 }
            if let scan {
                properties["scan_ms"] = .int(scan.milliseconds)
                properties["scan_apps"] = .int(scan.apps)
            }
        case .shortcutChanged(let isStandard):
            name = "shortcut_changed"
            properties["standard"] = .bool(isStandard)
        case .launchAtLoginChanged(let enabled):
            name = "launch_at_login_changed"
            properties["enabled"] = .bool(enabled)
        case .setupClosed(let facts):
            name = "setup_closed"
            properties["accessibility"] = .bool(facts.trusted)
            properties["shortcut_works"] = .bool(facts.shortcutWorks)
        }
        return DiagnosticRecord(name: name, properties: properties)
    }

    private static func properties(of outcome: SessionOutcome) -> [String: DiagnosticValue] {
        switch outcome {
        case .chose(let surface, let hints):
            ["outcome": .string("chose"), "surface": .string(name(of: surface)), "hints": .int(hints)]
        case .cancelled(let stage, let cause):
            ["outcome": .string("cancelled"), "stage": .string(name(of: stage)), "cancelled_by": .string(name(of: cause))]
        case .noHints:
            ["outcome": .string("no_hints")]
        case .refused(let alert):
            ["outcome": .string("refused"), "refused_because": .string(name(of: alert))]
        case .keyCaptureLost(let stage):
            ["outcome": .string("key_capture_lost"), "stage": .string(name(of: stage))]
        }
    }

    /// The window's id stays behind. Only the kind of surface leaves.
    private static func name(of surface: Surface) -> String {
        switch surface {
        case .window: "window"
        case .menuBar: "menu_bar"
        case .statusItem: "status_item"
        case .dock: "dock"
        }
    }

    private static func name(of stage: SessionStage) -> String {
        switch stage {
        case .scanning: "scanning"
        case .showing: "showing"
        }
    }

    private static func name(of cause: Cancellation) -> String {
        switch cause {
        case .shortcut: "shortcut"
        case .escape: "escape"
        case .mouse: "mouse"
        }
    }

    private static func name(of alert: Alert) -> String {
        switch alert {
        case .needsAccessibility: "accessibility"
        case .secureInputActive: "secure_input"
        case .noHints: "no_hints"
        case .noMatch: "no_match"
        case .keyCaptureLost: "key_capture_lost"
        }
    }
}
