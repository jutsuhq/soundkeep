import AVFoundation
import Foundation
import Testing
@testable import SoundCore

struct TaggingTests {
    private static let fakeAudio = Data([0xFF, 0xFB, 0x90, 0x00]) + Data(count: 4000)

    @Test func id3TagHasHeaderAndSize() throws {
        let data = ID3.tag(Tags(title: "Hello", artist: "Artist", album: "Album"), artwork: nil)

        #expect(String(decoding: data.prefix(3), as: UTF8.self) == "ID3")
        #expect(data[3] == 3)
        #expect(data[4] == 0)
        #expect(Self.tagSize(data) == data.count - 10)
        #expect(data.range(of: "Hello".data(using: .utf16LittleEndian)!) != nil)
    }

    @Test func id3WriteTwiceKeepsSingleTag() throws {
        let url = Self.tempURL("mp3")
        try Self.fakeAudio.write(to: url)

        try ID3.write(Tags(title: "First"), artwork: nil, to: url)
        try ID3.write(Tags(title: "Second"), artwork: nil, to: url)

        let result = try Data(contentsOf: url)
        #expect(result.prefix(3) == Data("ID3".utf8))
        #expect(result.range(of: Data("ID3".utf8), options: [], in: 1..<result.count) == nil)

        let audioStart = 10 + Self.tagSize(result)
        #expect(result.subdata(in: audioStart..<result.count) == Self.fakeAudio)
        #expect(result.range(of: "Second".data(using: .utf16LittleEndian)!) != nil)
        #expect(result.range(of: "First".data(using: .utf16LittleEndian)!) == nil)
    }

    @Test func id3TagEmbedsArtwork() {
        let artwork = Data(repeating: 0xAB, count: 5000)
        let data = ID3.tag(Tags(title: "Title"), artwork: artwork)

        #expect(data.range(of: artwork) != nil)
        #expect(data.range(of: Data("image/jpeg".utf8)) != nil)
    }

    @Test func m4aMetadataAndDuration() async throws {
        let url = try Self.makeM4A()
        defer { try? FileManager.default.removeItem(at: url) }

        try await Tagging.write(
            Tags(title: "Title", artist: "Artist", album: "Album"),
            artwork: nil,
            to: url,
            format: .m4a
        )

        let asset = AVURLAsset(url: url)
        let metadata = try await asset.load(.metadata)
        #expect(try await Self.value(.commonIdentifierTitle, in: metadata) == "Title")
        #expect(try await Self.value(.commonIdentifierArtist, in: metadata) == "Artist")
        #expect(try await Self.value(.commonIdentifierAlbumName, in: metadata) == "Album")

        let duration = try await asset.load(.duration)
        #expect(abs(duration.seconds - 2) < 0.2)
    }

    @Test func wavBytesUnchanged() async throws {
        let url = Self.tempURL("wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let bytes = Data(repeating: 0x2A, count: 100)
        try bytes.write(to: url)

        try await Tagging.write(Tags(title: "Title"), artwork: nil, to: url, format: .wav)

        #expect(try Data(contentsOf: url) == bytes)
    }

    private static func tagSize(_ data: Data) -> Int {
        (Int(data[6] & 0x7F) << 21)
            | (Int(data[7] & 0x7F) << 14)
            | (Int(data[8] & 0x7F) << 7)
            | Int(data[9] & 0x7F)
    }

    private static func value(_ identifier: AVMetadataIdentifier, in metadata: [AVMetadataItem]) async throws -> String? {
        guard let item = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: identifier).first else {
            return nil
        }
        return try await item.load(.stringValue)
    }

    private static func tempURL(_ ext: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString).\(ext)")
    }

    private static func makeM4A() throws -> URL {
        let url = tempURL("m4a")
        let file = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 44100,
            AVNumberOfChannelsKey: 2
        ])
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100 * 2)!
        buffer.frameLength = buffer.frameCapacity
        for channel in 0..<Int(buffer.format.channelCount) {
            memset(buffer.floatChannelData![channel], 0, Int(buffer.frameLength) * MemoryLayout<Float>.size)
        }
        try file.write(from: buffer)
        return url
    }
}
