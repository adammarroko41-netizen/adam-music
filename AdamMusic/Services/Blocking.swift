import Foundation

enum Blocking {
    /// Runs blocking file work on a GCD thread instead of Swift's small cooperative thread pool.
    static func run<T>(_ work: @escaping () -> T) async -> T {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: work()) }
        }
    }

    /// `work`'s result, or `fallback` once `seconds` have passed. The scan must never wait forever on one file
    /// (e.g. a cloud file that cannot download). ponytail: a hung read keeps its thread until it returns.
    static func withTimeout<T>(_ seconds: Double, fallback: T, _ work: @escaping () async -> T) async -> T {
        let gate = Gate()
        return await withCheckedContinuation { continuation in
            Task.detached {
                let value = await work()
                if gate.claim() { continuation.resume(returning: value) }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds) {
                if gate.claim() { continuation.resume(returning: fallback) }
            }
        }
    }

    /// First caller wins.
    private final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        func claim() -> Bool {
            lock.lock(); defer { lock.unlock() }
            if done { return false }
            done = true
            return true
        }
    }
}
