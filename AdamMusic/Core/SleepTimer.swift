import Foundation

/// Stores the end date (not a running countdown), so it stays correct while the app is backgrounded.
struct SleepTimer {
    static let allowedMinutes = [15, 30, 45, 60]

    private(set) var endDate: Date?
    var isActive: Bool { endDate != nil }

    @discardableResult
    mutating func start(minutes: Int, now: Date) -> Bool {
        guard Self.allowedMinutes.contains(minutes) else { return false }
        endDate = now.addingTimeInterval(TimeInterval(minutes * 60))
        return true
    }

    mutating func cancel() { endDate = nil }

    func remaining(at now: Date) -> TimeInterval? {
        endDate.map { max(0, $0.timeIntervalSince(now)) }
    }

    func isExpired(at now: Date) -> Bool {
        endDate.map { now >= $0 } ?? false
    }
}
