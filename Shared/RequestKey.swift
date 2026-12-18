import Foundation
import Security

/// A random secret that authenticates requests from the Finder extension.
///
/// Any app or web page can open a contexttweaks:// URL, and some requests move
/// or replace files. The app therefore runs a request only if it carries this
/// key. The key file is readable by the user only, and other sandboxed apps
/// can't reach the folder it is in.
enum RequestKey {
    private static let length = 64

    /// Returns the key, creating it first if neither side has done so yet.
    static func load() -> String? {
        if let key = read() {
            return key
        }

        create()
        return read()
    }

    static func matches(_ candidate: String?) -> Bool {
        guard let candidate, let key = load() else {
            return false
        }

        // Compare every byte so the time taken doesn't reveal how much matched.
        let lhs = Array(candidate.utf8)
        let rhs = Array(key.utf8)
        guard lhs.count == rhs.count else {
            return false
        }
        return zip(lhs, rhs).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }

    private static func read() -> String? {
        guard let data = try? Data(contentsOf: SharedPaths.requestKeyURL),
              let key = String(data: data, encoding: .utf8),
              key.count == length else {
            return nil
        }
        return key
    }

    private static func create() {
        var bytes = [UInt8](repeating: 0, count: length / 2)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            return
        }
        let key = bytes.map { String(format: "%02x", $0) }.joined()

        do {
            try SharedPaths.ensureSupportDirectory()
        } catch {
            return
        }

        // Write a private temporary file, then link it into place. link() fails
        // if a key exists already, so the app and the extension can't replace
        // each other's key, and nobody ever reads a half-written file.
        let temporaryPath = SharedPaths.supportURL
            .appendingPathComponent(".request-key-\(UUID().uuidString)")
            .path
        guard FileManager.default.createFile(
            atPath: temporaryPath,
            contents: Data(key.utf8),
            attributes: [.posixPermissions: 0o600]
        ) else {
            return
        }
        link(temporaryPath, SharedPaths.requestKeyURL.path)
        unlink(temporaryPath)
    }
}
