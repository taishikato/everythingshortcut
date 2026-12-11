import AppKit
import ApplicationServices
import Badge
#if DEBUG
import Desktop
#endif
import Diagnostics
import HintCore
import ServiceManagement
import SwiftUI

/// The app's one window. It is first-run setup until setup was finished or skipped once, and Settings
/// after that, and either way it lists what still needs the user. AppKit owns the window, because the app
/// is `.accessory` and opens it from the status menu or a reopen. SwiftUI draws the grouped form inside it.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let model: SettingsModel
    private let window: NSWindow
    private var trustWatch: Task<Void, Never>?
    private var occlusionObserver: NSObjectProtocol?
    private var spaceObserver: NSObjectProtocol?

    init(controller: HintController, statusItem: NSStatusItem, diagnostics: DiagnosticsReporter) {
        model = SettingsModel(controller: controller, statusItem: statusItem, diagnostics: diagnostics)
        let hosting = NSHostingController(rootView: SettingsView(model: model))
        hosting.sizingOptions = .preferredContentSize
        window = NSWindow(contentViewController: hosting)
        super.init()
        window.styleMask = [.titled, .closable]
        // Opened from another Space or over a full-screen app, the window comes to the user's Space.
        // Without this, activating the app (a reopen, or a label press on one of its controls) switched
        // to the window's old Space, measured over a full-screen app, and the user lost the window.
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        model.onComeForward = { [weak self] in self?.comeForward() }
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.followActiveSpace() }
        }
        model.onClose = { [weak self] in self?.window.performClose(nil) }
        // When launch opens this window, the status item's window may not have its occlusion state yet.
        if let itemWindow = statusItem.button?.window {
            occlusionObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: itemWindow, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.model.refreshMenuBarIcon() }
            }
        }
    }

    /// The app is `.accessory`, which macOS never treats as the selected app: no Dock icon, no ⌘Tab entry,
    /// no menu bar. So the app is regular while the window is open and goes back to `.accessory` on close.
    func show() {
        model.refresh()
        window.title = model.guide.isComplete ? "Everything Shortcut Settings" : "Welcome to Everything Shortcut"
        NSApp.setActivationPolicy(.regular)
        window.makeKeyAndOrderFront(nil)
        comeForward()
        watchTrust()
    }

    func refresh() { model.refresh() }

    func settingsApplied() { model.settingsApplied() }

    /// Activation is only a request, which macOS may refuse an agent app (cooperative activation),
    /// so the window is also ordered above the app the user is in.
    private func comeForward() {
        NSApp.activate()
        window.orderFrontRegardless()
    }

    /// Opening the app from a full-screen app's Space switches to a desktop Space after `show` ordered the
    /// window, which stayed behind on the full-screen Space (measured with a reopen). So while the app is active,
    /// a Space change brings the window along, and `moveToActiveSpace` moves it instead of switching back.
    private func followActiveSpace() {
        guard NSApp.isActive, window.isVisible, !window.isOnActiveSpace else { return }
        window.makeKeyAndOrderFront(nil)
    }

    /// No public API tells the app that Accessibility was turned on, so while the window is open without it,
    /// it reads the grant every 0.5 s and stops at the grant or on close.
    private func watchTrust() {
        guard trustWatch == nil, !model.guide.facts.trusted else { return }
        trustWatch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, let self else { return }
                self.model.refreshTrust()
                if self.model.guide.facts.trusted {
                    self.trustWatch = nil
                    return
                }
            }
        }
    }

    /// Accessibility and Login Items change in System Settings, so coming back reads them again.
    func windowDidBecomeKey(_ notification: Notification) {
        model.refresh()
        watchTrust()
    }

    func windowDidResignKey(_ notification: Notification) { model.stopRecording() }

    /// Skip Setup, Done, Command-W and the close button all end here, and each one completes setup.
    func windowWillClose(_ notification: Notification) {
        model.stopRecording()
        trustWatch?.cancel()
        trustWatch = nil
        model.dismissed()
        NSApp.setActivationPolicy(.accessory)
    }

    #if DEBUG
    /// The window in global display space for the automation snapshot. Nil while it is not on screen.
    var windowFrame: GlobalRect? {
        guard window.isVisible else { return nil }
        return GlobalRect(AppKitRect(window.frame), primaryDisplayHeight: Desktop.displays().primary?.bounds.height ?? 0)
    }
    #endif
}

