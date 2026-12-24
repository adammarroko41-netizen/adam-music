import Foundation

/// Stores the end date (not a running countdown), so it stays correct while the app is backgrounded.
struct SleepTimer {
    static let presets = [15, 30, 45, 60]
    static let range = 1...300

    private(set) var endDate: Date?
    /// Stops when the current song is over instead of at a time.
    private(set) var atEndOfSong = false
    var isActive: Bool { endDate != nil || atEndOfSong }

    @discardableResult
    mutating func start(minutes: Int, now: Date) -> Bool {
        guard Self.range.contains(minutes) else { return false }
        endDate = now.addingTimeInterval(TimeInterval(minutes * 60))
        atEndOfSong = false
        return true
    }

    mutating func startAtEndOfSong() {
        endDate = nil
        atEndOfSong = true
    }

    mutating func cancel() {
        endDate = nil
        atEndOfSong = false
    }

    func remaining(at now: Date) -> TimeInterval? {
        endDate.map { max(0, $0.timeIntervalSince(now)) }
    }

    func isExpired(at now: Date) -> Bool {
        endDate.map { now >= $0 } ?? false
    }
}
