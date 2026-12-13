import Foundation
import Testing
@testable import VideoKit

struct VideoFileTests {
    @Test(arguments: [("clip.mp4", true), ("clip.mov", true), ("clip.m4v", true), ("photo.jpg", false), ("notes", false)])
    func recognizesVideoFiles(name: String, isVideo: Bool) {
        // Given
        let url = URL(filePath: "/tmp/\(name)")

        // When
        let result = VideoFile.isVideo(url)

        // Then
        #expect(result == isVideo)
    }

    @Test
    func tooLargeErrorStatesTheLimit() {
        // Given
        let error = VideoError.tooLarge(maxFileSize: 15_000_000)

        // When
        let message = error.errorDescription

        // Then
        #expect(message?.contains(15_000_000.formatted(.byteCount(style: .file))) == true)
    }

    @Test
    func temporaryCopyKeepsTheContents() throws {
        // Given
        let source = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).mov")
        try Data("video".utf8).write(to: source)
        defer { try? FileManager.default.removeItem(at: source) }

        // When
        let copy = try VideoFile.temporaryCopy(of: source)
        defer { try? FileManager.default.removeItem(at: copy) }

        // Then
        #expect(copy != source)
        #expect(copy.pathExtension == "mov")
        #expect(try Data(contentsOf: copy) == Data("video".utf8))
    }
}
