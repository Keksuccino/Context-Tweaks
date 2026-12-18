import AppKit

/// Asks for a destination folder, for the Choose Folder entries of Copy To,
/// Move To and Extract To. Chosen folders show up in those menus afterwards.
enum DestinationPicker {
    static func choose(prompt: String, message: String, completion: @escaping (URL) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = prompt
        panel.message = message
        panel.directoryURL = RecentDestinations.load().first

        AppLifetime.begin()
        FloatingWindows.prepare(panel)
        panel.begin { response in
            if response == .OK, let folder = panel.url {
                RecentDestinations.remember(folder)
                completion(folder)
            }
            AppLifetime.end()
        }
        panel.makeKeyAndOrderFront(nil)
    }
}
