import Foundation

/// Maps menu item tags to the work their items do.
///
/// Finder copies extension menus into its own process and later calls
/// FinderSync.performMenuItem(_:) with the clicked item. Tags survive that
/// copy, so every item gets a fresh tag that points to its action here. A
/// menu can stay open while Finder asks for another one, so older entries are
/// kept until many newer ones have replaced them.
final class MenuActionRegistry {
    private let retainedCount = 2_000
    private let lock = NSLock()
    private var actions: [Int: () -> Void] = [:]
    private var nextTag = 1

    func register(_ action: @escaping () -> Void) -> Int {
        lock.lock()
        defer { lock.unlock() }

        let tag = nextTag
        nextTag += 1
        actions[tag] = action
        actions.removeValue(forKey: tag - retainedCount)
        return tag
    }

    func perform(tag: Int) -> Bool {
        lock.lock()
        let action = actions[tag]
        lock.unlock()

        guard let action else {
            return false
        }
        action()
        return true
    }
}
