import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let preview: PreviewHarness.Scene?

    init(preview: PreviewHarness.Scene?) {
        self.preview = preview
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Every run refreshes the favorites the extension lists as destinations.
        SidebarFavorites.saveForExtension()

        if let preview {
            PreviewHarness.show(preview)
            return
        }

        // A direct launch has nothing to do. Wait briefly in case Finder's
        // request URL arrives after launching, then quit silently.
        AppLifetime.scheduleQuit(after: 2)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        urls.forEach(RequestHandler.handle)
    }
}
