/// One clickable element found by a scan, before labeling.
/// `Target` is the shell's handle for acting on the element later. The core never inspects it.
public struct Candidate<Target: Sendable>: Sendable {
    public let target: Target
    public let pid: PID
    public let surface: Surface
    /// Visible frame: the element frame clipped by its window and scroll areas.
    public let frame: GlobalRect

    public init(target: Target, pid: PID, surface: Surface, frame: GlobalRect) {
        self.target = target
        self.pid = pid
        self.surface = surface
        self.frame = frame
    }

    /// Where occlusion is tested and where a synthesized click lands.
    public var hitPoint: GlobalPoint { frame.center }
    /// Where the badge's top-left corner goes, as in Vimium.
    public var anchor: GlobalPoint { frame.origin }
}

public struct Hint<Target: Sendable>: Sendable {
    public let label: String
    public let candidate: Candidate<Target>
}

/// The hints on screen and what has been typed so far.
/// Invariant: `typed` is a prefix of at least one label, or empty.
public struct Board<Target: Sendable>: Sendable {
    public let hints: [Hint<Target>]
    public fileprivate(set) var typed: String = ""

    public var matching: [Hint<Target>] { hints.filter { $0.label.hasPrefix(typed) } }
}

public struct ScanID: Hashable, Sendable {
    public let raw: UInt64
}

public enum Phase<Target: Sendable>: Sendable {
    case idle
    /// Waiting for the scan with this id. Results with any other id are stale and dropped.
    case scanning(ScanID)
    case showing(Board<Target>)
    /// The chosen element is being acted on. Keys already flow to apps again.
    case performing(Target)
}

public enum Alert: Hashable, Sendable {
    case needsAccessibility
    /// Secure Event Input (a focused password field) blinds the event tap, so typed labels
    /// would reach the password field. Refuse to start instead.
    case secureInputActive
    case noHints
    case noMatch
    case keyCaptureLost
}

/// Facts the shell checks on a trigger press. The reducer decides what they mean.
public enum TriggerGate: Hashable, Sendable {
    case ready
    case blocked(Alert)
}

public enum Event<Target: Sendable>: Sendable {
    /// The Carbon hotkey fired. The only source of trigger presses (see `KeyRouting.route`).
    case trigger(TriggerGate)
    case scanned(ScanID, [Candidate<Target>])
    case key(KeyInput)
    /// A mouse button went down anywhere. The click itself passes through to its target.
    case mouseDown
    /// The action finished, succeeded or not.
    case performed
    /// The event tap could not be created or re-enabled.
    case keyCaptureLost
    /// The user chose new settings. They apply at once when idle, otherwise when the session ends.
    case configure(UserSettings)
}

public enum SessionStage: Hashable, Sendable {
    case scanning
    case showing
}

public enum Cancellation: Hashable, Sendable {
    case shortcut
    case escape
    case mouse
}

/// How one press of the shortcut ended. Built by the reducer from its own state only.
public enum SessionOutcome: Hashable, Sendable {
    /// `hints` is how many labels were on screen when the label was completed.
    case chose(Surface, hints: Int)
    case cancelled(SessionStage, by: Cancellation)
    case noHints
    /// Only `needsAccessibility` and `secureInputActive` refuse a trigger.
    case refused(Alert)
    case keyCaptureLost(SessionStage)

    /// Whether a scan finished in this session, so the shell may attach its stats.
    public var scanned: Bool {
        switch self {
        case .chose, .noHints, .cancelled(.showing, _), .keyCaptureLost(.showing): true
        case .cancelled(.scanning, _), .keyCaptureLost(.scanning), .refused: false
        }
    }
}

/// Commands for the shell. The shell runs them in order and never decides policy.
public enum Effect<Target: Sendable>: Sendable {
    case startScan(ScanID)
    case cancelScan
    /// Enable or disable the keyboard event tap. Idempotent in the shell.
    case captureKeys(Bool)
    /// Draw exactly this board, or nothing. Declarative, so a repeat is harmless.
    case render(Board<Target>?)
    case perform(Target)
    case alert(Alert)
    /// Register the trigger and retune key capture for these settings. Only ever emitted at idle.
    case applySettings(UserSettings)
    /// The session is over. Always the last effect of its row, before any pending `applySettings`.
    case sessionEnded(SessionOutcome)
}

/// The hint session. The single owner of session state is the `HintController` that holds this value.
///
/// Transition table (anything not listed is a no-op):
///
///     idle        trigger(ready)     -> scanning(new id)  [captureKeys(true), startScan]
///     idle        trigger(blocked a) -> idle              [alert(a), ended(refused(a))]
///     scanning    trigger | escape | mouseDown -> idle    [cancelScan, captureKeys(false), ended(cancelled(scanning, by))]
///     scanning(i) scanned(i, [])     -> idle              [captureKeys(false), alert(noHints), ended(noHints)]
///     scanning(i) scanned(i, cs)     -> showing           [render(board)]
///     showing     trigger | escape | mouseDown -> idle    [render(nil), captureKeys(false), ended(cancelled(showing, by))]
///     showing     backspace          -> showing           [render(board)]       (no-op when typed is empty)
///     showing     letter, no match   -> showing           [alert(noMatch)]      (typed unchanged)
///     showing     letter, exact      -> performing(t)     [render(nil), captureKeys(false), perform(t), ended(chose)]
///     showing     letter, prefix     -> showing           [render(board)]
///     performing  performed          -> idle              []
///     scanning|showing keyCaptureLost -> idle             [cancelScan?, render(nil)?, captureKeys(false), alert, ended(keyCaptureLost)]
///     idle        configure(s)       -> idle              [applySettings(s)]
///     other       configure(s)       -> unchanged         []                    (s waits as pending, the last one wins)
///     any row that lands in idle with s pending           [..., applySettings(s)]
///
/// `ended` is `sessionEnded`. Trigger cancels `by` shortcut, escape by escape, and mouseDown by mouse.
/// A session ends at the exact match, not at `performed`, because what follows is the shell's AX call.
/// Settings never change mid-session, so the trigger that ends a session is the one that started it.
/// Scan ids make stale results harmless. A cancelled scan's `scanned` event matches no state.
/// A trigger or mouse-down while performing is ignored, so our own synthesized click cannot end it.
/// Performing lasts one AX call plus at most one click.
public struct HintMachine<Target: Sendable>: Sendable {
    public private(set) var phase: Phase<Target> = .idle
    private let alphabet: Alphabet
    /// Invariant: nil whenever `phase` is idle.
    private var pending: UserSettings?
    private var scansStarted: UInt64 = 0

