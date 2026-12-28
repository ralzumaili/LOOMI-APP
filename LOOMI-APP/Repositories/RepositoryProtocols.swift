import Foundation

@MainActor protocol ProfileRepository {
    func load() throws -> BeneficiaryProfile?
    func create(name: String, addressForm: AddressForm, voice: VoiceOption) throws
    func save() throws
}

@MainActor protocol PreferencesRepository {
    /// Returns the one record. Creates it with the default values if there is none.
    func load() throws -> CaregiverPreferences
    func save() throws
}

@MainActor protocol ActivityRepository {
    func activities() throws -> [ActivityDefinition]
    /// Steps, timer and last screen. Nil for an activity that is not there yet.
    func content(for activityID: String) throws -> ActivityContent?
    func setting(for activityID: String) throws -> ActivitySetting
    func save() throws
}

@MainActor protocol SessionRepository {
    func openSessions() throws -> [ActivitySession]
    func start(activityID: String, firstStepID: String, timerSeconds: Int) throws -> ActivitySession
    /// Done and Back in one save: the mark, the step on screen, the status and the time left. Nothing changes if saving fails.
    /// A step that is already marked in this session gets no second record.
    func move(_ session: ActivitySession, to stepID: String, marking marked: String?, status: SessionStatus, remainingSeconds: Int) throws
    func setTimerHidden(_ isHidden: Bool, in session: ActivitySession) throws
    func addReplay(stepID: String, in session: ActivitySession) throws
    func addAssistanceRequest(stepID: String, in session: ActivitySession) throws
    func update(_ session: ActivitySession, status: SessionStatus, remainingSeconds: Int?) throws
    /// "I want to stop". It never fails for the person: from now on the session is not open any more.
    /// If it cannot be saved, it is remembered and tried again. Returns whether it is already saved.
    @discardableResult func stop(_ id: UUID, at date: Date) -> Bool
    /// Closes open sessions not used for 4 hours as stopped, with `endedAt = lastActivityAt`.
    func closeExpired(now: Date) throws
    func closedSessions(from: Date, to: Date) throws -> [ActivitySession]
}

@MainActor protocol TodayFeelingRepository {
    /// Today's record, or nil. Deletes a record from another day.
    func current(now: Date) throws -> TodayFeeling?
    /// Called only from a tap on the Home feelings board.
    func choose(_ feeling: FeelingKind, now: Date) throws
}
