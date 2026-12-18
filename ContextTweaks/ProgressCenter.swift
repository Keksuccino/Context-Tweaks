import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// One running job, shown as a row in the progress panel.
///
/// The worker threads report progress through `report(done:total:)`, as often
/// as they like. The row's values are only ever changed on the main thread.
final class ProgressTask: ObservableObject, Identifiable {
    let id = UUID()
    let icon: NSImage

    @Published private(set) var title: String
    /// nil shows an indeterminate bar.
    @Published private(set) var fraction: Double?
    @Published private(set) var detail: String
    /// Replaces the bar once the job is done, for jobs whose result isn't
    /// visible anywhere else, such as a copied checksum.
    @Published private(set) var completionMessage: String?

    fileprivate var isFinished = false

    private let lock = NSLock()
    private var cancelled = false
    private var latestBytes: (done: Int64, total: Int64)?
    private var updateScheduled = false
    private var rateBaseline: (date: Date, bytes: Int64)?

    private static let remainingTimeFormatter: DateComponentsFormatter = {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.hour, .minute, .second]
        formatter.unitsStyle = .full
        formatter.maximumUnitCount = 1
        formatter.includesApproximationPhrase = true
        formatter.includesTimeRemainingPhrase = true
        return formatter
    }()

    fileprivate init(title: String, icon: NSImage) {
        self.title = title
        self.icon = icon
        detail = localized("progress_preparing")
    }

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
        detail = localized("progress_stopping")
    }

    /// Shows how many of the job's bytes are done. Callable from any thread;
    /// the panel picks the latest value up to ten times a second.
    func report(done: Int64, total: Int64) {
        lock.lock()
        latestBytes = (done, total)
        let needsUpdate = !updateScheduled
        updateScheduled = true
        lock.unlock()

        if needsUpdate {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                self?.applyLatestBytes()
            }
        }
    }

    fileprivate func complete(with message: String) {
        completionMessage = message
    }

    private func applyLatestBytes() {
        lock.lock()
        let bytes = latestBytes
        let cancelled = cancelled
        updateScheduled = false
        lock.unlock()

        guard let bytes, bytes.total > 0, !cancelled else {
            return
        }

        let done = min(bytes.done, bytes.total)
        fraction = Double(done) / Double(bytes.total)

        let doneText = ByteCountFormatter.string(fromByteCount: done, countStyle: .file)
        let totalText = ByteCountFormatter.string(fromByteCount: bytes.total, countStyle: .file)
        if let remaining = remainingTime(done: done, total: bytes.total),
           let remainingText = Self.remainingTimeFormatter.string(from: remaining) {
            detail = localized("progress_bytes_and_time", doneText, totalText, remainingText)
        } else {
            detail = localized("progress_bytes", doneText, totalText)
        }
    }

    /// Estimates the time left from the average rate since the first bytes
    /// arrived. Rounded, so the text doesn't flicker with every update.
    private func remainingTime(done: Int64, total: Int64) -> TimeInterval? {
        guard let baseline = rateBaseline else {
            if done > 0 {
                rateBaseline = (Date(), done)
            }
            return nil
        }

        let elapsed = Date().timeIntervalSince(baseline.date)
        let rate = Double(done - baseline.bytes) / elapsed
        guard elapsed >= 1, rate > 0 else {
            return nil
        }

        let remaining = Double(total - done) / rate
        let step: Double = remaining > 90 ? 60 : 5
        return max(step, (remaining / step).rounded() * step)
    }
}

/// Shows running jobs in a small floating panel.
///
/// A job only appears if it is still running after half a second, so quick
/// ones never flash a window. The panel closes when its last row is gone.
final class ProgressCenter: ObservableObject {
    static let shared = ProgressCenter()

    @Published private(set) var visibleTasks: [ProgressTask] = []

    private let revealDelay: TimeInterval = 0.5
    private let completionMessageDuration: TimeInterval = 1.6
    private var panel: NSPanel?
    private var panelTopEdge: CGFloat?

