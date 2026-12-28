import Foundation

extension Bundle {
    /// Reads one of the content files of the app: activities, steps, picture board, audio catalog.
    func decodeJSON<T: Decodable>(_ type: T.Type = T.self, from name: String) throws -> T {
        guard let url = url(forResource: name, withExtension: "json") else { throw CocoaError(.fileNoSuchFile) }
        return try JSONDecoder().decode(type, from: Data(contentsOf: url))
    }
}
