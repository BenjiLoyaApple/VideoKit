import CoreTransferable
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

extension PhotosPickerItem {
    /// Whether the picked item is a video.
    public var isVideo: Bool {
        supportedContentTypes.contains { $0.conforms(to: .movie) }
    }

    /// Copies the picked video to a file in the temporary folder.
    ///
    /// - Returns: The file. Delete it when you're done.
    /// - Throws: ``VideoError/loadFailed`` when the video can't be loaded.
    public func loadVideo() async throws -> URL {
        guard let movie = try await loadTransferable(type: PickedMovie.self) else {
            throw VideoError.loadFailed
        }
        return movie.url
    }
}

private nonisolated struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            PickedMovie(url: try VideoFile.temporaryCopy(of: received.file))
        }
    }
}
