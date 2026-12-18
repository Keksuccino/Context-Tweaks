import AppKit

/// Copies or moves items into a folder, for Paste Cut Items, Copy To and Move To.
///
/// Name conflicts are settled first, with Finder's choices. Moves within a
/// volume are instant renames; copies and moves to another volume copy the
/// data with progress and can be stopped. Replaced items go to the Trash.
final class FileTransfer {
    enum Mode {
        case copy, move
    }

    struct Outcome {
        var transferred: [URL] = []
        var cancelled = false
    }

    private struct Step {
        let source: URL
        var target: URL
        var replacesExisting = false
    }

    private enum TransferError: LocalizedError {
        case intoItself(URL)
        case replacesEnclosingFolder(URL)

        var errorDescription: String? {
            switch self {
            case .intoItself(let item):
                return localized("error_into_itself", item.lastPathComponent)
            case .replacesEnclosingFolder(let item):
                return localized("error_replaces_enclosing_folder", item.lastPathComponent)
            }
        }
    }

    private let mode: Mode
    private let items: [URL]
    private let destination: URL
    private let completion: (Outcome) -> Void
    private let resolver: ConflictResolver

    static func start(_ mode: Mode, items: [URL], to destination: URL, completion: @escaping (Outcome) -> Void = { _ in }) {
        FileTransfer(mode: mode, items: items, destination: destination, completion: completion).plan()
    }

    private init(mode: Mode, items: [URL], destination: URL, completion: @escaping (Outcome) -> Void) {
        self.mode = mode
        self.items = items.map(\.standardizedFileURL)
        self.destination = destination.standardizedFileURL
        self.completion = completion
        resolver = ConflictResolver(isMove: mode == .move)
    }

    // MARK: - Planning

    private func plan() {
        AppLifetime.begin()

        var steps: [Step] = []
        for source in items {
            if destination.path == source.path || destination.path.hasPrefix(source.path + "/") {
                fail(source, TransferError.intoItself(source))
                return
            }

            let isInDestination = source.deletingLastPathComponent().path == destination.path
            if isInDestination, mode == .move {
                continue
            }

            // Copying an item into its own folder keeps both, like Duplicate.
            let target = isInDestination
                ? FileNaming.availableURL(for: source.lastPathComponent, in: destination, splitsExtension: FileNaming.splitsExtension(of: source))
                : destination.appendingPathComponent(source.lastPathComponent)
            steps.append(Step(source: source, target: target))
        }

        settleConflicts(in: steps, from: 0)
    }

    private func settleConflicts(in steps: [Step], from index: Int) {
        guard let conflictIndex = steps.indices.dropFirst(index).first(where: { hasConflict(steps[$0]) }) else {
            perform(steps)
            return
        }

        let remaining = steps[conflictIndex...].filter(hasConflict).count
        resolver.resolve(steps[conflictIndex].target, remaining: remaining) { [self] choice in
            var steps = steps
            switch choice {
            case .keepBoth:
                let source = steps[conflictIndex].source
                steps[conflictIndex].target = FileNaming.availableURL(
                    for: source.lastPathComponent,
                    in: destination,
                    splitsExtension: FileNaming.splitsExtension(of: source)
                )
            case .replace:
                let step = steps[conflictIndex]
                // Trashing the existing item would take the source with it.
                guard !step.source.path.hasPrefix(step.target.path + "/") else {
                    fail(step.source, TransferError.replacesEnclosingFolder(step.target))
                    return
                }
                steps[conflictIndex].replacesExisting = true
            case .skip:
                steps.remove(at: conflictIndex)
                settleConflicts(in: steps, from: conflictIndex)
                return
            case .stop:
                finish(Outcome(cancelled: true))
                return
            }
            settleConflicts(in: steps, from: conflictIndex + 1)
        }
    }

    private func hasConflict(_ step: Step) -> Bool {
        !step.replacesExisting && FileManager.default.fileExists(atPath: step.target.path)
    }

    // MARK: - Transferring

    private func perform(_ steps: [Step]) {
        guard !steps.isEmpty else {
            finish(Outcome())
            return
        }

        let task = ProgressCenter.shared.begin(title: progressTitle(for: steps), icon: NSWorkspace.shared.icon(forItems: steps.map(\.source)))
        let destinationVolume = Self.volumeIdentifier(of: destination)

        DispatchQueue.global(qos: .userInitiated).async { [self] in
            // Moves within a volume are renames; everything else copies data.
            let copiesData = steps.map { mode == .copy || !Self.isEqual(Self.volumeIdentifier(of: $0.source), destinationVolume) }
            let sizes = steps.indices.map { copiesData[$0] ? DataCopier.size(of: steps[$0].source, task: task) : 0 }
            let copier = DataCopier(task: task, totalBytes: sizes.reduce(0, +))

            var outcome = Outcome()
            var failure: (item: URL, error: Error)?
            for (index, step) in steps.enumerated() {
                guard !task.isCancelled else {
                    outcome.cancelled = true
                    break
                }
                do {
                    if step.replacesExisting {
                        try FileManager.default.trashItem(at: step.target, resultingItemURL: nil)
                    }
                    if copiesData[index] {
                        try copier.copy(step.source, to: step.target, size: sizes[index])
                        if mode == .move {
                            try FileManager.default.removeItem(at: step.source)
                        }
                    } else {
                        try FileManager.default.moveItem(at: step.source, to: step.target)
                    }
                    outcome.transferred.append(step.target)
                } catch is CancellationError {
                    outcome.cancelled = true
                    break
                } catch {
                    failure = (step.source, error)
                    break
                }
            }

            DispatchQueue.main.async { [self] in
                ProgressCenter.shared.finish(task)
                if let failure {
                    showError(for: failure.item, failure.error)
                }
                finish(outcome)
            }
        }
    }

