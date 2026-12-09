import Foundation

/// The model names one image at a time, for the window and automations alike. The window's images go first:
/// someone is looking at them. A caller that's cancelled while it waits leaves the line.
public actor NamingQueue {
    public enum Lane: Sendable { case window, automation }

    public static let shared = NamingQueue()

    private var busy = false
    private struct Waiter {
        let id: UUID
        let go: CheckedContinuation<Void, any Error>
    }
    private var waiting: [Lane: [Waiter]] = [.window: [], .automation: []]

    public init() {}

    /// `base`, taking its turn in `lane`.
    public nonisolated func namer(_ lane: Lane, _ base: @escaping Namer = Naming.onDevice) -> Namer {
        { url, again in try await self.run(lane) { try await base(url, again) } }
    }

    private func run(_ lane: Lane, _ work: @Sendable () async throws -> String) async throws -> String {
        try await turn(lane)
        defer { done(lane) }
        return try await work()
    }

    private func turn(_ lane: Lane) async throws {
        guard busy else { busy = true; return }
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (go: CheckedContinuation<Void, any Error>) in wait(Waiter(id: id, go: go), in: lane) }
        } onCancel: {
            Task { await self.leave(id) }
        }
    }

    private func wait(_ waiter: Waiter, in lane: Lane) {
        if Task.isCancelled { waiter.go.resume(throwing: CancellationError()) } else { waiting[lane, default: []].append(waiter) }
    }

    /// A window batch asks for its next image just after the last one: held a moment for it, so automations
    /// waiting in line don't take every other turn.
    private func done(_ lane: Lane) {
        if lane == .window, waiting[.window]?.isEmpty ?? true, !(waiting[.automation]?.isEmpty ?? true) {
            Task {
                try? await Task.sleep(for: .milliseconds(100))
                self.handOff()
            }
            return
        }
        handOff()
    }

    /// Hands the model to the next in line, the window's first; it stays busy meanwhile.
    private func handOff() {
        for lane in [Lane.window, .automation] where !(waiting[lane] ?? []).isEmpty {
            waiting[lane]!.removeFirst().go.resume()
            return
        }
        busy = false
    }

    private func leave(_ id: UUID) {
        for lane in [Lane.window, .automation] {
            if let i = waiting[lane]?.firstIndex(where: { $0.id == id }) {
                waiting[lane]!.remove(at: i).go.resume(throwing: CancellationError())
            }
        }
    }
}
