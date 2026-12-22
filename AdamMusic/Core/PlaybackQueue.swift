import Foundation

enum RepeatMode: String, Codable, CaseIterable { case off, all, one }
enum BackResult: Equatable { case restart, previous(SongID) }

/// The whole queue logic: a context (album, playlist, list) plus a FIFO „Als Nächstes“ list
/// filled by swipe-right. Pure value type, no AVFoundation.
struct PlaybackQueue: Codable {
    /// Saved across restarts. Without the history: „Zurück“ then follows the context.
    private enum CodingKeys: String, CodingKey {
        case context, originalContext, contextIndex, upNext, current, currentFromUpNext, isShuffled, repeatMode
    }

    struct HistoryEntry: Equatable {
        let id: SongID
        let contextIndex: Int?
        var fromUpNext = false
    }

    private(set) var context: [SongID] = []
    private(set) var originalContext: [SongID] = []
    private(set) var contextIndex: Int?
    private(set) var upNext: [SongID] = []
    private(set) var current: SongID?
    private(set) var history: [HistoryEntry] = []
    /// The current song came from „Als Nächstes“; „Zurück“ puts it back at the front, so P1 → Weiter → P2 again.
    private(set) var currentFromUpNext = false
    private(set) var isShuffled = false
    var repeatMode: RepeatMode = .off
    /// Injected so tests are deterministic.
    var shuffler: ([SongID]) -> [SongID] = { $0.shuffled() }

    var upcomingContext: [SongID] {
        guard let i = contextIndex, i + 1 < context.count else { return [] }
        return Array(context[(i + 1)...])
    }

    mutating func play(context newContext: [SongID], startAt index: Int) {
        guard newContext.indices.contains(index) else { return }
        // „Zurück“ stays within the new list; old entries point into the previous one.
        history = []
        originalContext = newContext
        context = newContext
        contextIndex = index
        if isShuffled { shuffleAfter(index) }
        current = context[index]
        currentFromUpNext = false
    }

    /// Always appends; an empty list makes the song priority 1 = next.
    @discardableResult
    mutating func enqueue(_ id: SongID) -> Int {
        upNext.append(id)
        return upNext.count
    }

    /// Before everything already queued.
    mutating func playNext(_ id: SongID) { upNext.insert(id, at: 0) }

    @discardableResult
    mutating func advance(auto: Bool) -> SongID? {
        if auto, repeatMode == .one, let current { return current }
        pushHistory()
        if !upNext.isEmpty {
            current = upNext.removeFirst()
            currentFromUpNext = true
            return current
        }
        currentFromUpNext = false
        let next = (contextIndex ?? -1) + 1
        if next < context.count {
            contextIndex = next
            current = context[next]
        } else if repeatMode == .all, !context.isEmpty {
            contextIndex = 0
            current = context[0]
        } else {
            current = nil
        }
        return current
    }

    /// What `advance(auto: true)` would return, without changing anything.
    func peekNext() -> SongID? {
        var copy = self
        return copy.advance(auto: true)
    }

    /// Endless mode: more songs after the end of the context.
    mutating func appendToContext(_ ids: [SongID]) {
        context += ids
        originalContext += ids
    }

    /// Nothing playable: forget the current song so no phantom track stays loaded.
    mutating func stop() {
        current = nil
        contextIndex = nil
        currentFromUpNext = false
    }

    mutating func back(elapsed: TimeInterval) -> BackResult {
        guard elapsed <= 3, let previous = history.popLast() ?? predecessor else { return .restart }
        if currentFromUpNext, let current { upNext.insert(current, at: 0) }
        current = previous.id
        contextIndex = previous.contextIndex
        currentFromUpNext = previous.fromUpNext
        return .previous(previous.id)
    }

    /// The song above in the list, e.g. when an album was started at song 5.
    private var predecessor: HistoryEntry? {
        guard let i = contextIndex else { return nil }
        let index = currentFromUpNext ? i : i - 1
        return context.indices.contains(index) ? HistoryEntry(id: context[index], contextIndex: index) : nil
    }

    mutating func setShuffle(_ on: Bool) {
        guard on != isShuffled else { return }
        isShuffled = on
        guard let i = contextIndex, context.indices.contains(i) else { return }
        if on {
            shuffleAfter(i)
        } else {
            let anchor = context[i]
            context = originalContext
            contextIndex = originalContext.firstIndex(of: anchor) ?? 0
        }
    }

    /// SwiftUI `onMove` semantics: `destination` is the insertion offset before removal.
    mutating func moveUpNext(from source: Int, to destination: Int) {
        guard upNext.indices.contains(source), (0...upNext.count).contains(destination) else { return }
        let item = upNext.remove(at: source)
        upNext.insert(item, at: destination > source ? destination - 1 : destination)
    }

    mutating func removeUpNext(at index: Int) {
        guard upNext.indices.contains(index) else { return }
        upNext.remove(at: index)
    }

    /// Tap in „Als Nächstes“: play that song now; the ones before it are skipped.
    mutating func jumpToUpNext(at index: Int) {
        guard upNext.indices.contains(index) else { return }
        pushHistory()
        current = upNext[index]
        upNext.removeFirst(index + 1)
        currentFromUpNext = true
    }

    /// Tap in „Aus …“: play that song of the context now; „Als Nächstes“ stays.
    mutating func jumpToUpcoming(at offset: Int) {
        guard let i = contextIndex, offset >= 0, context.indices.contains(i + 1 + offset) else { return }
        pushHistory()
        contextIndex = i + 1 + offset
        current = context[i + 1 + offset]
        currentFromUpNext = false
    }

    /// `offset` counts within `upcomingContext`.
    mutating func removeUpcoming(at offset: Int) {
        guard let i = contextIndex else { return }
        let index = i + 1 + offset
        guard offset >= 0, context.indices.contains(index) else { return }
        let id = context.remove(at: index)
        if isShuffled {
            if let j = originalContext.firstIndex(of: id) { originalContext.remove(at: j) }
        } else {
            originalContext.remove(at: index)
        }
    }

    private mutating func pushHistory() {
        if let current { history.append(HistoryEntry(id: current, contextIndex: contextIndex, fromUpNext: currentFromUpNext)) }
    }

    private mutating func shuffleAfter(_ i: Int) {
        context = Array(context[...i]) + shuffler(Array(context[(i + 1)...]))
    }
}