/// The window's state. `guide` decides what the checklist shows.
/// A shortcut change goes through `apply`, which persists it and hands it to the reducer.
/// The reducer decides when it takes effect, and `refresh` redraws from the applied settings once it has.
@MainActor
@Observable
final class SettingsModel {
    private(set) var chord = ""
    private(set) var shortcut = ShortcutStatus.registered
    private(set) var triggerError = ""
    private(set) var isRecording = false
    private(set) var loginItem = SMAppService.Status.notRegistered
    private(set) var loginItemError = ""
    private(set) var guide: SetupGuide
    private(set) var menuBarIcon = MenuBarIcon.hidden
    private(set) var labelAppearance = HintConfig.standard.labelAppearance

    @ObservationIgnored var onComeForward: () -> Void = {}
    @ObservationIgnored var onClose: () -> Void = {}

    @ObservationIgnored private let controller: HintController
    @ObservationIgnored private let statusItem: NSStatusItem
    @ObservationIgnored private let diagnostics: DiagnosticsReporter
    @ObservationIgnored private let layout = KeyboardLayout()
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var shownShortcut: (trigger: HotKey, registration: HotKeyCenter.Registration)?

    private static let accessibilityPane = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!

    let version = "Version \(Bundle.main.shortVersion)"

    init(controller: HintController, statusItem: NSStatusItem, diagnostics: DiagnosticsReporter) {
        self.controller = controller
        self.statusItem = statusItem
        self.diagnostics = diagnostics
        guide = SetupGuide(facts: Self.facts(of: controller), isComplete: SettingsStore.setupComplete)
        refresh()
    }

    /// The one place that reads the checklist's facts from macOS. AppDelegate's launch decision uses it too.
    static func facts(of controller: HintController) -> SetupFacts {
        SetupFacts(
            trusted: AXIsProcessTrusted(),
            shortcutWorks: HotKeyCenter.status(controller.triggerRegistration, for: controller.settings.trigger).works
        )
    }

    func refresh() {
        chord = layout.name(of: controller.settings.trigger)
        labelAppearance = controller.settings.labelAppearance
        shownShortcut = (controller.settings.trigger, controller.triggerRegistration)
        shortcut = HotKeyCenter.status(controller.triggerRegistration, for: controller.settings.trigger)
        loginItem = SMAppService.mainApp.status
        refreshMenuBarIcon()
        send(.refreshed(Self.facts(of: controller)))
    }

    func settingsApplied() {
        guard let shownShortcut, shownShortcut.trigger == controller.settings.trigger, shownShortcut.registration == controller.triggerRegistration else {
            refresh()
            return
        }
        labelAppearance = controller.settings.labelAppearance
    }

    /// The 0.5 s watch reads only the grant, and refreshes everything when it changed.
    func refreshTrust() {
        guard AXIsProcessTrusted() != guide.facts.trusted else { return }
        refresh()
    }

    /// Held while labels show: the overlay covers the status item, and the row must not move under them.
    func refreshMenuBarIcon() {
        guard case .idle = controller.phase else { return }
        menuBarIcon = Self.menuBarIcon(of: statusItem)
    }

    private static func menuBarIcon(of item: NSStatusItem) -> MenuBarIcon {
        guard let window = item.button?.window else { return .hidden }
        var notchGap: Range<Double>?
        if let left = window.screen?.auxiliaryTopLeftArea, let right = window.screen?.auxiliaryTopRightArea, left.maxX < right.minX {
            notchGap = Double(left.maxX)..<Double(right.minX)
        }
        return MenuBarIcon.judge(
            itemMinX: window.frame.minX, itemWidth: window.frame.width,
            notchGap: notchGap, windowVisible: window.occlusionState.contains(.visible)
        )
    }

