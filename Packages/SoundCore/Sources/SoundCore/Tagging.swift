import AVFoundation

public enum Tagging {
    public static func write(_ tags: Tags, artwork: Data?, to url: URL, format: AudioFormat) async throws {
        switch format {
        case .mp3:
            try ID3.write(tags, artwork: artwork, to: url)
        case .m4a, .m4r:
            try await writeM4A(tags, artwork: artwork, to: url)
        case .wav, .aiff:
            break
        }
    }

    private static func writeM4A(_ tags: Tags, artwork: Data?, to url: URL) async throws {
        let asset = AVURLAsset(url: url)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
            throw CocoaError(.featureUnsupported)
        }
        session.metadata = metadataItems(tags, artwork: artwork)

        let temp = url.deletingLastPathComponent()
            .appendingPathComponent(".\(UUID().uuidString).m4a")
        do {
            try await session.export(to: temp, as: .m4a)
            _ = try FileManager.default.replaceItemAt(url, withItemAt: temp)
        } catch {
            try? FileManager.default.removeItem(at: temp)
            throw error
        }
    }

    static func metadataItems(_ tags: Tags, artwork: Data?) -> [AVMetadataItem] {
        var items: [AVMetadataItem] = []

        func text(_ identifier: AVMetadataIdentifier, _ value: String) {
            guard !value.isEmpty else { return }
            let item = AVMutableMetadataItem()
            item.identifier = identifier
            item.value = value as NSString
            item.extendedLanguageTag = "und"
            items.append(item)
        }

        text(.commonIdentifierTitle, tags.title)
        text(.commonIdentifierArtist, tags.artist)
        text(.commonIdentifierAlbumName, tags.album)

        if let artwork, !artwork.isEmpty {
            let item = AVMutableMetadataItem()
            item.identifier = .commonIdentifierArtwork
            item.value = artwork as NSData
            item.dataType = kCMMetadataBaseDataType_JPEG as String
            item.extendedLanguageTag = "und"
            items.append(item)
        }

        return items
    }
}
