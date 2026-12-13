import AVFoundation
import Testing
@testable import VideoKit

struct CompressionTests {
    @Test
    func compressedVideoFitsTheLimitAndHasNoSound() async throws {
        // Given
        let source = try await TestVideo.make(width: 640, height: 360)
        defer { try? FileManager.default.removeItem(at: source) }

        // When
        let video = try await VideoFile.compress(source, maxFileSize: 10_000_000)
        defer { try? FileManager.default.removeItem(at: video) }

        // Then
        let size = try #require(try video.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        #expect(size <= 10_000_000)
        #expect(try await AVURLAsset(url: video).loadTracks(withMediaType: .video).count == 1)
        #expect(try await AVURLAsset(url: video).loadTracks(withMediaType: .audio).isEmpty)
    }

    @Test
    func compressionReportsFinishedProgress() async throws {
        // Given
        let source = try await TestVideo.make(width: 640, height: 360)
        defer { try? FileManager.default.removeItem(at: source) }
        let recorder = ProgressRecorder()

        // When
        let video = try await VideoFile.compress(source, maxFileSize: 10_000_000) { value in
            recorder.values.append(value)
        }
        defer { try? FileManager.default.removeItem(at: video) }

        // Then
        let values = await recorder.values
        #expect(values.last == 1)
        #expect(values == values.sorted())
    }

    @Test
    func videoThatAlreadyFitsKeepsItsResolution() async throws {
        // Given
        let source = try await TestVideo.make(width: 2560, height: 1440)
        defer { try? FileManager.default.removeItem(at: source) }

        // When
        let video = try await VideoFile.compress(source, maxFileSize: 10_000_000, maxResolution: .uhd4K)
        defer { try? FileManager.default.removeItem(at: video) }

        // Then
        let track = try #require(try await AVURLAsset(url: video).loadTracks(withMediaType: .video).first)
        #expect(try await track.load(.naturalSize) == CGSize(width: 2560, height: 1440))
    }

    @Test
    func videoAboveTheResolutionIsScaledDown() async throws {
        // Given
        let source = try await TestVideo.make(width: 1920, height: 1080)
        defer { try? FileManager.default.removeItem(at: source) }

        // When
        let video = try await VideoFile.compress(source, maxFileSize: 10_000_000, maxResolution: .hd720)
        defer { try? FileManager.default.removeItem(at: video) }

        // Then
        let track = try #require(try await AVURLAsset(url: video).loadTracks(withMediaType: .video).first)
        let size = try await track.load(.naturalSize)
        #expect(max(size.width, size.height) <= 1280)
    }

    @Test
    func videoOverTheLimitIsReencodedToFit() async throws {
        // Given
        let source = try await TestVideo.make(width: 1280, height: 720, frames: 60, noise: true)
        defer { try? FileManager.default.removeItem(at: source) }
        let sourceSize = try #require(try source.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        let limit = 400_000
        let recorder = ProgressRecorder()

        // When
        let video = try await VideoFile.compress(source, maxFileSize: limit) { value in
            recorder.values.append(value)
        }
        defer { try? FileManager.default.removeItem(at: video) }

        // Then
        let size = try #require(try video.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        #expect(sourceSize > limit)
        #expect(size <= limit)
        #expect(try await AVURLAsset(url: video).load(.duration).seconds > 1.9)
        let values = await recorder.values
        #expect(values.last == 1)
        #expect(values.count > 2)
    }

    @Test
    func videoOverTheLimitThrowsTooLarge() async throws {
        // Given
        let source = try await TestVideo.make(width: 640, height: 360)
        defer { try? FileManager.default.removeItem(at: source) }

        // When
        let attempt = { try await VideoFile.compress(source, maxFileSize: 1) }

        // Then
        await #expect(throws: VideoError.self) { try await attempt() }
    }

    @Test
    func posterHasTheVideoSize() async throws {
        // Given
        let source = try await TestVideo.make(width: 640, height: 360)
        defer { try? FileManager.default.removeItem(at: source) }

        // When
        let poster = try await VideoFile.poster(of: source, at: CMTime(value: 1, timescale: 2))

        // Then
        #expect(poster.width == 640)
        #expect(poster.height == 360)
    }
}

@MainActor
private final class ProgressRecorder {
    var values: [Double] = []
}

private enum TestVideo {
    static func make(width: Int, height: Int, frames: Int = 30, noise: Bool = false) async throws -> URL {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height
        ])
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<frames {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(5))
            }
            let pool = try #require(adaptor.pixelBufferPool)
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            let pixels = try #require(buffer)
            CVPixelBufferLockBaseAddress(pixels, [])
            if noise {
                arc4random_buf(CVPixelBufferGetBaseAddress(pixels), CVPixelBufferGetDataSize(pixels))
            } else {
                memset(CVPixelBufferGetBaseAddress(pixels), Int32(frame * 8 % 256), CVPixelBufferGetDataSize(pixels))
            }
            CVPixelBufferUnlockBaseAddress(pixels, [])
            adaptor.append(pixels, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 30))
        }
        input.markAsFinished()
        await writer.finishWriting()
        return url
    }
}