    func setLabelAppearance<Value>(_ field: WritableKeyPath<LabelAppearance, Value>, to value: Value) {
        var settings = SettingsStore.load()
        settings.labelAppearance[keyPath: field] = value
        apply(settings)
    }

    func labelBinding<Value>(_ field: WritableKeyPath<LabelAppearance, Value>) -> Binding<Value> {
        Binding { self.labelAppearance[keyPath: field] } set: { self.setLabelAppearance(field, to: $0) }
    }

    func restoreLabelDefaults() {
        var settings = SettingsStore.load()
        settings.labelAppearance = .standard
        apply(settings)
    }

    /// On while macOS has the login item, including while it waits for the user's approval.
    var launchesAtLogin: Bool {
        get { loginItem == .enabled || loginItem == .requiresApproval }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                loginItemError = ""
                diagnostics.report(.launchAtLoginChanged(enabled: newValue))
            } catch {
                loginItemError = error.localizedDescription
            }
            refresh()
        }
    }

    /// The reporter's observed flag, so the switch redraws when it flips.
    var sharesDiagnostics: Bool {
        get { diagnostics.sharing }
        set { diagnostics.sharing = newValue }
    }

    /// Nil in a build with no sink, which shows no Diagnostics section.
    var privacyPolicy: URL? { diagnostics.privacyPolicy }

    /// The one caller of the system prompt (scripts/check-invariants.sh enforces it). macOS shows the prompt
    /// only while it has no entry for the app, and the call creates that entry, so it always runs. From the
    /// second request on the prompt stays silent, so the pane opens as well.
    /// The key is the value of `kAXTrustedCheckOptionPrompt`, a C global that Swift 6 rejects as shared mutable state.
    func requestAccessibility() {
        let promptedBefore = SettingsStore.accessibilityPrompted
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        if promptedBefore { NSWorkspace.shared.open(Self.accessibilityPane) }
        SettingsStore.accessibilityPrompted = true
        send(.askedForAccess)
    }

    /// Skip Setup and Done close the window, and closing is what completes setup.
    func finish() { onClose() }

    func dismissed() { send(.dismissed) }

    /// Opens the status item's menu, so the user sees where the icon is.
    func revealMenuBarIcon() {
        let button = statusItem.button
        // A press through a label runs this inside the press on the main thread, so the menu's tracking
        // loop starts a turn later, after the press returned.
        Task { button?.performClick(nil) }
    }

    func openLoginItemsSettings() { SMAppService.openSystemSettingsLoginItems() }

    func restoreDefaults() {
        stopRecording()
        applyShortcut(UserSettings.standard.trigger)
    }

    func toggleRecording() {
        if isRecording { stopRecording() } else { startRecording() }
    }

    /// The key monitor sees keys only while the app is active, and a label press on the shortcut button
    /// does not activate the app (see `AppProbe.perform`), so recording waits for the app to be active.
    private func startRecording() {
        guard NSApp.isActive else {
            onComeForward()
            return
        }
        controller.suspendTrigger()
        triggerError = ""
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let keyCode = event.keyCode
            let modifiers = Modifiers(event.modifierFlags)
            let consumed = MainActor.assumeIsolated { () -> Bool in
                guard let self else { return false }
                self.record(keyCode: keyCode, modifiers: modifiers)
                return true
            }
            return consumed ? nil : event
        }
        refresh()
    }

    private func record(keyCode: UInt16, modifiers: Modifiers) {
        if keyCode == VirtualKey.escape, modifiers.isEmpty {
            stopRecording()
            return
        }
        switch HotKey.validated(keyCode: keyCode, modifiers: modifiers) {
        case .failure(let error):
            triggerError = error.message
        case .success(let trigger):
            stopRecording()
            applyShortcut(trigger)
        }
    }

    /// Idempotent. Always gives the applied chord back to Carbon, so no path leaves the trigger suspended.
    func stopRecording() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        isRecording = false
        triggerError = ""
        controller.resumeTrigger()
        refresh()
    }

    private func applyShortcut(_ trigger: HotKey) {
        var settings = SettingsStore.load()
        settings.trigger = trigger
        apply(settings)
        diagnostics.report(.shortcutChanged(isStandard: trigger == UserSettings.standard.trigger))
    }

    private func apply(_ settings: UserSettings) {
        let parsed = UserSettings(stored: settings.stored)
        SettingsStore.save(parsed)
        controller.configure(parsed)
    }

    private func send(_ event: SetupEvent) {
        for effect in guide.send(event) {
            switch effect {
            case .persistComplete:
                SettingsStore.setupComplete = true
                diagnostics.report(.setupClosed(guide.facts))
            case .comeForward: onComeForward()
            }
        }
    }
}

