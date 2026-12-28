import Foundation

enum AddressForm: String, Codable, CaseIterable { case masculine, feminine }

enum VoiceOption: String, Codable, CaseIterable { case voice1, voice2 }

enum AppearanceOption: String, Codable, CaseIterable { case dark, light, system }

enum FeelingKind: String, Codable, CaseIterable {
    case happy, sad, upset, scared, tired, sleepy   // the order on screen
    var itemID: String { "feel_" + rawValue }       // the same ID as in aac_board.json
}
