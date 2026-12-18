import Cocoa
import FinderSync
import OSLog

class FinderSync: FIFinderSync {
    private let logger = Logger(
        subsystem: "com.timsc.ContextTweaks.FinderExtension",
        category: "FinderActions"
    )
    private let controller = FIFinderSyncController.default()
    private let workspaceNotificationCenter = NSWorkspace.shared.notificationCenter
    private lazy var menuBuilder = ContextMenuBuilder(itemAction: #selector(performMenuItem(_:)))

    override init() {
        super.init()

        refreshMonitoredDirectories()
        DestinationCatalog.refreshSidebarFavoritesIfOutdated()

        workspaceNotificationCenter.addObserver(
            self,
            selector: #selector(mountedVolumesDidChange(_:)),
            name: NSWorkspace.didMountNotification,
            object: nil
        )
        workspaceNotificationCenter.addObserver(
            self,
            selector: #selector(mountedVolumesDidChange(_:)),
            name: NSWorkspace.didUnmountNotification,
            object: nil
        )
    }

    deinit {
        workspaceNotificationCenter.removeObserver(self)
    }

    @objc private func mountedVolumesDidChange(_ notification: Notification) {
        refreshMonitoredDirectories()
    }

    private func refreshMonitoredDirectories() {
        var directoryURLs: Set<URL> = [
            URL(fileURLWithPath: "/", isDirectory: true).standardizedFileURL,
        ]

        // Finder Sync treats every mounted volume as a separate monitoring root.
        // Registering "/" alone does not cover external or network volumes.
        if let mountedVolumeURLs = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: nil,
            options: []
        ) {
            directoryURLs.formUnion(mountedVolumeURLs.map(\.standardizedFileURL))
        }

        controller.directoryURLs = directoryURLs
        logger.notice("Monitoring \(directoryURLs.count, privacy: .public) Finder roots")
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu {
        switch menuKind {
        case .contextualMenuForContainer:
            guard let folderURL = controller.targetedURL(), folderURL.isFileURL else {
                return NSMenu(title: "")
            }
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: folderURL.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else {
                return NSMenu(title: "")
            }
            return menuBuilder.folderMenu(for: folderURL.standardizedFileURL)
        case .contextualMenuForItems:
            let urls = selectedFileURLs()
            return urls.isEmpty ? NSMenu(title: "") : menuBuilder.selectionMenu(for: urls)
        case .contextualMenuForSidebar:
            let urls = selectedFileURLs()
            return urls.isEmpty ? NSMenu(title: "") : menuBuilder.sidebarMenu(for: urls)
        default:
            return NSMenu(title: "")
        }
    }

    private func selectedFileURLs() -> [URL] {
        (controller.selectedItemURLs() ?? [])
            .filter(\.isFileURL)
            .map(\.standardizedFileURL)
    }

    /// Finder calls this for every Context Tweaks menu item. The item's tag
    /// says what to do; see MenuActionRegistry.
    @objc @IBAction func performMenuItem(_ sender: AnyObject?) {
        guard let item = sender as? NSMenuItem, menuBuilder.performItem(withTag: item.tag) else {
            logger.error("Finder invoked a menu item that is no longer known")
            NSSound.beep()
            return
        }
    }
}