/// The badge's amber, so the window carries the same tone as the labels on screen.
@MainActor private var accent: Color { Color(nsColor: BadgeStyle.fillBottom) }

struct SettingsView: View {
    @Bindable var model: SettingsModel
    @State private var page = SettingsPage.general

    var body: some View {
        let showsLabels = model.guide.isComplete && page == .labels
        VStack(spacing: 0) {
            if model.guide.isComplete {
                Picker("Page", selection: $page) {
                    ForEach(SettingsPage.allCases, id: \.self) { page in
                        Text(page.title).tag(page)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .padding(.top, 16)
            }
            if showsLabels {
                LabelsPage(model: model)
            } else {
                form
            }
            HStack {
                Spacer()
                if showsLabels {
                    Button("Restore Defaults", action: model.restoreLabelDefaults)
                } else if model.guide.isComplete {
                    Button("Restore Defaults", action: model.restoreDefaults)
                } else {
                    Button(model.guide.current == nil ? "Done" : "Skip Setup", action: model.finish)
                        .keyboardShortcut(model.guide.returnAction == .finish ? .defaultAction : nil)
                }
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .tint(accent)
    }

    private var form: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    AppIcon(size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Everything Shortcut").font(.title3.weight(.semibold))
                        Text("Click anything on screen from the keyboard.").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(model.version).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }

            Section {
                AccessRow(model: model)
                ShortcutRow(model: model)
                if model.guide.current == nil {
                    NextActionRow(model: model)
                }
            }

            Section {
                Toggle(isOn: $model.launchesAtLogin) {
                    Text("Launch at login")
                    if model.loginItem == .requiresApproval {
                        Text("Waiting for approval in System Settings > Login Items.")
                    }
                }
                .toggleStyle(.switch)
                if model.loginItem == .requiresApproval {
                    Button("Open Login Items…", action: model.openLoginItemsSettings)
                }
                if !model.loginItemError.isEmpty {
                    Text(model.loginItemError).foregroundStyle(.red)
                }
                MenuBarRow(model: model)
            }

            if let url = model.privacyPolicy {
                Section {
                    Toggle("Share Diagnostics", isOn: $model.sharesDiagnostics).toggleStyle(.switch)
                } header: {
                    Text("Diagnostics")
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Crash reports and anonymous usage statistics, such as how often labels open. What is on your screen never leaves your Mac.")
                            .foregroundStyle(.secondary)
                        Link("Privacy Policy", destination: url)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// One checklist row: its mark, its title with a trailing status or control, and what it says below.
private struct StepRow<Trailing: View, Content: View>: View {
    let step: SetupStep
    let guide: SetupGuide
    let title: String
    @ViewBuilder let trailing: Trailing
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            StepMark(step: step, guide: guide)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).font(.body.weight(.medium))
                    Spacer()
                    trailing
                }
                content
            }
        }
        .padding(.vertical, 2)
    }
}

/// A done step is a green check, the current step an amber number, a later step a gray number.
/// Never a yellow badge with a letter or number: on screen that means "type me".
private struct StepMark: View {
    let step: SetupStep
    let guide: SetupGuide

    var body: some View {
        let number = (SetupStep.allCases.firstIndex(of: step) ?? 0) + 1
        Group {
            if guide.isDone(step) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .accessibilityLabel("Done")
            } else {
                Image(systemName: "\(number).circle")
                    .foregroundStyle(guide.current == step ? AnyShapeStyle(accent) : AnyShapeStyle(.secondary))
                    .accessibilityLabel("Step \(number)")
            }
        }
        .font(.title3)
    }
}

private struct AccessRow: View {
    let model: SettingsModel

