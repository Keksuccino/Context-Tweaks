import AppKit

/// Shows the app's windows with sample content, for checking them without
/// going through Finder. TESTING_GUIDELINES.md describes how to use it.
///
/// Run the app's executable with `--preview <scene>`. It prints the window
/// number of every window it shows (for `screencapture -l`), and quits after
/// `--seconds` (8 by default). `--offscreen` moves the windows off all screens.
enum PreviewHarness {
    enum Scene {
        case progress
        case conflict
        case error
        case openFiles([URL])
        case picker

        init?(arguments: [String]) {
            guard let index = arguments.firstIndex(of: "--preview"), arguments.indices.contains(index + 1) else {
                return nil
            }
            let paths = arguments.dropFirst(index + 2).prefix { !$0.hasPrefix("--") }
            switch arguments[index + 1] {
            case "progress": self = .progress
            case "conflict": self = .conflict
            case "error": self = .error
            case "open-files": self = .openFiles(paths.map { URL(fileURLWithPath: $0) })
            case "picker": self = .picker
            default: return nil
            }
        }
    }

    static func show(_ scene: Scene) {
        let arguments = CommandLine.arguments
        let seconds = arguments.firstIndex(of: "--seconds").flatMap { arguments.indices.contains($0 + 1) ? Double(arguments[$0 + 1]) : nil } ?? 8
        let offscreen = arguments.contains("--offscreen")

        switch scene {
        case .progress:
            showSampleProgress()
        case .conflict:
            let resolver = ConflictResolver(isMove: true)
            resolver.resolve(Bundle.main.bundleURL, remaining: 3) { _ in withExtendedLifetime(resolver) {} }
        case .error:
            AlertPresenter.showError(localized("error_move", "Report.pdf"), error: CocoaError(.fileWriteNoPermission))
        case .openFiles(let urls):
            OpenFilesWindowController.show(for: urls.isEmpty ? [URL(fileURLWithPath: NSHomeDirectory())] : urls)
        case .picker:
            DestinationPicker.choose(prompt: localized("picker_copy"), message: localized("picker_copy_message_one", "Report.pdf")) { _ in }
        }

        // Give asynchronous windows time to appear, then report them.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            for window in NSApp.windows where window.isVisible {
                if offscreen {
                    window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
                }
                print("window \(window.windowNumber) \(Int(window.frame.width))x\(Int(window.frame.height))")
            }
            fflush(stdout)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            exit(0)
        }
    }

    private static func showSampleProgress() {
        let center = ProgressCenter.shared
        let icon = NSWorkspace.shared.icon(forFile: "/System/Applications/TextEdit.app")
        let copy = center.begin(title: localized("progress_copying_one", "Holiday Video.mov", "STUFF"), icon: icon)
        let extract = center.begin(title: localized("progress_extracting", "Photos.zip"), icon: NSWorkspace.shared.icon(for: .zip))
        let checksum = center.begin(title: localized("progress_checksum_one", "Installer.dmg"), icon: NSWorkspace.shared.icon(for: .diskImage))

        let total: Int64 = 4_800_000_000
        var done: Int64 = 0
        Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in
            done += 60_000_000
            copy.report(done: done, total: total)
            extract.report(done: done / 3, total: 900_000_000)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            center.finish(checksum, message: localized("checksum_copied_one"))
        }
    }
}