    /// Starts a job. Call on the main thread, and end it with `finish`.
    func begin(title: String, icon: NSImage) -> ProgressTask {
        dispatchPrecondition(condition: .onQueue(.main))
        let task = ProgressTask(title: title, icon: icon)
        AppLifetime.begin()

        DispatchQueue.main.asyncAfter(deadline: .now() + revealDelay) { [weak self, weak task] in
            guard let self, let task, !task.isFinished else {
                return
            }
            visibleTasks.append(task)
            showPanel()
        }
        return task
    }

    /// Ends a job. With a message, a visible row shows it briefly before it goes.
    func finish(_ task: ProgressTask, message: String? = nil) {
        dispatchPrecondition(condition: .onQueue(.main))
        task.isFinished = true

        if let message, visibleTasks.contains(where: { $0 === task }) {
            task.complete(with: message)
            DispatchQueue.main.asyncAfter(deadline: .now() + completionMessageDuration) { [weak self] in
                self?.remove(task)
                AppLifetime.end()
            }
        } else {
            remove(task)
            AppLifetime.end()
        }
    }

    private func remove(_ task: ProgressTask) {
        visibleTasks.removeAll { $0 === task }
        if visibleTasks.isEmpty {
            panel?.orderOut(nil)
            panelTopEdge = nil
        }
    }

    private func showPanel() {
        let panel = panel ?? makePanel()
        self.panel = panel
        guard !panel.isVisible else {
            return
        }

        panel.layoutIfNeeded()
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            let size = panel.frame.size
            let top = visible.maxY - 96
            panel.setFrameOrigin(NSPoint(x: (visible.midX - size.width / 2).rounded(), y: top - size.height))
            panelTopEdge = top
        }
        panel.orderFrontRegardless()
    }

    private func makePanel() -> NSPanel {
        let hostingController = NSHostingController(rootView: ProgressListView(center: self))
        hostingController.sizingOptions = [.preferredContentSize]

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 80),
            styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentViewController = hostingController
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(button)?.isHidden = true
        }
        FloatingWindows.prepare(panel)
        // The panel only shows progress. It must not take the keyboard from Finder.
        panel.becomesKeyOnlyIfNeeded = true

        // Rows come and go while the panel is open. Keep its top edge in place,
        // so the rows that stay don't jump around.
        NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: panel, queue: .main) { [weak self, weak panel] _ in
            guard let self, let panel, let top = panelTopEdge else {
                return
            }
            panel.setFrameOrigin(NSPoint(x: panel.frame.minX, y: top - panel.frame.height))
        }
        NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: .main) { [weak self, weak panel] _ in
            guard let self, let panel, panelTopEdge != nil else {
                return
            }
            panelTopEdge = panel.frame.maxY
        }
        return panel
    }
}

private struct ProgressListView: View {
    @ObservedObject var center: ProgressCenter

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(center.visibleTasks.enumerated()), id: \.element.id) { index, task in
                if index > 0 {
                    Divider().padding(.leading, 64)
                }
                ProgressRow(task: task)
            }
        }
        .frame(width: 420)
        .padding(.vertical, 4)
    }
}

private struct ProgressRow: View {
    @ObservedObject var task: ProgressTask

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: task.icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 5) {
                Text(task.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)

                if let message = task.completionMessage {
                    Label {
                        Text(message)
                    } icon: {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                } else {
                    Group {
                        if let fraction = task.fraction {
                            ProgressView(value: fraction)
                        } else {
                            ProgressView()
                        }
                    }
                    .progressViewStyle(.linear)
                    .controlSize(.small)

                    Text(task.detail)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }

            if task.completionMessage == nil {
                Button(action: task.cancel) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(localized("progress_stop"))
                .disabled(task.isCancelled)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .animation(.easeOut(duration: 0.15), value: task.completionMessage)
    }
}

extension NSWorkspace {
    /// The icon Finder shows for items: the item's own icon for one item, a
    /// stack of documents for several.
    func icon(forItems urls: [URL]) -> NSImage {
        icon(forFiles: urls.map(\.path)) ?? icon(for: .data)
    }
}