    var body: some View {
        let guide = model.guide
        StepRow(step: .access, guide: guide, title: "Accessibility") {
            Text(guide.facts.trusted ? "Allowed" : guide.accessAsked ? "Waiting…" : "Not allowed")
                .foregroundStyle(.secondary)
        } content: {
            if !guide.facts.trusted {
                Text(guide.accessAsked
                    ? "Turn on Everything Shortcut in the list. This window moves on by itself. Already on? Turn it off and on again."
                    : "Everything Shortcut needs Accessibility to see buttons and click them for you. What it sees never leaves your Mac.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Open System Settings", action: model.requestAccessibility)
                    .keyboardShortcut(guide.returnAction == .openSystemSettings ? .defaultAction : nil)
            }
        }
    }
}

private struct ShortcutRow: View {
    let model: SettingsModel

    var body: some View {
        let guide = model.guide
        StepRow(step: .shortcut, guide: guide, title: "Shortcut") {
            Button(action: model.toggleRecording) {
                Text(model.isRecording ? "Type a shortcut…" : model.chord)
                    .font(.body.weight(.medium))
                    .frame(minWidth: 120)
            }
            .controlSize(.large)
            .buttonStyle(.bordered)
            .tint(model.isRecording ? accent : nil)
            .keyboardShortcut(guide.returnAction == .recordShortcut ? .defaultAction : nil)
        } content: {
            if model.isRecording {
                Text("Press the new shortcut. Escape cancels.").foregroundStyle(.secondary)
            }
            if !model.triggerError.isEmpty {
                Text(model.triggerError).foregroundStyle(.red)
            } else if !model.isRecording, let problem = model.shortcut.problem(chord: model.chord) {
                Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
        }
    }
}

/// What to do once both steps are done. Not a step, so it has no mark, and its symbol is no yellow badge.
private struct NextActionRow: View {
    let model: SettingsModel

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "keyboard")
                .font(.title3)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text("Next").font(.body.weight(.medium))
                Text("Press \(model.chord) in any app. Then type the letters on a label to click that item.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 2)
    }
}

private enum SettingsPage: CaseIterable {
    case general
    case labels

    var title: String {
        switch self {
        case .general: "General"
        case .labels: "Labels"
        }
    }
}

private struct LabelsPage: View {
    let model: SettingsModel

