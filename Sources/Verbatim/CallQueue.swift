import Foundation

/// Lets one call at a time through, in the order they came. A recognizer's engine keeps state while it
/// decodes (WhisperKit's pipeline is a non-Sendable class), and an actor alone doesn't help: it lets
/// another call in at every `await`. A waiting call that is cancelled leaves the line at once.
package actor CallQueue {
    private var busy = false
    private var waiting: [(id: UInt64, continuation: CheckedContinuation<Void, Error>)] = []
    private var next: UInt64 = 0

    package init() {}

    package func run<T: Sendable>(_ body: @Sendable () async throws -> T) async throws -> T {
        try await enter()
        defer { leave() }
        return try await body()
    }

    private func enter() async throws {
        try Task.checkCancellation()
        if !busy { busy = true; return }
        next += 1
        let id = next
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                waiting.append((id, continuation))
            }
        } onCancel: {
            Task { await self.abandon(id) }
        }
    }

    private func abandon(_ id: UInt64) {
        guard let index = waiting.firstIndex(where: { $0.id == id }) else { return }
        waiting.remove(at: index).continuation.resume(throwing: CancellationError())
    }

    private func leave() {
        if waiting.isEmpty { busy = false } else { waiting.removeFirst().continuation.resume() } // the turn passes on, busy stays
    }
}
