import Foundation

public enum RepeatMode: String, Codable, CaseIterable, Sendable {
    case off, all, one
}

public struct PlayQueue: Equatable, Sendable {
    public private(set) var items: [UUID]
    public private(set) var index: Int
    public var repeatMode: RepeatMode = .off
    public private(set) var isShuffled = false

    private var original: [UUID]

    /// Starts at `id`, or at the first item when nil or not found.
    public init(_ ids: [UUID], startAt id: UUID? = nil) {
        items = ids
        original = ids
        if let id, let position = ids.firstIndex(of: id) {
            index = position
        } else {
            index = 0
        }
    }

    public var current: UUID? {
        items.indices.contains(index) ? items[index] : nil
    }

    public var upNext: [UUID] {
        guard index + 1 < items.count else { return [] }
        return Array(items[(index + 1)...])
    }

    /// Auto is the track ending on its own; manual is the user tapping next.
    public mutating func advance(auto: Bool) -> UUID? {
        guard !items.isEmpty else { return nil }
        if auto, repeatMode == .one { return current }
        if index + 1 < items.count {
            index += 1
            return current
        }
        if repeatMode == .all {
            index = 0
            return current
        }
        return nil
    }

    public mutating func back() -> UUID? {
        guard !items.isEmpty else { return nil }
        if index > 0 {
            index -= 1
        } else if repeatMode == .all {
            index = items.count - 1
        }
        return current
    }

    public mutating func setShuffled(_ on: Bool, using generator: inout some RandomNumberGenerator) {
        let currentID = current
        if on {
            guard !isShuffled else { return }
            var rest = items
            if let currentID, let position = rest.firstIndex(of: currentID) {
                rest.remove(at: position)
            }
            rest.shuffle(using: &generator)
            items = currentID.map { [$0] + rest } ?? rest
            index = 0
        } else {
            guard isShuffled else { return }
            items = original
            index = currentID.flatMap { original.firstIndex(of: $0) } ?? 0
        }
        isShuffled = on
    }

    public mutating func remove(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        let removedBefore = items[..<min(index, items.count)].count { ids.contains($0) }
        items.removeAll { ids.contains($0) }
        original.removeAll { ids.contains($0) }
        index = min(max(0, index - removedBefore), max(0, items.count - 1))
    }

    /// Offsets are positions inside `upNext`.
    public mutating func moveUpNext(fromOffsets source: IndexSet, toOffset destination: Int) {
        guard index + 1 < items.count else { return }
        var tail = Array(items[(index + 1)...])
        let moving = source.compactMap { tail.indices.contains($0) ? tail[$0] : nil }
        var target = destination
        for offset in source.sorted(by: >) where tail.indices.contains(offset) {
            tail.remove(at: offset)
            if offset < target { target -= 1 }
        }
        tail.insert(contentsOf: moving, at: min(max(0, target), tail.count))
        items.replaceSubrange((index + 1)..., with: tail)
    }

    public mutating func clearUpNext() {
        guard let currentID = current else { return }
        items = [currentID]
        original.removeAll { !items.contains($0) }
        index = 0
    }
}
