import Foundation
import SwiftData

@MainActor final class SwiftDataProfileRepository: ProfileRepository {
    private let context: ModelContext
    init(context: ModelContext) { self.context = context }

    func load() throws -> BeneficiaryProfile? {
        try context.fetch(FetchDescriptor<BeneficiaryProfile>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])).first
    }

    /// One profile only. An older one, for example from a setup that never finished, is replaced.
    func create(name: String, addressForm: AddressForm, voice: VoiceOption) throws {
        for old in try context.fetch(FetchDescriptor<BeneficiaryProfile>()) { context.delete(old) }
        context.insert(BeneficiaryProfile(name: name, addressForm: addressForm, voice: voice))
        try context.saveOrRollBack()
    }

    func save() throws { try context.saveOrRollBack() }
}

@MainActor final class SwiftDataPreferencesRepository: PreferencesRepository {
    private let context: ModelContext
    init(context: ModelContext) { self.context = context }

    func load() throws -> CaregiverPreferences {
        if let saved = try context.fetch(FetchDescriptor<CaregiverPreferences>()).first { return saved }
        let new = CaregiverPreferences()
        context.insert(new)
        try context.saveOrRollBack()
        return new
    }

    func save() throws { try context.saveOrRollBack() }
}
