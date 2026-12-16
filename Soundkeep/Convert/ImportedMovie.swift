import CoreTransferable
import Foundation
import UniformTypeIdentifiers

/// A movie from PhotosPicker, copied into tmp/Import/<uuid>/ so it outlives the picker's temporary file.
struct ImportedMovie: Transferable {
    nonisolated let url: URL

    nonisolated static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let folder = ConversionQueue.importFolder()
            let target = folder.appending(path: received.file.lastPathComponent, directoryHint: .notDirectory)
            try FileManager.default.copyItem(at: received.file, to: target)
            return ImportedMovie(url: target)
        }
    }
}
