import AppKit

/// Shows NSAlerts from the background app.
///
/// runModal() would wait for an activation that macOS doesn't grant a
/// background app, so the alert's window is shown as a floating key panel
/// (see FloatingWindows) and its buttons report back here instead.
enum AlertPresenter {
    /// - Parameters:
    ///   - cancelButtonIndex: The button that Escape presses.
    ///   - completion: Gets the index of the clicked button (0 for the first)
    ///     and whether the suppression checkbox was on.
    static func show(
        _ alert: NSAlert,
        cancelButtonIndex: Int? = nil,
        completion: @escaping (_ buttonIndex: Int, _ suppressionChecked: Bool) -> Void
    ) {
        AlertSession(alert: alert, completion: completion).start(cancelButtonIndex: cancelButtonIndex)
    }

    static func showError(_ message: String, error: Error? = nil) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = message
        alert.informativeText = error?.localizedDescription ?? ""
        alert.addButton(withTitle: localized("button_ok"))
        show(alert) { _, _ in }
    }
}

private final class AlertSession: NSObject {
    /// Open alerts keep their sessions alive until a button is clicked.
    private static var open: Set<AlertSession> = []

    private let alert: NSAlert
    private let completion: (Int, Bool) -> Void

    init(alert: NSAlert, completion: @escaping (Int, Bool) -> Void) {
        self.alert = alert
        self.completion = completion
    }

    func start(cancelButtonIndex: Int?) {
        Self.open.insert(self)
        AppLifetime.begin()

        alert.layout()
        for (index, button) in alert.buttons.enumerated() {
            button.tag = index
            button.target = self
            button.action = #selector(buttonClicked(_:))
        }
        if let cancelButtonIndex, alert.buttons.indices.contains(cancelButtonIndex) {
            alert.buttons[cancelButtonIndex].keyEquivalent = "\u{1b}"
        }

        FloatingWindows.show(alert.window)
    }

    @objc private func buttonClicked(_ sender: NSButton) {
        alert.window.orderOut(nil)
        completion(sender.tag, alert.suppressionButton?.state == .on)
        Self.open.remove(self)
        AppLifetime.end()
    }
}
