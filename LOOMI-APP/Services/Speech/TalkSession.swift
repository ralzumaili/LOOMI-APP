import Foundation
import Observation

/// One try to say something, TLK-01 to TLK-05. It holds the state and nothing else: the engine listens, IntentMap translates, the board acts.
/// LOOMI always asks before it does something, and every other way out leads to the pictures.
@Observable @MainActor final class TalkSession {
    enum State: Equatable {
        case ready                  // TLK-01, the microphone is off
        case listening              // TLK-02
        case processing             // TLK-03
        case confirm(IntentAction)  // TLK-04, "is this what you mean?"
        case pictures(SpeechProblem) // TLK-05
    }

    private(set) var state = State.ready

    @ObservationIgnored private let parts: SpeechParts
    @ObservationIgnored private let context: AACContext
    @ObservationIgnored private let board: AACBoard
    @ObservationIgnored private let listening: (Bool) -> Void
    @ObservationIgnored private let perform: (IntentAction) -> Void
    @ObservationIgnored private let longestListening: Duration
    @ObservationIgnored private let longestProcessing: Duration
    /// Goes up with every try and every end, so a late answer of the engine is ignored.
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private var limit: Task<Void, Never>?

    /// - Parameters:
    ///   - listening: true while the microphone may be open, so that LOOMI is silent: `LoomiAudioService.isListening`.
    ///   - perform: what a yes does: `BoardViewModel.perform`.
    init(parts: SpeechParts, context: AACContext, board: AACBoard, listening: @escaping (Bool) -> Void, perform: @escaping (IntentAction) -> Void,
         longestListening: Duration = .seconds(8), longestProcessing: Duration = .seconds(4)) {
        self.parts = parts
        self.context = context
        self.board = board
        self.listening = listening
        self.perform = perform
        self.longestListening = longestListening
        self.longestProcessing = longestProcessing
    }

    /// Only a tap on the microphone calls this. A screen that appears must not.
    func start() async {
        switch state { case .ready, .pictures: break; default: return }
        turn += 1
        let mine = turn
        var permission = parts.permission.current
        if permission == .notAsked { permission = await parts.permission.request() }
        guard mine == turn else { return }
        guard permission == .allowed else { return end(.pictures(.notAllowed)) }

        listening(true)
        state = .listening
        watch(mine)
        do {
            let prediction = try await parts.engine.recognize { [weak self] in self?.heard(mine) }
            guard mine == turn else { return }
            end(parts.map.action(for: prediction, in: context, board: board).map(State.confirm) ?? .pictures(.notUnderstood))
        } catch {
            if mine == turn { end(.pictures(error)) }
        }
    }

    /// The person taps the microphone again.
    func finishListening() { if state == .listening { parts.engine.finishListening() } }

    func answer(yes: Bool) {
        guard case .confirm(let action) = state else { return }
        end(yes ? .ready : .pictures(.notUnderstood))
        if yes { perform(action) }
    }

    /// The screen closes, the app goes to the background, or a call comes in.
    func cancel() {
        parts.engine.cancel()
        end(.ready)
    }

    private func heard(_ mine: Int) {
        guard mine == turn, state == .listening else { return }
        listening(false)
        state = .processing
    }

    /// An engine that never answers must not hold anybody.
    private func watch(_ mine: Int) {
        limit = Task { [weak self, longestListening, longestProcessing] in
            guard (try? await Task.sleep(for: longestListening)) != nil else { return }
            self?.finishListening()
            guard (try? await Task.sleep(for: longestProcessing)) != nil, let self, mine == turn else { return }
            parts.engine.cancel()
            end(.pictures(.tookTooLong))
        }
    }

    private func end(_ new: State) {
        turn += 1
        limit?.cancel()
        limit = nil
        listening(false)
        state = new
    }
}
