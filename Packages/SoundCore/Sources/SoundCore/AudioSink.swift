import Foundation

/// Receives interleaved Float32 PCM blocks and writes one output file.
protocol AudioSink: AnyObject {
    func write(_ interleaved: [Float]) async throws
    func finish() async throws
}
