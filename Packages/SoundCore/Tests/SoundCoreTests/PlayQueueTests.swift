import Foundation
import Testing
@testable import SoundCore

/// Deterministic generator so shuffle tests are reproducible.
private struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

private let ids = (1...5).map { _ in UUID() }

@Suite("PlayQueue")
struct PlayQueueTests {
    @Test("Init starts at the given id or the first item")
    func initStart() {
        let queue = PlayQueue(ids, startAt: ids[2])
        #expect(queue.current == ids[2])
        #expect(queue.index == 2)
        #expect(queue.upNext == [ids[3], ids[4]])

        #expect(PlayQueue(ids).current == ids[0])
        #expect(PlayQueue(ids, startAt: UUID()).current == ids[0])
        #expect(PlayQueue([]).current == nil)
        #expect(PlayQueue([]).upNext.isEmpty)
    }

    @Test("Advance moves forward and stops at the end when repeat is off")
    func advanceOff() {
        var queue = PlayQueue(ids, startAt: ids[3])
        #expect(queue.advance(auto: true) == ids[4])
        #expect(queue.advance(auto: true) == nil)
        #expect(queue.current == ids[4])
        #expect(queue.advance(auto: false) == nil)
        #expect(queue.current == ids[4])
    }

    @Test("Advance wraps to the start when repeat is all")
    func advanceAll() {
        var queue = PlayQueue(ids, startAt: ids[4])
        queue.repeatMode = .all
        #expect(queue.advance(auto: true) == ids[0])
        #expect(queue.advance(auto: false) == ids[1])
    }

    @Test("Repeat one only repeats for auto advance")
    func advanceOne() {
        var queue = PlayQueue(ids, startAt: ids[4])
        queue.repeatMode = .one
        #expect(queue.advance(auto: true) == ids[4])
        #expect(queue.advance(auto: false) == nil)
        #expect(queue.current == ids[4])

        var middle = PlayQueue(ids, startAt: ids[1])
        middle.repeatMode = .one
        #expect(middle.advance(auto: true) == ids[1])
        #expect(middle.advance(auto: false) == ids[2])
    }

    @Test("Back walks back and wraps only when repeat is all")
    func back() {
        var queue = PlayQueue(ids, startAt: ids[1])
        #expect(queue.back() == ids[0])
        #expect(queue.back() == ids[0])

        queue.repeatMode = .all
        #expect(queue.back() == ids[4])
        #expect(queue.back() == ids[3])

        var empty = PlayQueue([])
        #expect(empty.back() == nil)
    }

    @Test("Shuffle keeps the current item first and unshuffle restores the order")
    func shuffleRoundTrip() {
        let original = PlayQueue(ids, startAt: ids[2])
        var queue = original
        var generator = SplitMix64(seed: 42)

        queue.setShuffled(true, using: &generator)
        #expect(queue.isShuffled)
        #expect(queue.current == ids[2])
        #expect(queue.index == 0)
        #expect(Set(queue.items) == Set(ids))
        #expect(queue.items.count == ids.count)

        queue.setShuffled(false, using: &generator)
        #expect(!queue.isShuffled)
        #expect(queue.items == ids)
        #expect(queue.current == ids[2])
        #expect(queue.index == 2)
    }

    @Test("Shuffle actually reorders the rest for this seed")
    func shuffleReorders() {
        var queue = PlayQueue(ids)
        var generator = SplitMix64(seed: 7)
        queue.setShuffled(true, using: &generator)
        #expect(queue.items.first == ids[0])
        #expect(queue.items != ids)
    }

    @Test("Remove current clamps to the item that took its place")
    func removeCurrent() {
        var queue = PlayQueue(ids, startAt: ids[2])
        queue.remove([ids[2]])
        #expect(queue.current == ids[3])
        #expect(queue.items.count == 4)
        #expect(!queue.items.contains(ids[2]))
    }

    @Test("Remove before current keeps the same current item")
    func removeBeforeCurrent() {
        var queue = PlayQueue(ids, startAt: ids[3])
        queue.remove([ids[0], ids[1]])
        #expect(queue.current == ids[3])
        #expect(queue.upNext == [ids[4]])
    }

    @Test("Remove then unshuffle does not bring removed ids back")
    func removeThenUnshuffle() {
        var queue = PlayQueue(ids, startAt: ids[1])
        var generator = SplitMix64(seed: 3)
        queue.setShuffled(true, using: &generator)
        queue.remove([ids[4]])
        queue.setShuffled(false, using: &generator)
        #expect(queue.items == [ids[0], ids[1], ids[2], ids[3]])
        #expect(queue.current == ids[1])
    }

    @Test("Move up next follows SwiftUI offsets")
    func moveUpNext() {
        var queue = PlayQueue(ids, startAt: ids[0])
        queue.moveUpNext(fromOffsets: IndexSet(integer: 1), toOffset: 0)
        #expect(queue.upNext == [ids[2], ids[1], ids[3], ids[4]])

        queue.moveUpNext(fromOffsets: IndexSet(integer: 0), toOffset: 4)
        #expect(queue.upNext == [ids[1], ids[3], ids[4], ids[2]])
        #expect(queue.current == ids[0])
    }

    @Test("Clear up next keeps only the current item")
    func clearUpNext() {
        var queue = PlayQueue(ids, startAt: ids[2])
        queue.clearUpNext()
        #expect(queue.items == [ids[2]])
        #expect(queue.upNext.isEmpty)
        #expect(queue.current == ids[2])

        queue.clearUpNext()
        #expect(queue.items == [ids[2]])
        #expect(PlayQueue([]).current == nil)
    }
}
