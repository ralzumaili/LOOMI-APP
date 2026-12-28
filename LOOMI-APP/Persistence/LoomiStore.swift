import Foundation
import SwiftData

/// Creates the store. It stays on this device: no CloudKit, and its folder is left out of backups.
enum LoomiStore {
    static func onDisk(folder: URL = .applicationSupportDirectory.appending(path: "LoomiStore")) throws -> ModelContainer {
        var folder = folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        return try container(ModelConfiguration(schema: schema, url: folder.appending(path: "loomi.store"), cloudKitDatabase: .none))
    }

    static func inMemory() throws -> ModelContainer {
        try container(ModelConfiguration(UUID().uuidString, schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
    }

    private static var schema: Schema { Schema(versionedSchema: LoomiSchemaV1.self) }
    private static func container(_ configuration: ModelConfiguration) throws -> ModelContainer {
        try ModelContainer(for: schema, migrationPlan: LoomiMigrationPlan.self, configurations: configuration)
    }
}
