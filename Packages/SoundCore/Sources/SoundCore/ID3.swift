import Foundation

enum ID3 {
    private static let chunkSize = 1 << 20

    static func tag(_ tags: Tags, artwork: Data?) -> Data {
        var frames = Data()
        frames.append(textFrame("TIT2", tags.title))
        frames.append(textFrame("TPE1", tags.artist))
        frames.append(textFrame("TALB", tags.album))
        if let artwork, !artwork.isEmpty {
            frames.append(artworkFrame(artwork))
        }

        var body = frames
        body.append(Data(count: 1024))

        var data = Data("ID3".utf8)
        data.append(contentsOf: [3, 0, 0])
        data.append(contentsOf: syncsafeBytes(UInt32(body.count)))
        data.append(body)
        return data
    }

    static func write(_ tags: Tags, artwork: Data?, to url: URL) throws {
        let input = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }

        var offset: UInt64 = 0
        let head = try input.read(upToCount: 10) ?? Data()
        if head.count >= 10, head.prefix(3) == Data("ID3".utf8) {
            offset = 10 + UInt64(syncsafeValue(head[6..<10]))
            if head[5] & 0x10 != 0 {
                offset += 10
            }
        }

        let temp = url.deletingLastPathComponent()
            .appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString).tmp")
        guard FileManager.default.createFile(atPath: temp.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }

        let output = try FileHandle(forWritingTo: temp)
        do {
            try output.write(contentsOf: tag(tags, artwork: artwork))
            try input.seek(toOffset: offset)
            while let chunk = try input.read(upToCount: chunkSize), !chunk.isEmpty {
                try output.write(contentsOf: chunk)
            }
            try output.close()
        } catch {
            try? output.close()
            try? FileManager.default.removeItem(at: temp)
            throw error
        }
        try input.close()

        _ = try FileManager.default.replaceItemAt(url, withItemAt: temp)
    }

    private static func textFrame(_ identifier: String, _ value: String) -> Data {
        guard !value.isEmpty else { return Data() }
        var payload = Data([1, 0xFF, 0xFE])
        payload.append(value.data(using: .utf16LittleEndian) ?? Data())
        return frame(identifier, payload)
    }

    private static func artworkFrame(_ artwork: Data) -> Data {
        var payload = Data([0])
        payload.append(Data("image/jpeg".utf8))
        payload.append(0)
        payload.append(3)
        payload.append(0)
        payload.append(artwork)
        return frame("APIC", payload)
    }

    private static func frame(_ identifier: String, _ payload: Data) -> Data {
        var data = Data(identifier.utf8)
        data.append(contentsOf: [
            UInt8(payload.count >> 24 & 0xFF),
            UInt8(payload.count >> 16 & 0xFF),
            UInt8(payload.count >> 8 & 0xFF),
            UInt8(payload.count & 0xFF)
        ])
        data.append(contentsOf: [0, 0])
        data.append(payload)
        return data
    }

    private static func syncsafeBytes(_ value: UInt32) -> [UInt8] {
        [
            UInt8(value >> 21 & 0x7F),
            UInt8(value >> 14 & 0x7F),
            UInt8(value >> 7 & 0x7F),
            UInt8(value & 0x7F)
        ]
    }

    private static func syncsafeValue(_ bytes: Data) -> UInt32 {
        var value: UInt32 = 0
        for byte in bytes {
            value = value << 7 | UInt32(byte & 0x7F)
        }
        return value
    }
}