    public init(alphabet: Alphabet) { self.alphabet = alphabet }

    public mutating func send(_ event: Event<Target>) -> [Effect<Target>] {
        var effects = transition(event)
        if case .idle = phase, let next = pending {
            pending = nil
            effects.append(.applySettings(next))
        }
        return effects
    }

    private mutating func transition(_ event: Event<Target>) -> [Effect<Target>] {
        switch (phase, event) {
        case (.idle, .configure(let next)):
            return [.applySettings(next)]

        case (_, .configure(let next)):
            pending = next
            return []

        case (.idle, .trigger(.ready)):
            scansStarted += 1
            let id = ScanID(raw: scansStarted)
            phase = .scanning(id)
            return [.captureKeys(true), .startScan(id)]

        case (.idle, .trigger(.blocked(let alert))):
            return [.alert(alert), .sessionEnded(.refused(alert))]

        case (.scanning, .trigger): return cancelScanning(by: .shortcut)
        case (.scanning, .key(.escape)): return cancelScanning(by: .escape)
        case (.scanning, .mouseDown): return cancelScanning(by: .mouse)

        case (.scanning(let current), .scanned(let id, let candidates)) where id == current:
            guard !candidates.isEmpty else {
                phase = .idle
                return [.captureKeys(false), .alert(.noHints), .sessionEnded(.noHints)]
            }
            let board = Board(hints: Self.label(candidates, alphabet: alphabet))
            phase = .showing(board)
            return [.render(board)]

        case (.showing, .trigger): return cancelShowing(by: .shortcut)
        case (.showing, .key(.escape)): return cancelShowing(by: .escape)
        case (.showing, .mouseDown): return cancelShowing(by: .mouse)

        case (.showing(var board), .key(.backspace)):
            guard !board.typed.isEmpty else { return [] }
            board.typed.removeLast()
            phase = .showing(board)
            return [.render(board)]

        case (.showing(var board), .key(.letter(let c))):
            let typed = board.typed + String(c)
            let matches = board.hints.filter { $0.label.hasPrefix(typed) }
            if matches.isEmpty { return [.alert(.noMatch)] }
            if matches.count == 1, matches[0].label == typed {
                let chosen = matches[0].candidate
                phase = .performing(chosen.target)
                return [.render(nil), .captureKeys(false), .perform(chosen.target),
                        .sessionEnded(.chose(chosen.surface, hints: board.hints.count))]
            }
            board.typed = typed
            phase = .showing(board)
            return [.render(board)]

        case (.performing, .performed):
            phase = .idle
            return []

        case (.scanning, .keyCaptureLost):
            phase = .idle
            return [.cancelScan, .captureKeys(false), .alert(.keyCaptureLost), .sessionEnded(.keyCaptureLost(.scanning))]

        case (.showing, .keyCaptureLost):
            phase = .idle
            return [.render(nil), .captureKeys(false), .alert(.keyCaptureLost), .sessionEnded(.keyCaptureLost(.showing))]

        default:
            return []
        }
    }

    private mutating func cancelScanning(by cause: Cancellation) -> [Effect<Target>] {
        phase = .idle
        return [.cancelScan, .captureKeys(false), .sessionEnded(.cancelled(.scanning, by: cause))]
    }

    private mutating func cancelShowing(by cause: Cancellation) -> [Effect<Target>] {
        phase = .idle
        return [.render(nil), .captureKeys(false), .sessionEnded(.cancelled(.showing, by: cause))]
    }

    /// Reading order (top to bottom, then left to right) gets labels shortest first,
    /// so the menu bar and toolbars get the single-letter labels.
    static func label(_ candidates: [Candidate<Target>], alphabet: Alphabet) -> [Hint<Target>] {
        let ordered = candidates.sorted { a, b in
            a.anchor.y != b.anchor.y ? a.anchor.y < b.anchor.y : a.anchor.x < b.anchor.x
        }
        let labels = LabelGenerator.labels(count: ordered.count, alphabet: alphabet)
        return zip(labels, ordered).map { Hint(label: $0, candidate: $1) }
    }
}

extension Candidate: Equatable where Target: Equatable {}
extension Hint: Equatable where Target: Equatable {}
extension Board: Equatable where Target: Equatable {}
extension Phase: Equatable where Target: Equatable {}
extension Event: Equatable where Target: Equatable {}
extension Effect: Equatable where Target: Equatable {}
