import Foundation

public enum TrackSort: String, Codable, CaseIterable, Sendable {
    case newest, oldest, name, length, size, manual
}

public enum TrackFilter: Hashable, Sendable {
    case all
    case format(AudioFormat)
}

extension LibraryIndex {
    /// Filtered, then searched, then sorted.
    public func tracks(_ filter: TrackFilter, sort: TrackSort, query: String) -> [Track] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = tracks.filter { track in
            switch filter {
            case .all: true
            case .format(let format): track.format == format
            }
        }
        let matched = needle.isEmpty ? filtered : filtered.filter { matches($0, needle) }
        switch sort {
        case .manual:
            return matched
        case .newest:
            return matched.sorted { $0.createdAt > $1.createdAt }
        case .oldest:
            return matched.sorted { $0.createdAt < $1.createdAt }
        case .name:
            return matched.sorted {
                $0.tags.title.localizedStandardCompare($1.tags.title) == .orderedAscending
            }
        case .length:
            return matched.sorted { $0.duration > $1.duration }
        case .size:
            return matched.sorted { $0.size > $1.size }
        }
    }

    /// Playlists whose name matches, or that contain a track whose title matches.
    public func playlists(matching query: String) -> [Playlist] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return playlists }
        let titles = Dictionary(tracks.map { ($0.id, $0.tags.title) }, uniquingKeysWith: { first, _ in first })
        return playlists.filter { playlist in
            playlist.name.localizedStandardContains(needle)
                || playlist.trackIDs.contains { titles[$0]?.localizedStandardContains(needle) == true }
        }
    }

    public func track(_ id: UUID) -> Track? {
        tracks.first { $0.id == id }
    }

    public var totalSize: Int64 {
        tracks.reduce(0) { $0 + $1.size }
    }

    @discardableResult
    public mutating func remove(_ ids: Set<UUID>) -> [Track] {
        let removed = tracks.filter { ids.contains($0.id) }
        tracks.removeAll { ids.contains($0.id) }
        for i in playlists.indices {
            playlists[i].trackIDs.removeAll { ids.contains($0) }
        }
        return removed
    }

    private func matches(_ track: Track, _ needle: String) -> Bool {
        track.tags.title.localizedStandardContains(needle)
            || track.tags.artist.localizedStandardContains(needle)
            || track.tags.album.localizedStandardContains(needle)
    }
}

public enum FileNaming {
    /// Safe base name for a file on disk.
    public static func sanitized(_ name: String) -> String {
        var cleaned = String.UnicodeScalarView()
        for scalar in name.unicodeScalars {
            if scalar == "/" || scalar == ":" || scalar == "\\" || CharacterSet.controlCharacters.contains(scalar) {
                cleaned.append(" ")
            } else {
                cleaned.append(scalar)
            }
        }
        var result = String(cleaned).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        while result.hasPrefix(".") { result.removeFirst() }
        if result.count > 120 {
            result = String(result.prefix(120)).trimmingCharacters(in: .whitespaces)
        }
        return result.isEmpty ? "Sound" : result
    }

    /// "Base.ext", then "Base 2.ext", "Base 3.ext"… for the first name not taken.
    public static func unique(_ base: String, ext: String, taken: Set<String>) -> String {
        let lowercased = Set(taken.map { $0.lowercased() })
        func candidate(_ number: Int) -> String {
            number == 1 ? "\(base).\(ext)" : "\(base) \(number).\(ext)"
        }
        var number = 1
        while lowercased.contains(candidate(number).lowercased()) {
            number += 1
        }
        return candidate(number)
    }

    /// Display title for a source file name, without its extension.
    public static func title(fromSourceName name: String) -> String {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return name }
        return String(name[..<dot])
    }
}
