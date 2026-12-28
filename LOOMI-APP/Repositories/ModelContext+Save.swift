import SwiftData

extension ModelContext {
    /// After a failed save every record goes back to what is really saved, so the screen never shows something that was lost.
    func saveOrRollBack() throws {
        do { try save() } catch { rollback(); throw error }
    }
}
