/// Fade-in and fade-out applied to a stream of interleaved blocks whose total length is unknown until the end.
///
/// Both fades last `min(maxFrames, total / 2)`. Holding back `2 * maxFrames` frames makes every frame released
/// mid-stream belong to a source at least that long, so its fade-in length is already exact, and the fade-out
/// lands on the real last frame rather than on an estimated duration.
struct Fades {
    let channels: Int
    let maxFrames: Int
    let fadeIn: Bool
    let fadeOut: Bool

    private var held: [Float] = []
    private var start = 0
    private var released = 0

    init(channels: Int, maxFrames: Int, fadeIn: Bool, fadeOut: Bool) {
        self.channels = channels
        self.maxFrames = max(1, maxFrames)
        self.fadeIn = fadeIn
        self.fadeOut = fadeOut
    }

    private var heldFrames: Int { (held.count - start) / channels }

    /// Samples ready to write; may be empty while the tail is being collected.
    mutating func process(_ block: [Float]) -> [Float] {
        guard fadeIn || fadeOut else { return block }
        held.append(contentsOf: block)
        let ready = heldFrames - 2 * maxFrames
        guard ready > 0 else { return [] }

        var out = Array(held[start..<(start + ready * channels)])
        if fadeIn { Self.ramp(&out, channels: channels, from: released, length: Double(maxFrames), total: nil) }
        released += ready
        start += ready * channels
        if start > held.count / 2 {
            held.removeFirst(start)
            start = 0
        }
        return out
    }

    /// The held tail with both fades applied, now that the total length is known.
    mutating func finish() -> [Float] {
        guard fadeIn || fadeOut else { return [] }
        var out = Array(held[start...])
        let total = released + heldFrames
        let length = min(Double(maxFrames), Double(total) / 2)
        if fadeIn { Self.ramp(&out, channels: channels, from: released, length: length, total: nil) }
        if fadeOut { Self.ramp(&out, channels: channels, from: released, length: length, total: total) }
        held = []
        start = 0
        released = total
        return out
    }

    /// Multiplies frames by a linear ramp: rising from the start, or falling to 0 at the last frame when `total` is set.
    private static func ramp(_ samples: inout [Float], channels: Int, from first: Int, length: Double, total: Int?) {
        guard length > 0 else { return }
        let frames = samples.count / channels
        for frame in 0..<frames {
            let position = first + frame
            let distance = total.map { Double($0 - 1 - position) } ?? Double(position)
            guard distance < length else {
                if total == nil { break } else { continue }
            }
            let gain = Float(max(0, distance / length))
            for channel in 0..<channels { samples[frame * channels + channel] *= gain }
        }
    }
}
