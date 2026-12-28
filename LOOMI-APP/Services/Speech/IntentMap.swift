import Foundation

/// What LOOMI may do after a spoken wish. Always something the person can also reach by touch.
/// Marking a step as done is left out on purpose: speech must never do that.
enum IntentAction: Equatable {
    /// A picture of aac_board.json. Get someone and Stop are pictures too.
    case picture(itemID: String)
}

/// intent_map.json: which label of the model means which picture. The team writes it together with the taxonomy. It is not in the app yet.
struct IntentMap: Decodable, Equatable {
    static let fileName = "intent_map"

    /// Below this the answer counts as not understood. The team chooses it after validation.
    let minimumConfidence: Double
    /// Label of the model to the id of a picture.
    let intents: [String: String]

    static func load(from bundle: Bundle, board: AACBoard) throws(SpeechProblem) -> IntentMap {
        guard let url = bundle.url(forResource: fileName, withExtension: "json") else { throw .mapMissing }
        guard let data = try? Data(contentsOf: url), let map = try? JSONDecoder().decode(IntentMap.self, from: data), map.fits(board) else { throw .mapNotUsable }
        return map
    }

    /// One wrong picture id closes the whole feature, so a mistake is found before anybody uses it.
    func fits(_ board: AACBoard) -> Bool {
        let known = Set(board.items.map(\.id))
        return !intents.isEmpty && (0...1).contains(minimumConfidence) && intents.values.allSatisfy(known.contains)
    }

    /// Nil for a label without a picture, for one that this board does not have, and for an unsure answer.
    func action(for prediction: IntentPrediction, in context: AACContext, board: AACBoard) -> IntentAction? {
        guard prediction.confidence >= minimumConfidence, let id = intents[prediction.label], board.item(id, in: context) != nil else { return nil }
        return .picture(itemID: id)
    }
}
