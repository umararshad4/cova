import Foundation

/// Localisation, using the English string as its own key.
///
/// Apple's `genstrings` convention, and it is the right one for a project this size: an untranslated
/// string falls back to readable English automatically, so adding a language never leaves blanks or
/// `settings.pane.title` on screen, and a `.strings` file only has to contain the lines somebody has
/// actually translated. The alternative — symbolic keys — means every new string needs an entry in
/// every language file before the UI reads correctly in *any* of them.
///
/// Deliberately a free function with a one-letter name. The alternative is `NSLocalizedString(_:
/// comment:)` at four hundred call sites, and a wrapper nobody wants to type does not get used.
func L(_ english: String) -> String {
    NSLocalizedString(english, tableName: nil, bundle: .main, value: english, comment: "")
}

/// Interpolating version. The format string is what gets translated, so a language that needs a
/// different word order can reorder the arguments with `%1$@`.
func L(_ english: String, _ arguments: CVarArg...) -> String {
    String(format: L(english), arguments: arguments)
}

/// Which languages this build actually ships, for the Settings readout.
enum Localization {
    static var available: [String] {
        // Deduped: a language listed in both CFBundleLocalizations and as an .lproj directory —
        // which is the correct way to ship one — is reported twice by `Bundle.localizations`.
        Array(Set(Bundle.main.localizations.filter { $0 != "Base" })).sorted()
    }

    static var active: String {
        Bundle.main.preferredLocalizations.first ?? "en"
    }

    static func displayName(_ code: String) -> String {
        Locale.current.localizedString(forLanguageCode: code)?.capitalized ?? code
    }
}
