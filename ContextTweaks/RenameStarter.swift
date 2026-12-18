import AppKit
import ApplicationServices

/// Shows a new item in Finder and starts editing its name, like Finder's own
/// New Folder does.
///
/// Finder has no API for this. With Accessibility access, the app waits until
/// Finder's focused file view has selected exactly the new item, sends Return
/// to Finder (Finder's rename key) and then checks that the name field that
/// opened shows the new item's name. If the user clicked elsewhere in the
/// meantime, or Finder shows something unexpected, the attempt is dropped (and
/// a wrong name field cancelled with Escape), so the item simply stays selected.
enum RenameStarter {
    private static let returnKey: CGKeyCode = 36
    private static let escapeKey: CGKeyCode = 53
    private static let selectionTimeout: TimeInterval = 3
    private static let editorTimeout: TimeInterval = 1

    static func revealAndRename(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])

        guard AXIsProcessTrusted() else {
            AccessibilityAccess.requestOncePerBuild()
            return
        }
        guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first else {
            return
        }

        AppLifetime.begin()
        DispatchQueue.global(qos: .userInitiated).async {
            startEditing(url.resolvingSymlinksInPath(), in: finder.processIdentifier)
            DispatchQueue.main.async(execute: AppLifetime.end)
        }
    }

    private static func startEditing(_ url: URL, in finderPID: pid_t) {
        let finder = AXUIElementCreateApplication(finderPID)
        AXUIElementSetMessagingTimeout(finder, 0.5)

        let selectionDeadline = Date().addingTimeInterval(selectionTimeout)
        while !(FinderAccessibility.isFrontmost(finder)
                && FinderAccessibility.selectedItems(in: finder).map(\.path) == [url.path]) {
            guard Date() < selectionDeadline else {
                return
            }
            usleep(50_000)
        }

        post(returnKey, to: finderPID)

        let expectedNames: Set<String> = [url.lastPathComponent, displayName(of: url)]
        let editorDeadline = Date().addingTimeInterval(editorTimeout)
        while Date() < editorDeadline {
            usleep(40_000)
            guard let editedName = FinderAccessibility.editedName(in: finder) else {
                continue
            }
            if !expectedNames.contains(editedName) {
                post(escapeKey, to: finderPID)
            }
            return
        }
    }

    private static func post(_ key: CGKeyCode, to pid: pid_t) {
        for isKeyDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: isKeyDown) else {
                continue
            }
            // Without this, a modifier the user still holds would turn Return
            // into a different shortcut.
            event.flags = []
            event.postToPid(pid)
        }
    }
}

/// Reads Finder's state through the Accessibility API.
enum FinderAccessibility {
    static func isFrontmost(_ finder: AXUIElement) -> Bool {
        (attribute(finder, kAXFrontmostAttribute) as Bool?) == true
    }

    /// The items selected in Finder's focused file view. Every view style
    /// (icons, list, columns, gallery, the desktop) exposes selected rows or
    /// children with a file URL somewhere inside.
    static func selectedItems(in finder: AXUIElement) -> [URL] {
        guard let focused: AXUIElement = attribute(finder, kAXFocusedUIElementAttribute) else {
            return []
        }
        let selected: [AXUIElement] = attribute(focused, kAXSelectedRowsAttribute)
            ?? attribute(focused, kAXSelectedChildrenAttribute)
            ?? []
        return selected.compactMap { fileURL(in: $0, depth: 3) }
    }

    /// The text in the name field Finder is editing, if any.
    static func editedName(in finder: AXUIElement) -> String? {
        guard let focused: AXUIElement = attribute(finder, kAXFocusedUIElementAttribute),
              let role: String = attribute(focused, kAXRoleAttribute),
              role == kAXTextFieldRole || role == kAXTextAreaRole else {
            return nil
        }
        return attribute(focused, kAXValueAttribute)
    }

    private static func fileURL(in element: AXUIElement, depth: Int) -> URL? {
        // Finder reports file reference URLs (file:///.file/id=…).
        if let url: NSURL = attribute(element, kAXURLAttribute), let fileURL = url.filePathURL {
            return fileURL.resolvingSymlinksInPath()
        }
        guard depth > 0, let children: [AXUIElement] = attribute(element, kAXChildrenAttribute) else {
            return nil
        }
        for child in children {
            if let url = fileURL(in: child, depth: depth - 1) {
                return url
            }
        }
        return nil
    }

    private static func attribute<Value>(_ element: AXUIElement, _ name: String) -> Value? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else {
            return nil
        }
        return value as? Value
    }
}

/// Asks macOS for Accessibility access, which rename mode needs.
enum AccessibilityAccess {
    private static let promptedBuildKey = "AccessibilityPromptedBuild"

    /// Shows the system prompt once per installed build. macOS ties the
    /// permission to the app's exact signature, so a new build needs it
    /// again, while the same build shouldn't keep asking after a "Deny".
    static func requestOncePerBuild() {
        let build = buildIdentifier()
        let defaults = UserDefaults.standard
        guard defaults.string(forKey: promptedBuildKey) != build else {
            return
        }
        defaults.set(build, forKey: promptedBuildKey)

        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        AXIsProcessTrustedWithOptions(options)
    }

    private static func buildIdentifier() -> String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        let executableDate = Bundle.main.executableURL
            .flatMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
            .map { String($0.timeIntervalSince1970) } ?? ""
        return "\(version)-\(executableDate)"
    }
}
