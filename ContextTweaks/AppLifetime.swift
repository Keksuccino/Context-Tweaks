import AppKit

/// Keeps the background app running while it has work, and quits it shortly
/// after the last piece of work ends.
///
/// The extension launches the app for every request. Quitting when idle keeps
/// it out of the way, and the short grace period lets quick follow-up requests
/// reuse the running instance.
enum AppLifetime {
    private static var activeCount = 0
    private static var pendingQuit: DispatchWorkItem?

    static func begin() {
        dispatchPrecondition(condition: .onQueue(.main))
        activeCount += 1
        pendingQuit?.cancel()
        pendingQuit = nil
    }

    static func end() {
        dispatchPrecondition(condition: .onQueue(.main))
        activeCount = max(0, activeCount - 1)
        if activeCount == 0 {
            scheduleQuit(after: 1.5)
        }
    }

    /// Quits after `delay` unless new work begins first.
    static func scheduleQuit(after delay: TimeInterval) {
        dispatchPrecondition(condition: .onQueue(.main))
        pendingQuit?.cancel()

        let quit = DispatchWorkItem {
            if activeCount == 0 {
                NSApp.terminate(nil)
            }
        }
        pendingQuit = quit
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: quit)
    }
}
