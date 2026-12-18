import AppKit

/// Unpacks archives for Extract To, with the tools that ship with macOS.
///
/// Each archive is unpacked into a hidden temporary folder inside the
/// destination first. A single top-level item then moves out of it, several
/// items keep it as a folder named after the archive, like Archive Utility
/// does. The progress comes from how far the tool has read the archive.
enum ArchiveExtractor {
    private struct ToolError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static func extract(_ archives: [URL], to destination: URL) {
        AppLifetime.begin()
        extractNext(archives[...], to: destination, results: [])
    }

    private static func extractNext(_ archives: ArraySlice<URL>, to destination: URL, results: [URL]) {
        guard let archive = archives.first, let format = ArchiveFormat(url: archive) else {
            if !results.isEmpty {
                NSWorkspace.shared.activateFileViewerSelecting(results)
            }
            AppLifetime.end()
            return
        }

        let task = ProgressCenter.shared.begin(
            title: localized("progress_extracting", archive.lastPathComponent),
            icon: NSWorkspace.shared.icon(forFile: archive.path)
        )

        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try extract(archive, format: format, to: destination, task: task) }

            DispatchQueue.main.async {
                ProgressCenter.shared.finish(task)
                switch result {
                case .success(let extracted):
                    extractNext(archives.dropFirst(), to: destination, results: results + [extracted])
                case .failure(let error):
                    if !(error is CancellationError) {
                        AlertPresenter.showError(localized("error_extract", archive.lastPathComponent), error: error)
                    }
                    extractNext([], to: destination, results: results)
                }
            }
        }
    }

    private static func extract(_ archive: URL, format: ArchiveFormat, to destination: URL, task: ProgressTask) throws -> URL {
        let fileManager = FileManager.default
        let workFolder = destination.appendingPathComponent(".Context Tweaks \(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: workFolder, withIntermediateDirectories: false)
        defer { try? fileManager.removeItem(at: workFolder) }

        try run(format, archive: archive, into: workFolder, task: task)

        let contents = try fileManager.contentsOfDirectory(at: workFolder, includingPropertiesForKeys: nil)
        if contents.count == 1, let item = contents.first {
            let target = FileNaming.availableURL(for: item.lastPathComponent, in: destination, splitsExtension: FileNaming.splitsExtension(of: item))
            try fileManager.moveItem(at: item, to: target)
            return target
        }

        let target = FileNaming.availableURL(for: ArchiveFormat.baseName(of: archive), in: destination, splitsExtension: false)
        try fileManager.moveItem(at: workFolder, to: target)
        return target
    }

    private static func run(_ format: ArchiveFormat, archive: URL, into folder: URL, task: ProgressTask) throws {
        let process = Process()
        switch format {
        case .zip:
            process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            process.arguments = ["-x", "-k", archive.path, folder.path]
        case .other:
            process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
            process.arguments = ["-x", "-f", archive.path, "-C", folder.path]
        }
        let errorPipe = Pipe()
        process.standardError = errorPipe
        process.standardOutput = FileHandle.nullDevice
        try process.run()

        // Read stderr while the tool runs, so a chatty tool can't fill the
        // pipe and block.
        var errorData = Data()
        let errorReader = DispatchWorkItem { errorData = errorPipe.fileHandleForReading.readDataToEndOfFile() }
        DispatchQueue.global(qos: .utility).async(execute: errorReader)

        let archiveSize = (try? archive.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
        let monitor = ReadPositionMonitor(processIdentifier: process.processIdentifier, file: archive)
        while process.isRunning {
            if task.isCancelled {
                process.terminate()
            } else if archiveSize > 0, let position = monitor.position() {
                task.report(done: position, total: archiveSize)
            }
            usleep(100_000)
        }
        process.waitUntilExit()
        errorReader.wait()

        if task.isCancelled {
            throw CancellationError()
        }
        guard process.terminationStatus == 0 else {
            let message = String(data: errorData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .split(separator: "\n").last.map(String.init)
            throw ToolError(message: message ?? localized("error_extract_unknown"))
        }
    }
}

/// Reads how far another process has read a file, from the offset of its
/// open file descriptor.
///
/// The archive tools read archives front to back, so this tracks their
/// progress well. Zip tools read the table of contents at the end first; that
/// happens in the first moments, so readings close to the end are ignored
/// until the reading has started over at the front.
final class ReadPositionMonitor {
    private let processIdentifier: pid_t
    private let path: String
    private var descriptor: Int32?
    private var highestPosition: Int64 = 0
    private var size: Int64

    init(processIdentifier: pid_t, file: URL) {
        self.processIdentifier = processIdentifier
        path = file.kernelPath
        size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
    }

    func position() -> Int64? {
        if descriptor == nil {
            descriptor = findDescriptor()
        }
        guard let descriptor else {
            return nil
        }

        var info = vnode_fdinfowithpath()
        let infoSize = Int32(MemoryLayout<vnode_fdinfowithpath>.size)
        guard proc_pidfdinfo(processIdentifier, descriptor, PROC_PIDFDVNODEPATHINFO, &info, infoSize) == infoSize else {
            return nil
        }

        let position = Int64(info.pfi.fi_offset)
        if highestPosition == 0, size > 0, position > size * 9 / 10 {
            return nil
        }
        highestPosition = max(highestPosition, position)
        return highestPosition
    }

    private func findDescriptor() -> Int32? {
        let bufferSize = proc_pidinfo(processIdentifier, PROC_PIDLISTFDS, 0, nil, 0)
        guard bufferSize > 0 else {
            return nil
        }

        var descriptors = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(bufferSize) / MemoryLayout<proc_fdinfo>.size)
        let filled = proc_pidinfo(processIdentifier, PROC_PIDLISTFDS, 0, &descriptors, bufferSize)
        guard filled > 0 else {
            return nil
        }

        for entry in descriptors.prefix(Int(filled) / MemoryLayout<proc_fdinfo>.size) where entry.proc_fdtype == PROX_FDTYPE_VNODE {
            var info = vnode_fdinfowithpath()
            let infoSize = Int32(MemoryLayout<vnode_fdinfowithpath>.size)
            guard proc_pidfdinfo(processIdentifier, entry.proc_fd, PROC_PIDFDVNODEPATHINFO, &info, infoSize) == infoSize else {
                continue
            }
            let openPath = withUnsafePointer(to: info.pvip.vip_path) {
                String(cString: UnsafeRawPointer($0).assumingMemoryBound(to: CChar.self))
            }
            if openPath == path {
                return entry.proc_fd
            }
        }
        return nil
    }
}
