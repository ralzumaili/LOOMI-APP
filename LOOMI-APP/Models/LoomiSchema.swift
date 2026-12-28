import SwiftData

/// The first version of the store. A later change adds a new version and a migration stage.
enum LoomiSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] {
        [BeneficiaryProfile.self, CaregiverPreferences.self, ActivitySetting.self, ActivitySession.self,
         StepCompletionRecord.self, AssistanceRequest.self, InstructionReplay.self, TodayFeeling.self]
    }
}

enum LoomiMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [LoomiSchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}
