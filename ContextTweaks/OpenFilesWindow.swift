import AppKit
import SwiftUI

/// The state behind a What's Using This? window. It checks again every two
/// seconds, so quitting an app makes it disappear from the list on its own.
final class OpenFilesModel: ObservableObject {
    let targets: [URL]
    let title: String
    let location: String
    let icon: NSImage
    /// The volume that Eject unmounts, when the window checks a single volume.
    let ejectableVolume: URL?

    @Published private(set) var users: [OpenFileUser] = []
    @Published private(set) var quitRequests: [String: Date] = [:]
    @Published private(set) var isEjecting = false
    @Published private(set) var ejectError: String?

    /// How long an app gets to quit before the window offers Force Quit.
    static let forceQuitDelay: TimeInterval = 3

    var onEjected: () -> Void = {}

    private var timer: Timer?
    private var isScanning = false

    init(targets: [URL]) {
        self.targets = targets
        title = targets.count == 1
            ? localized("whats_using_title_one", displayName(of: targets[0]))
            : localized("whats_using_title_many")
        location = targets.count == 1
            ? targets[0].path
            : targets.map { displayName(of: $0) }.joined(separator: ", ")
        icon = NSWorkspace.shared.icon(forItems: targets)

        let values = targets.count == 1
            ? try? targets[0].resourceValues(forKeys: [.isVolumeKey, .volumeIsRootFileSystemKey])
            : nil
        ejectableVolume = values?.isVolume == true && values?.volumeIsRootFileSystem != true ? targets[0] : nil
    }

    /// Checks right away, calls `completion` after that first check, and
    /// keeps checking until `stop()`.
    func start(completion: @escaping () -> Void) {
        scan(completion: completion)
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            self?.scan(completion: {})
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func quit(_ user: OpenFileUser) {
        let force = canForceQuit(user)
        OpenFilesScanner.quit(user, force: force)
        quitRequests[user.id] = force ? .distantFuture : Date()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.scan(completion: {})
        }
    }

    func isQuitting(_ user: OpenFileUser) -> Bool {
        quitRequests[user.id] != nil && !canForceQuit(user)
    }

    func canForceQuit(_ user: OpenFileUser) -> Bool {
        guard let requested = quitRequests[user.id], requested != .distantFuture else {
            return false
        }
        return Date().timeIntervalSince(requested) >= Self.forceQuitDelay
    }

    func eject() {
        guard let volume = ejectableVolume, !isEjecting else {
            return
        }
        isEjecting = true
        ejectError = nil

        // The model lives as long as its window; holding it until the eject
        // finishes is fine.
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let result = Result { try NSWorkspace.shared.unmountAndEjectDevice(at: volume) }
            DispatchQueue.main.async { [self] in
                isEjecting = false
                switch result {
                case .success:
                    onEjected()
                case .failure:
                    ejectError = localized("whats_using_eject_failed", displayName(of: volume))
                    scan(completion: {})
                }
            }
        }
    }

    private func scan(completion: @escaping () -> Void) {
        guard !isScanning else {
            return
        }
        isScanning = true

        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let users = OpenFilesScanner.scan(self.targets)
            DispatchQueue.main.async { [self] in
                isScanning = false
                if self.users != users {
                    self.users = users
                }
                // Forget quit requests of users that are gone.
                let ids = Set(users.map(\.id))
                quitRequests = quitRequests.filter { ids.contains($0.key) }
                if users.isEmpty {
                    ejectError = nil
                }
                completion()
            }
        }
    }
}

/// Shows a What's Using This? window for some items.
final class OpenFilesWindowController: NSObject, NSWindowDelegate {
    private static var open: [OpenFilesWindowController] = []

    private let model: OpenFilesModel
    private var panel: NSPanel?

    static func show(for targets: [URL]) {
        if let existing = open.first(where: { $0.model.targets == targets }), let panel = existing.panel {
            panel.makeKeyAndOrderFront(nil)
            return
        }

        let controller = OpenFilesWindowController(model: OpenFilesModel(targets: targets))
        open.append(controller)
        AppLifetime.begin()
        // The first check takes a fraction of a second. Showing the window
        // after it avoids flashing an empty list first.
        controller.model.start { [weak controller] in
            controller?.present()
        }
    }

    private init(model: OpenFilesModel) {
        self.model = model
        super.init()
        model.onEjected = { [weak self] in
            self?.panel?.close()
        }
    }

    private func present() {
        guard panel == nil else {
            return
        }

        let hostingController = NSHostingController(rootView: OpenFilesView(model: model))
        hostingController.sizingOptions = [.preferredContentSize]

        let panel = KeyablePanel(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 300),
            styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentViewController = hostingController
        panel.title = model.title
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        panel.delegate = self
        self.panel = panel

        FloatingWindows.show(panel)
    }

    func windowWillClose(_ notification: Notification) {
        model.stop()
        Self.open.removeAll { $0 === self }
        AppLifetime.end()
    }
}

private struct OpenFilesView: View {
    @ObservedObject var model: OpenFilesModel

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if model.users.isEmpty {
                emptyState
            } else {
                userList
            }
            Divider()
            footer
        }
        .frame(width: 460)
        .animation(.easeInOut(duration: 0.2), value: model.users)
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(nsImage: model.icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 48, height: 48)

            VStack(alignment: .leading, spacing: 3) {
                Text(model.title)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(model.location)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 36)
        .padding(.bottom, 16)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 36))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.green)
            Text(localized("whats_using_free"))
                .font(.system(size: 13, weight: .medium))
            Text(localized(model.ejectableVolume == nil ? "whats_using_free_detail" : "whats_using_free_detail_volume"))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 32)
        .padding(.vertical, 28)
    }

    private var userList: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(localized(model.ejectableVolume == nil ? "whats_using_busy" : "whats_using_busy_volume"))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 4)

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(model.users.enumerated()), id: \.element.id) { index, user in
                        if index > 0 {
                            Divider().padding(.leading, 64)
                        }
                        OpenFileUserRow(user: user, model: model)
                    }
                }
            }
            .frame(height: min(CGFloat(model.users.count) * 53, 318))
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if let ejectError = model.ejectError {
                Label(ejectError, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .lineLimit(2)
            } else {
                Text(localized("whats_using_footer"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)

            if model.ejectableVolume != nil {
                if model.isEjecting {
                    ProgressView().controlSize(.small)
                }
                ejectButton
                    .disabled(model.isEjecting)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private var ejectButton: some View {
        let button = Button(action: model.eject) {
            Label(localized("whats_using_eject"), systemImage: "eject.fill")
        }
        if model.users.isEmpty {
            button.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
        } else {
            button.buttonStyle(.bordered)
        }
    }
}

private struct OpenFileUserRow: View {
    let user: OpenFileUser
    @ObservedObject var model: OpenFilesModel

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: user.iconPath))
                .resizable()
                .interpolation(.high)
                .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 2) {
                Text(user.name)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                Text(user.files.prefix(3).joined(separator: ", "))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .help(user.files.prefix(30).joined(separator: "\n"))

            Spacer(minLength: 8)

            if model.isQuitting(user) {
                ProgressView().controlSize(.small)
            } else if model.canForceQuit(user) {
                Button(localized("whats_using_force_quit"), role: .destructive) { model.quit(user) }
                    .tint(.red)
            } else {
                Button(localized("whats_using_quit")) { model.quit(user) }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }
}
