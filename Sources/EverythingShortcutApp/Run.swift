import AppKit
import Diagnostics

/// The app, from launch to quit. A source build passes nil, so it shows no Diagnostics section and sends nothing.
@MainActor
public func runEverythingShortcut(diagnostics: (any DiagnosticsSink)?) -> Never {
    let app = NSApplication.shared
    let delegate = AppDelegate(diagnostics: diagnostics)
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    // `NSApplication.delegate` is weak, and a local may be released after its last use.
    withExtendedLifetime(delegate) { app.run() }
    exit(EXIT_SUCCESS)
}
