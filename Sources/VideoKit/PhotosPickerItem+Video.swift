import CoreTransferable
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

extension PhotosPickerItem {
    public var isVideo: Bool {
        supportedContentTypes.contains { $0.conforms(to: .movie) }
    }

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
