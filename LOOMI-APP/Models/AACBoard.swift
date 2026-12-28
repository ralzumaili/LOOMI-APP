import Foundation

/// Where the board was opened decides what it shows and saves. It is passed with the route, never guessed from an open session.
enum AACContext: Hashable {
    case home
    case activity(sessionID: UUID)

    var boardRoute: BeneficiaryRoute {
        switch self {
        case .home: .homeFeelings
        case .activity(let id): .activityBoard(sessionID: id)
        }
    }
    fileprivate var name: String { self == .home ? "home" : "activity" }
}

enum AACGroup: String, Hashable, CaseIterable { case needs, feelings }

/// One picture of aac_board.json.
struct AACItem: Decodable, Identifiable, Equatable {
    struct HomeExtra: Decodable, Equatable { let reassureAudioLineID: String? }
    static let getSomeone = "get_someone", stop = "stop"

    let id: String
    let group: String
    let imageAsset: String
    let tileKey: FormKeys
    let phraseKey: FormKeys
    let audioLineID: String
    let addsHelpRecord: Bool
    let contexts: [String]
    let home: HomeExtra?

    var feeling: FeelingKind? { FeelingKind.allCases.first { $0.itemID == id } }
    func tile(_ form: AddressForm) -> String { tileKey.text(for: form) }
    func phrase(_ form: AddressForm) -> String { phraseKey.text(for: form) }
}

struct AACBoard: Decodable {
    let items: [AACItem]

    static func load(from bundle: Bundle = .main) throws -> AACBoard {
        try bundle.decodeJSON(from: "aac_board")
    }

    func item(_ id: String, in context: AACContext) -> AACItem? {
        items.first { $0.id == id && $0.contexts.contains(context.name) }
    }
    func pictures(_ group: AACGroup, in context: AACContext) -> [AACItem] {
        items.filter { $0.group == group.rawValue && $0.contexts.contains(context.name) }
    }
}
