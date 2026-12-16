import AVFoundation
import Foundation
import Testing
@testable import SoundCore

private func sine(seconds: Double, sampleRate: Double, channels: Int) -> [Float] {
    let frames = Int(seconds * sampleRate)
    let step = 2 * Double.pi * 440 / sampleRate
    var samples: [Float] = []
    samples.reserveCapacity(frames * channels)
    for frame in 0..<frames {
        let value = Float(sin(Double(frame) * step) * 0.5)
        for _ in 0..<channels {
            samples.append(value)
        }
    }
    return samples
}

private func writeMP3(_ samples: [Float], channels: Int, sampleRate: Double, bitrate: Bitrate) throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appending(path: "mp3sink-\(UUID().uuidString).mp3")
    let sink = try MP3Sink(url: url, bitrate: bitrate, sampleRate: sampleRate, channels: channels)
    let block = 4096 * channels
    var offset = 0
    while offset < samples.count {
        let end = min(offset + block, samples.count)
        try sink.write(Array(samples[offset..<end]))
        offset = end
    }
    try sink.finish()
    return url
}

private func fileSize(_ url: URL) throws -> Int {
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    return (attributes[.size] as? NSNumber)?.intValue ?? 0
}

private func measuredDuration(_ url: URL) async throws -> TimeInterval {
    try await AVURLAsset(url: url).load(.duration).seconds
}

@Test func stereoFileHasFrameSyncInfoFrameAndTenSeconds() async throws {
    let url = try writeMP3(
        sine(seconds: 10, sampleRate: 44_100, channels: 2),
        channels: 2, sampleRate: 44_100, bitrate: .k320
    )
    defer { try? FileManager.default.removeItem(at: url) }

    let data = try Data(contentsOf: url)
    #expect(data.count > 64)
    #expect(data[0] == 0xFF)
    #expect(data[1] & 0xE0 == 0xE0)

    let head = data.prefix(64)
    let hasInfoFrame = head.range(of: Data("Info".utf8)) != nil
        || head.range(of: Data("Xing".utf8)) != nil
    #expect(hasInfoFrame)

    let duration = try await measuredDuration(url)
    #expect(abs(duration - 10) < 0.15)

    let expected = 10.0 * 320_000 / 8
    #expect(abs(Double(try fileSize(url)) - expected) < expected * 0.10)
}

@Test func oneTwentyEightKilobitFileHasExpectedSize() async throws {
    let url = try writeMP3(
        sine(seconds: 10, sampleRate: 44_100, channels: 2),
        channels: 2, sampleRate: 44_100, bitrate: .k128
    )
    defer { try? FileManager.default.removeItem(at: url) }

    let duration = try await measuredDuration(url)
    #expect(abs(duration - 10) < 0.15)

    let expected = 10.0 * 128_000 / 8
    #expect(abs(Double(try fileSize(url)) - expected) < expected * 0.10)
}

@Test func monoFortyEightKilohertzIsThreeSeconds() async throws {
    let url = try writeMP3(
        sine(seconds: 3, sampleRate: 48_000, channels: 1),
        channels: 1, sampleRate: 48_000, bitrate: .k192
    )
    defer { try? FileManager.default.removeItem(at: url) }

    let data = try Data(contentsOf: url)
    #expect(data[0] == 0xFF)
    #expect(data[1] & 0xE0 == 0xE0)

    let duration = try await measuredDuration(url)
    #expect(abs(duration - 3) < 0.15)
}
