import AppKit

/// An app or process that has files open inside the checked items.
struct OpenFileUser: Identifiable, Equatable {
    /// The app bundle's path for apps (their helper processes count as the
    /// app), or "pid:<number>" for other processes.
    let id: String
    let name: String
    let processIdentifiers: [pid_t]
    /// The app bundle, or the executable for processes outside apps.
    let iconPath: String
    let bundlePath: String?
    /// The open files, relative to the checked item where possible.
    let files: [String]
}

/// Finds out which processes have files open inside some items, with lsof.
///
/// lsof only sees processes of the current user without administrator rights,
/// which covers the apps the user can quit anyway.
enum OpenFilesScanner {
    static func scan(_ targets: [URL]) -> [OpenFileUser] {
        let targetPaths = targets.map(\.kernelPath)
        let ownPID = ProcessInfo.processInfo.processIdentifier

        var filesByPID: [pid_t: [String]] = [:]
        for (pid, path) in openFiles() where pid != ownPID {
            guard let display = displayPath(path, among: targetPaths) else {
                continue
            }
            if !(filesByPID[pid]?.contains(display) ?? false) {
                filesByPID[pid, default: []].append(display)
            }
        }

        // Helper processes of an app count as the app, so the user sees and
        // quits "Google Chrome" instead of five "Google Chrome Helper"s.
        var users: [String: OpenFileUser] = [:]
        for (pid, files) in filesByPID {
            let owner = owner(of: pid)
            let existing = users[owner.id]
            users[owner.id] = OpenFileUser(
                id: owner.id,
                name: owner.name,
                processIdentifiers: (existing?.processIdentifiers ?? []) + [pid],
                iconPath: owner.iconPath,
                bundlePath: owner.bundlePath,
                files: (existing?.files ?? []) + files.filter { !(existing?.files.contains($0) ?? false) }
            )
        }

        return users.values.sorted {
            if ($0.bundlePath == nil) != ($1.bundlePath == nil) {
                return $0.bundlePath != nil
            }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    /// Quits a user's processes: apps the normal way, so they can ask to save
    /// changes, and other processes with SIGTERM. Force quits with SIGKILL.
    static func quit(_ user: OpenFileUser, force: Bool) {
        // The app's main process may not be among the processes with open
        // files (a helper can be), so look the app up by its bundle.
        let application = user.bundlePath.flatMap { bundlePath in
            NSWorkspace.shared.runningApplications.first { $0.bundleURL?.path == bundlePath }
        }

        if let application {
            if !force {
                application.terminate()
                return
            }
            application.forceTerminate()
        }
        for pid in user.processIdentifiers {
            kill(pid, force ? SIGKILL : SIGTERM)
        }
    }

    // MARK: - lsof

    /// Every open file of the user's processes, as (pid, path) pairs.
    private static func openFiles() -> [(pid_t, String)] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        // -n/-P skip slow name lookups, -F pn prints machine-readable lines:
        // "p<pid>" starts a process, "n<path>" is one of its files.
        process.arguments = ["-n", "-P", "-F", "pn"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return []
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        var result: [(pid_t, String)] = []
        var pid: pid_t = 0
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
            switch line.first {
            case "p":
                pid = pid_t(line.dropFirst()) ?? 0
            case "n" where line.dropFirst().first == "/":
                result.append((pid, String(line.dropFirst())))
            default:
                break
            }
        }
        return result
    }

    /// The path to show for an open file, or nil if it isn't inside a target.
    private static func displayPath(_ path: String, among targets: [String]) -> String? {
        // lsof can show the data volume's firmlinked paths in either form.
        let path = path.hasPrefix("/System/Volumes/Data/") ? String(path.dropFirst("/System/Volumes/Data".count)) : path

        for target in targets {
            if path == target {
                return URL(fileURLWithPath: target).lastPathComponent
            }
            let prefix = target.hasSuffix("/") ? target : target + "/"
            if path.hasPrefix(prefix) {
                let relative = String(path.dropFirst(prefix.count))
                return targets.count == 1 ? relative : URL(fileURLWithPath: target).lastPathComponent + "/" + relative
            }
        }
        return nil
    }

    private static func owner(of pid: pid_t) -> (id: String, name: String, iconPath: String, bundlePath: String?) {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let executable = proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : ""

        // The outermost app bundle, so nested helper apps count as their app.
        if let range = executable.range(of: ".app/") {
            let bundlePath = String(executable[..<range.lowerBound]) + ".app"
            let application = NSRunningApplication(processIdentifier: pid)
            let name = application?.bundleURL?.path == bundlePath
                ? application?.localizedName
                : nil
            let bundleName = displayName(of: URL(fileURLWithPath: bundlePath))
            return (bundlePath, name ?? (bundleName.hasSuffix(".app") ? String(bundleName.dropLast(4)) : bundleName), bundlePath, bundlePath)
        }

        let name = executable.isEmpty ? "PID \(pid)" : URL(fileURLWithPath: executable).lastPathComponent
        return ("pid:\(pid)", name, executable, nil)
    }
}