    var body: some View {
        let appearance = model.labelAppearance
        let palette = BadgePalette(appearance.color)
        VStack(spacing: 0) {
            LabelPreview(appearance: appearance)
                .padding([.horizontal, .top], 20)
            Form {
                Section("Text") {
                    MeasureRow(title: "Size", value: model.labelBinding(\.fontSize), range: LabelAppearance.fontSizes, step: 0.5, unit: "px")
                    Picker("Font", selection: model.labelBinding(\.font)) {
                        ForEach(LabelFont.allCases.filter { !$0.isMonospaced }, id: \.self) { font in
                            Text(font.title).tag(font)
                        }
                        Divider()
                        ForEach(LabelFont.allCases.filter(\.isMonospaced), id: \.self) { font in
                            Text(font.title).tag(font)
                        }
                    }
                    .pickerStyle(.menu)
                    WeightRow(weight: model.labelBinding(\.fontWeight))
                    MeasureRow(title: "Letter spacing", value: model.labelBinding(\.letterSpacing), range: LabelAppearance.letterSpacings, step: 0.1, unit: "px")
                    ColorChoiceRow(title: "Color", choice: model.labelBinding(\.textColor), automatic: palette.text)
                }
                Section("Background") {
                    BackgroundColorRow(color: model.labelBinding(\.color))
                    MeasureRow(title: "Opacity", value: model.labelBinding(\.backgroundOpacity), range: LabelAppearance.backgroundOpacities, step: 0.01, unit: "%", scale: 100)
                    MeasureRow(title: "Gradient", value: model.labelBinding(\.gradient), range: LabelAppearance.gradients, step: 0.01, unit: "%", scale: 100)
                }
                Section("Shape") {
                    MeasureRow(title: "Corner radius", value: model.labelBinding(\.cornerRadius), range: LabelAppearance.cornerRadii, step: 0.5, unit: "px")
                    MeasureRow(title: "Horizontal padding", value: model.labelBinding(\.horizontalPadding), range: LabelAppearance.horizontalPaddings, step: 0.5, unit: "px")
                    MeasureRow(title: "Vertical padding", value: model.labelBinding(\.verticalPadding), range: LabelAppearance.verticalPaddings, step: 0.5, unit: "px")
                }
                Section("Border") {
                    MeasureRow(title: "Width", value: model.labelBinding(\.borderWidth), range: LabelAppearance.borderWidths, step: 0.25, unit: "px")
                    ColorChoiceRow(title: "Color", choice: model.labelBinding(\.borderColor), automatic: palette.border)
                }
                Section("Shadow") {
                    MeasureRow(title: "Blur", value: model.labelBinding(\.shadowBlur), range: LabelAppearance.shadowBlurs, step: 0.5, unit: "px")
                    MeasureRow(title: "Opacity", value: model.labelBinding(\.shadowOpacity), range: LabelAppearance.shadowOpacities, step: 0.01, unit: "%", scale: 100)
                }
            }
            .formStyle(.grouped)
            .frame(height: 520)
        }
    }
}

private struct MeasureRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let unit: String
    var scale: Double = 1

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                Slider(value: Binding { value } set: { set(($0 / step).rounded() * step) }, in: range) {
                    Text(title)
                }
                .labelsHidden()
                .frame(width: 160)
                TextField(title, value: Binding { value * scale } set: { set($0 / scale) }, format: .number.precision(.fractionLength(0...2)))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 52)
                Text(unit)
                    .foregroundStyle(.secondary)
                    .frame(width: 20, alignment: .leading)
            }
        }
    }

    private func set(_ newValue: Double) {
        guard newValue.isFinite else { return }
        value = min(max(newValue, range.lowerBound), range.upperBound)
    }
}

private struct WeightRow: View {
    @Binding var weight: LabelFontWeight

    private static let weights = LabelFontWeight.allCases

    var body: some View {
        LabeledContent("Weight") {
            HStack(spacing: 8) {
                Slider(value: Binding { Double(Self.weights.firstIndex(of: weight) ?? 0) } set: { select($0) }, in: 0...Double(Self.weights.count - 1), step: 1) {
                    Text("Weight")
                }
                .labelsHidden()
                .frame(width: 160)
                Text(weight.title)
                    .foregroundStyle(.secondary)
                    .frame(width: 80, alignment: .leading)
            }
        }
    }

    private func select(_ position: Double) {
        let index = min(max(Int(position.rounded()), 0), Self.weights.count - 1)
        weight = Self.weights[index]
    }
}

private struct ColorChoiceRow: View {
    let title: String
    @Binding var choice: SRGBColor?
    let automatic: SRGBColor

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 10) {
                Toggle("Automatic", isOn: Binding { choice == nil } set: { choice = $0 ? nil : automatic })
                    .toggleStyle(.checkbox)
                ColorPicker(title, selection: Binding { Color(nsColor: NSColor(choice ?? automatic)) } set: { pick($0) }, supportsOpacity: false)
                    .labelsHidden()
            }
        }
    }

    private func pick(_ color: Color) {
        guard let picked = SRGBColor(NSColor(color)) else { return }
        choice = picked.quantized
    }
}

private struct BackgroundColorRow: View {
    @Binding var color: LabelColor

    var body: some View {
        LabeledContent("Color") {
            HStack(spacing: 2) {
                ForEach(LabelColor.presets, id: \.self) { preset in
                    ColorSwatch(color: preset, isSelected: color == preset) {
                        color = preset
                    }
                }
                ColorPicker("Custom color", selection: Binding { Color(nsColor: NSColor(BadgePalette(color).fill)) } set: { pick($0) }, supportsOpacity: false)
                    .labelsHidden()
                    .help("Custom color")
                    .padding(.leading, 6)
            }
        }
    }

