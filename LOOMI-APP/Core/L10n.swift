import Foundation

/// Texts by key from Localizable.xcstrings. SwiftUI's Text("key") works too. Use this when a text has values in it.
enum L10n {
    static func string(_ key: String, _ values: any CVarArg...) -> String {
        string(key, locale: .current, values: values)
    }
    /// The report chooses its own locale for numbers.
    static func string(_ key: String, locale: Locale, values: [any CVarArg]) -> String {
        let format = Bundle.main.localizedString(forKey: key, value: nil, table: nil)
        guard !values.isEmpty else { return format }
        let text = String(format: format, locale: locale, arguments: values)
        // A text that starts with an isolated value has no direction of its own. In Arabic it must still run from the right.
        return isArabic && text.hasPrefix("\u{2068}") ? "\u{200F}" + text : text
    }

    /// Keeps a name in its own direction, so that "Hi, نور!" and "هلا Noor!" keep their punctuation in place.
    static func isolated(_ name: String) -> String { "\u{2068}\(name)\u{2069}" }

    static var isArabic: Bool { Bundle.main.preferredLocalizations.first?.hasPrefix("ar") == true }
}
