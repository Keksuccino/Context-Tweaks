import AppKit

/// Asks what to do when an item with the same name already exists at the
/// destination, with the same choices Finder offers.
final class ConflictResolver {
    enum Choice {
        case keepBoth, replace, skip, stop
    }

    private let isMove: Bool
    private var choiceForAll: Choice?

    init(isMove: Bool) {
        self.isMove = isMove
    }

    /// - Parameter remaining: How many conflicts are still to be decided,
    ///   this one included. With more than one, the alert offers Skip and
    ///   Apply to All.
    func resolve(_ existingItem: URL, remaining: Int, completion: @escaping (Choice) -> Void) {
        if let choiceForAll {
            completion(choiceForAll)
            return
        }

        let offersSkip = remaining > 1
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.icon = NSWorkspace.shared.icon(forFile: existingItem.path)
        alert.messageText = localized("conflict_title", existingItem.lastPathComponent)
        alert.informativeText = localized(isMove ? "conflict_message_move" : "conflict_message_copy")

        var choices: [Choice] = [.keepBoth, .replace]
        alert.addButton(withTitle: localized("conflict_keep_both"))
        alert.addButton(withTitle: localized("conflict_replace"))
        if offersSkip {
            choices.append(.skip)
            alert.addButton(withTitle: localized("conflict_skip"))
        }
        choices.append(.stop)
        alert.addButton(withTitle: localized("conflict_stop"))

        if offersSkip {
            alert.showsSuppressionButton = true
            alert.suppressionButton?.title = localized("conflict_apply_to_all")
        }

        AlertPresenter.show(alert, cancelButtonIndex: choices.count - 1) { [weak self] index, appliesToAll in
            let choice = choices[index]
            if appliesToAll, choice != .stop {
                self?.choiceForAll = choice
            }
            completion(choice)
        }
    }
}
