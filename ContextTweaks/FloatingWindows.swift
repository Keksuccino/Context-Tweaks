import AppKit

/// Shows the app's windows in front of Finder and lets them take the keyboard.
///
/// The app runs in the background, and since macOS 14 a background app can't
/// activate itself while another app is active: NSApp.activate() is ignored.
/// A panel with the non-activating style can still become the key window
/// without activating the app, so every window the app shows goes through
/// `prepare(_:)` first. This covers NSAlert's and NSOpenPanel's windows too,
/// because both are NSPanel subclasses.
enum FloatingWindows {
    static func prepare(_ window: NSWindow) {
        if let panel = window as? NSPanel {
            panel.styleMask.insert(.nonactivatingPanel)
            panel.becomesKeyOnlyIfNeeded = false
            panel.hidesOnDeactivate = false
        }
        window.level = .floating
        window.isReleasedWhenClosed = false
        window.collectionBehavior.formUnion([.moveToActiveSpace, .fullScreenAuxiliary])
    }

    /// Centers `window` on the screen the pointer is on, a little above the
    /// middle like system alerts.
    static func center(_ window: NSWindow) {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main else {
            window.center()
            return
        }
        let visible = screen.visibleFrame
        let size = window.frame.size
        window.setFrameOrigin(NSPoint(
            x: (visible.midX - size.width / 2).rounded(),
            y: (visible.minY + (visible.height - size.height) * 0.66).rounded()
        ))
    }

    static func show(_ window: NSWindow) {
        prepare(window)
        center(window)
        window.makeKeyAndOrderFront(nil)
    }
}

/// A panel that can become the key window, for the app's own windows.
final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    /// Escape closes the panel, like a sheet or a popover.
    override func cancelOperation(_ sender: Any?) {
        performClose(sender)
    }
}
