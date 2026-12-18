import Foundation

/// Looks up a string in the Localizable.strings tables that both targets ship.
func localized(_ key: String) -> String {
    Bundle.main.localizedString(forKey: key, value: nil, table: nil)
}

/// Looks up a format string and fills in its arguments.
func localized(_ key: String, _ arguments: CVarArg...) -> String {
    String(format: localized(key), locale: Locale.current, arguments: arguments)
}

/// The name Finder shows for an item, such as "Schreibtisch" for ~/Desktop.
func displayName(of url: URL) -> String {
    FileManager.default.displayName(atPath: url.path)
}