    private func pick(_ picked: Color) {
        guard let custom = SRGBColor(NSColor(picked)) else { return }
        color = .custom(custom.quantized)
    }
}

private struct ColorSwatch: View {
    let color: LabelColor
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        let palette = BadgePalette(color)
        Button(action: action) {
            Circle()
                .fill(Color(nsColor: NSColor(palette.fill)))
                .overlay(Circle().strokeBorder(Color(nsColor: NSColor(palette.border)), lineWidth: 1))
                .frame(width: 16, height: 16)
                .padding(3)
                .overlay(Circle().strokeBorder(isSelected ? Color.primary.opacity(0.7) : .clear, lineWidth: 1.5))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(color.title)
        .accessibilityLabel(color.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct LabelPreview: View {
    let appearance: LabelAppearance

    var body: some View {
        HStack(spacing: 0) {
            LabelSamples(appearance: appearance, samples: [("AS", 0), ("DF", 1)])
                .background(Color(white: 0.95))
            LabelSamples(appearance: appearance, samples: [("JK", 0), ("L", 0)])
                .background(Color(white: 0.14))
        }
        .frame(height: 84)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
        .accessibilityHidden(true)
    }
}

private struct LabelSamples: View {
    let appearance: LabelAppearance
    let samples: [(text: String, typedCount: Int)]

    var body: some View {
        GeometryReader { proxy in
            LabelSamplesCanvas(appearance: appearance, samples: samples, size: proxy.size)
        }
    }
}

private struct LabelSamplesCanvas: NSViewRepresentable {
    let appearance: LabelAppearance
    let samples: [(text: String, typedCount: Int)]
    let size: CGSize

    private static let gap: CGFloat = 10

    func makeNSView(context: Context) -> BadgeCanvas { BadgeCanvas() }

    func updateNSView(_ canvas: BadgeCanvas, context: Context) {
        let look = BadgeLook(appearance)
        let sizes = samples.map { look.badgeSize(for: $0.text) }
        let total = sizes.map(\.width).reduce(0, +) + Self.gap * CGFloat(max(sizes.count - 1, 0))
        var x = ((size.width - total) / 2).rounded()
        var badges: [Badge] = []
        for (sample, badgeSize) in zip(samples, sizes) {
            badges.append(Badge(text: sample.text, typedCount: sample.typedCount, origin: LocalPoint(x: x, y: ((size.height - badgeSize.height) / 2).rounded())))
            x += badgeSize.width + Self.gap
        }
        canvas.labelAppearance = appearance
        canvas.badges = badges
    }
}

/// Where to find the app again. Reopening the app always works, so both states teach it.
private struct MenuBarRow: View {
    let model: SettingsModel

    var body: some View {
        let visible = model.menuBarIcon == .visible
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Menu bar icon")
                Spacer()
                if visible {
                    Button("Show Me", action: model.revealMenuBarIcon)
                } else {
                    Text("Hidden").foregroundStyle(.secondary)
                }
            }
            Group {
                if visible {
                    // Text sets the 18 pt image on the baseline with its label mid-box, so 4 pt lower centers the label on the capitals.
                    Text("Everything Shortcut lives in the menu bar as \(Text(Image(nsImage: .statusItemIcon).renderingMode(.template)).baselineOffset(-4)). Opening the app again also brings you here.")
                } else {
                    Text("The menu bar is full, so macOS hides the icon. Open Everything Shortcut again, from Spotlight for example, to come back here.")
                }
            }
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension Modifiers {
    init(_ flags: NSEvent.ModifierFlags) {
        var m: Modifiers = []
        if flags.contains(.command) { m.insert(.command) }
        if flags.contains(.shift) { m.insert(.shift) }
        if flags.contains(.option) { m.insert(.option) }
        if flags.contains(.control) { m.insert(.control) }
        self = m
    }
}
