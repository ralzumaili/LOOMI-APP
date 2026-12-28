import Foundation

/// The list of spoken lines, by cue ID. Made by AudioProduction/Tools/loomi_audio.py from AudioManifest.json. Do not edit the JSON by hand.
struct AudioCatalog: Decodable {
    /// The only language with recordings so far.
    static let recordedLanguage = "ar"

    enum Use: String, Decodable {
        case mvp        // may play
        case talk       // may play only if Talk to LOOMI is in the app
        case afterP0    // has a place, not approved yet
        case onHold     // no place in the app, or no automatic playback yet
    }
    enum Form: String, Decodable { case shared, masculine, feminine }

    struct File: Decodable {
        let form: Form
        let voice: VoiceOption
        let locale: String
        let name: String
        /// The project owner approved this recording for a release: after listening to it, or together with the whole library.
        /// Which of the two is written as `approval` in the JSON and in AudioProduction/AudioManifest.json.
        let accepted: Bool
    }
    struct Line: Decodable {
        struct Text: Decodable { let masculine: String; let feminine: String }
        let id: String
        let number: String
        let use: Use
        let text: Text
        let files: [File]

        /// The voice and the form of address are two separate choices. Another voice is never used instead.
        func file(form: AddressForm, voice: VoiceOption, language: String = recordedLanguage) -> File? {
            let mine = files.filter { $0.voice == voice && ($0.locale == language || $0.locale.hasPrefix(language + "-")) }
            return mine.first { $0.form.rawValue == form.rawValue } ?? mine.first { $0.form == .shared }
        }
        func text(for form: AddressForm) -> String { form == .masculine ? text.masculine : text.feminine }
    }

    let schemaVersion: Int
    let script: String
    let lines: [Line]
    private let byID: [String: Line]

    private enum CodingKeys: String, CodingKey { case schemaVersion, script, lines }
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try box.decode(Int.self, forKey: .schemaVersion)
        script = try box.decode(String.self, forKey: .script)
        lines = try box.decode([Line].self, forKey: .lines)
        byID = Dictionary(lines.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    static func load(from bundle: Bundle) throws -> AudioCatalog {
        try bundle.decodeJSON(from: "loomi_audio_catalog")
    }

    func line(_ id: String) -> Line? { byID[id] }

    /// Files a release needs and does not have. A release test should expect an empty list.
    func missingFiles(in bundle: Bundle, includesTalk: Bool) -> [String] {
        lines.filter { $0.use == .mvp || (includesTalk && $0.use == .talk) }
            .flatMap(\.files)
            .filter { !$0.accepted || bundle.url(forResource: $0.name, withExtension: nil) == nil }
            .map(\.name)
    }
}
