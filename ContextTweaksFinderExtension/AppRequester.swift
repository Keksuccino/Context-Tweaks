import AppKit
import OSLog

/// Sends requests to the containing Context Tweaks app, which does the work
/// that the sandboxed extension isn't allowed to do.
enum AppRequester {
    private static let logger = Logger(subsystem: "com.timsc.ContextTweaks.FinderExtension", category: "Requests")

    private static let hostApplicationURL: URL = Bundle.main.bundleURL
        .deletingLastPathComponent() // PlugIns
        .deletingLastPathComponent() // Contents
        .deletingLastPathComponent() // Context Tweaks.app

    static func send(_ request: AppRequest) {
        guard hostApplicationURL.pathExtension == "app" else {
            fail("Could not locate the containing Context Tweaks app")
            return
        }
        guard let key = RequestKey.load() else {
            fail("Could not read or create the request key")
            return
        }
        guard let requestURL = request.url(key: key) else {
            fail("Could not encode a \(request.action.rawValue) request")
            return
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false

        logger.notice("Sending a \(request.action.rawValue, privacy: .public) request for \(request.items.count) item(s)")
        NSWorkspace.shared.open([requestURL], withApplicationAt: hostApplicationURL, configuration: configuration) { _, error in
            if let error {
                fail("The \(request.action.rawValue) request failed: \(error.localizedDescription)")
            }
        }
    }

    private static func fail(_ message: String) {
        logger.error("\(message, privacy: .public)")
        NSSound.beep()
    }
}