    private func progressTitle(for steps: [Step]) -> String {
        let folderName = displayName(of: destination)
        switch (mode, steps.count) {
        case (.copy, 1): return localized("progress_copying_one", steps[0].source.lastPathComponent, folderName)
        case (.copy, _): return localized("progress_copying_many", folderName)
        case (.move, 1): return localized("progress_moving_one", steps[0].source.lastPathComponent, folderName)
        case (.move, _): return localized("progress_moving_many", folderName)
        }
    }

    private func fail(_ item: URL, _ error: Error) {
        showError(for: item, error)
        finish(Outcome())
    }

    private func showError(for item: URL, _ error: Error) {
        let title = localized(mode == .move ? "error_move" : "error_copy", item.lastPathComponent)
        AlertPresenter.showError(title, error: error)
    }

    private func finish(_ outcome: Outcome) {
        completion(outcome)
        AppLifetime.end()
    }

    private static func volumeIdentifier(of url: URL) -> NSObject? {
        (try? url.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier as? NSObject
    }

    private static func isEqual(_ lhs: NSObject?, _ rhs: NSObject?) -> Bool {
        guard let lhs, let rhs else {
            return false
        }
        return lhs.isEqual(rhs)
    }
}

/// Copies items with copyfile(3), reporting the bytes done to a ProgressTask
/// and stopping when the task is cancelled.
///
/// Copies clone where the volume supports it (APFS), which is instant and
/// reports no progress; other copies report every chunk of data.
final class DataCopier {
    private let task: ProgressTask
    private let totalBytes: Int64
    private var finishedBytes: Int64 = 0
    private var currentFileBytes: Int64 = 0

    init(task: ProgressTask, totalBytes: Int64) {
        self.task = task
        self.totalBytes = totalBytes
    }

    /// Copies `source` to `target`, which must not exist yet.
    /// - Parameter size: The bytes `source` holds, as `size(of:task:)` returned.
    func copy(_ source: URL, to target: URL, size: Int64) throws {
        let state = copyfile_state_alloc()
        defer { copyfile_state_free(state) }
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CB), unsafeBitCast(copyfileCallback, to: UnsafeRawPointer.self))
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CTX), Unmanaged.passUnretained(self).toOpaque())

        let startBytes = finishedBytes
        // COPYFILE_CLONE implies COPYFILE_EXCL (never overwrite) and
        // COPYFILE_NOFOLLOW_SRC (copy links as links).
        let result = copyfile(source.path, target.path, state, copyfile_flags_t(COPYFILE_CLONE | COPYFILE_RECURSIVE))
        if result != 0 {
            let code = errno
            // With EXCL, the target didn't exist before, so anything there now
            // is a partial copy. EEXIST means the name was taken meanwhile.
            if code != EEXIST {
                try? FileManager.default.removeItem(at: target)
            }
            if task.isCancelled {
                throw CancellationError()
            }
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }

        finishedBytes = startBytes + size
        currentFileBytes = 0
        task.report(done: finishedBytes, total: totalBytes)
    }

    fileprivate func handle(what: Int32, stage: Int32, state: copyfile_state_t?, source: UnsafePointer<CChar>?) -> Int32 {
        guard !task.isCancelled else {
            return COPYFILE_QUIT
        }

        if what == COPYFILE_COPY_DATA, stage == COPYFILE_PROGRESS {
            var copied: off_t = 0
            if copyfile_state_get(state, UInt32(COPYFILE_STATE_COPIED), &copied) == 0 {
                currentFileBytes = Int64(copied)
            }
            task.report(done: finishedBytes + currentFileBytes, total: totalBytes)
        } else if what == COPYFILE_RECURSE_FILE, stage == COPYFILE_FINISH {
            var info = stat()
            if let source, lstat(source, &info) == 0 {
                finishedBytes += Int64(info.st_size)
            }
            currentFileBytes = 0
            task.report(done: finishedBytes, total: totalBytes)
        } else if stage == COPYFILE_ERR {
            return COPYFILE_QUIT
        }
        return COPYFILE_CONTINUE
    }

    /// The bytes in the regular files of `url`, which is what a copy reports.
    static func size(of url: URL, task: ProgressTask) -> Int64 {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .fileSizeKey]
        guard let values = try? url.resourceValues(forKeys: Set(keys)) else {
            return 0
        }
        guard values.isDirectory == true else {
            return Int64(values.fileSize ?? 0)
        }

        var total: Int64 = 0
        let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true })
        while let child = enumerator?.nextObject() as? URL, !task.isCancelled {
            if let childValues = try? child.resourceValues(forKeys: Set(keys)), childValues.isRegularFile == true {
                total += Int64(childValues.fileSize ?? 0)
            }
        }
        return total
    }
}

/// copyfile(3) calls this C function for its progress. The context pointer is
/// the DataCopier that runs the copy.
private let copyfileCallback: copyfile_callback_t = { what, stage, state, source, _, context in
    guard let context else {
        return COPYFILE_CONTINUE
    }
    return Unmanaged<DataCopier>.fromOpaque(context).takeUnretainedValue()
        .handle(what: what, stage: stage, state: state, source: source)
}
