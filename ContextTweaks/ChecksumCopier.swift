import AppKit
import CryptoKit

/// Calculates SHA-256 checksums and copies them to the clipboard.
///
/// One file copies just its checksum. Several files copy one line per file in
/// the format of `shasum -a 256`, so the result can be checked with
/// `shasum -c`.
enum ChecksumCopier {
    private static let chunkSize = 4 * 1024 * 1024

    static func copySHA256(of files: [URL]) {
        let title = files.count == 1
            ? localized("progress_checksum_one", files[0].lastPathComponent)
            : localized("progress_checksum_many")
        let task = ProgressCenter.shared.begin(title: title, icon: NSWorkspace.shared.icon(forItems: files))

        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try checksums(of: files, task: task) }

            DispatchQueue.main.async {
                switch result {
                case .success(let checksums):
                    let text = files.count == 1
                        ? checksums[0]
                        : zip(checksums, files).map { "\($0)  \($1.lastPathComponent)" }.joined(separator: "\n")
                    let pasteboard = NSPasteboard.general
                    pasteboard.clearContents()
                    pasteboard.setString(text, forType: .string)
                    ProgressCenter.shared.finish(task, message: localized(files.count == 1 ? "checksum_copied_one" : "checksum_copied_many"))
                case .failure(let error):
                    ProgressCenter.shared.finish(task)
                    if let failure = error as? FileError {
                        AlertPresenter.showError(localized("error_checksum", failure.file.lastPathComponent), error: failure.underlying)
                    }
                }
            }
        }
    }

    private struct FileError: Error {
        let file: URL
        let underlying: Error
    }

    private static func checksums(of files: [URL], task: ProgressTask) throws -> [String] {
        let sizes = files.map { Int64((try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        let total = sizes.reduce(0, +)
        var finished: Int64 = 0

        return try files.enumerated().map { index, file in
            do {
                let handle = try FileHandle(forReadingFrom: file)
                defer { try? handle.close() }

                var hasher = SHA256()
                var fileBytes: Int64 = 0
                while true {
                    guard !task.isCancelled else {
                        throw CancellationError()
                    }
                    let chunk = try autoreleasepool { try handle.read(upToCount: chunkSize) } ?? Data()
                    if chunk.isEmpty {
                        break
                    }
                    hasher.update(data: chunk)
                    fileBytes += Int64(chunk.count)
                    task.report(done: finished + fileBytes, total: total)
                }

                finished += sizes[index]
                return hasher.finalize().map { String(format: "%02x", $0) }.joined()
            } catch let error as CancellationError {
                throw error
            } catch {
                throw FileError(file: file, underlying: error)
            }
        }
    }
}
