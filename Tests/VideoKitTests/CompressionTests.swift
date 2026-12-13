import AVFoundation
import VideoToolbox
import Testing
@testable import VideoKit

@Suite(.serialized, .timeLimit(.minutes(1)))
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
        #expect(values == values.sorted())
    }

    @Test
    func soundIsKeptWhenReencoded() async throws {
        // Given
        let video = try await TestVideo.make(width: 1280, height: 720, frames: 60, noise: true)
        defer { try? FileManager.default.removeItem(at: video) }
        let source = try await TestVideo.addingSound(to: video)
        defer { try? FileManager.default.removeItem(at: source) }

        // When
        let output = try await VideoFile.compress(source, maxFileSize: 400_000)
        defer { try? FileManager.default.removeItem(at: output) }

        // Then
        let asset = AVURLAsset(url: output)
        #expect(try await asset.loadTracks(withMediaType: .audio).count == 1)
        #expect(try await asset.load(.duration).seconds > 1.9)
        #expect(try #require(try output.resourceValues(forKeys: [.fileSizeKey]).fileSize) <= 400_000)
    }

    @Test
    func portraitVideoStaysPortrait() async throws {
        // Given
        let source = try await TestVideo.make(width: 1280, height: 720, frames: 60, noise: true, transform: CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 720, ty: 0))
        defer { try? FileManager.default.removeItem(at: source) }

        // When
        let output = try await VideoFile.compress(source, maxFileSize: 400_000)
        defer { try? FileManager.default.removeItem(at: output) }

        // Then
        let track = try #require(try await AVURLAsset(url: output).loadTracks(withMediaType: .video).first)
        let size = try await track.load(.naturalSize).applying(try await track.load(.preferredTransform))
        #expect(abs(size.width) < abs(size.height))
    }

    @Test
    func hdrVideoIsConvertedToStandardColors() async throws {
        // Given
        let source = try await TestVideo.make(width: 1280, height: 720, frames: 60, noise: true, hdr: true)
        defer { try? FileManager.default.removeItem(at: source) }
        let sourceColors = try await colorPrimaries(of: source)

        // When
        let output = try await VideoFile.compress(source, maxFileSize: 400_000)
        defer { try? FileManager.default.removeItem(at: output) }

        // Then
        let colors = try await colorPrimaries(of: output)
        #expect(sourceColors.transfer == kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG as String)
        #expect(colors.primaries == kCMFormatDescriptionColorPrimaries_ITU_R_709_2 as String)
        #expect(colors.transfer == kCMFormatDescriptionTransferFunction_ITU_R_709_2 as String)
    }

    @Test
    func highFrameRateIsLimitedTo30() async throws {
        // Given
        let source = try await TestVideo.make(width: 1280, height: 720, frames: 120, fps: 60, noise: true)
        defer { try? FileManager.default.removeItem(at: source) }

        // When
        let output = try await VideoFile.compress(source, maxFileSize: 400_000)
        defer { try? FileManager.default.removeItem(at: output) }

        // Then
        let track = try #require(try await AVURLAsset(url: output).loadTracks(withMediaType: .video).first)
        #expect(try await track.load(.nominalFrameRate) <= 30.5)
        #expect(try await AVURLAsset(url: output).load(.duration).seconds > 1.9)
    }

    @Test
    func videoTooLongForTheLimitThrowsTooLong() async throws {
        // Given
        let source = try await TestVideo.make(width: 640, height: 360, frames: 60, noise: true)
        defer { try? FileManager.default.removeItem(at: source) }

        // When
        let attempt = { try await VideoFile.compress(source, maxFileSize: 20_000) }

        // Then
        await #expect(throws: VideoError.tooLong(maxFileSize: 20_000)) { try await attempt() }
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
    static func make(
        width: Int,
        height: Int,
        frames: Int = 30,
        fps: Int32 = 30,
        noise: Bool = false,
        transform: CGAffineTransform = .identity,
        hdr: Bool = false
    ) async throws -> URL {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        var settings: [String: Any] = [
            AVVideoCodecKey: hdr ? AVVideoCodecType.hevc : AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height
        ]
        if hdr {
            settings[AVVideoColorPropertiesKey] = [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_2100_HLG,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020
            ]
            settings[AVVideoCompressionPropertiesKey] = [AVVideoProfileLevelKey: kVTProfileLevel_HEVC_Main10_AutoLevel]
        }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.transform = transform
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: hdr ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height
        ])
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<frames {
            while !input.isReadyForMoreMediaData {
                if writer.status == .failed { throw try #require(writer.error) }
                try await Task.sleep(for: .milliseconds(5))
            }
            let pool = try #require(adaptor.pixelBufferPool)
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            let pixels = try #require(buffer)
            CVPixelBufferLockBaseAddress(pixels, [])
            let planes = max(CVPixelBufferGetPlaneCount(pixels), 1)
            for plane in 0..<planes {
                let isPlanar = CVPixelBufferIsPlanar(pixels)
                let base = isPlanar ? CVPixelBufferGetBaseAddressOfPlane(pixels, plane) : CVPixelBufferGetBaseAddress(pixels)
                let length = isPlanar
                    ? CVPixelBufferGetBytesPerRowOfPlane(pixels, plane) * CVPixelBufferGetHeightOfPlane(pixels, plane)
                    : CVPixelBufferGetDataSize(pixels)
                if noise {
                    arc4random_buf(base, length)
                } else {
                    memset(base, Int32(frame * 8 % 256), length)
                }
            }
            CVPixelBufferUnlockBaseAddress(pixels, [])
            adaptor.append(pixels, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: fps))
        }
        input.markAsFinished()
        await writer.finishWriting()
        return url
    }

    static func addingSound(to video: URL) async throws -> URL {
        let audio = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: audio) }
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1))
        do {
            let file = try AVAudioFile(forWriting: audio, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1
            ])
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 88_200))
            buffer.frameLength = 88_200
            let samples = try #require(buffer.floatChannelData?[0])
            for index in 0..<88_200 {
                samples[index] = sin(Float(index) * 2 * .pi * 440 / 44_100) * 0.5
            }
            try file.write(from: buffer)
        }

        let videoAsset = AVURLAsset(url: video)
        let audioAsset = AVURLAsset(url: audio)
        let range = CMTimeRange(start: .zero, duration: try await videoAsset.load(.duration))
        let composition = AVMutableComposition()
        let videoTrack = try #require(try await videoAsset.loadTracks(withMediaType: .video).first)
        try composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)?
            .insertTimeRange(range, of: videoTrack, at: .zero)
        let audioTrack = try #require(try await audioAsset.loadTracks(withMediaType: .audio).first)
        try composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)?
            .insertTimeRange(range, of: audioTrack, at: .zero)
        let session = try #require(AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough))
        let output = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).mov")
        try await session.export(to: output, as: .mov)
        return output
    }
}

private func colorPrimaries(of video: URL) async throws -> (primaries: String?, transfer: String?) {
    let track = try #require(try await AVURLAsset(url: video).loadTracks(withMediaType: .video).first)
    let description = try #require(try await track.load(.formatDescriptions).first)
    return (
        CMFormatDescriptionGetExtension(description, extensionKey: kCMFormatDescriptionExtension_ColorPrimaries) as? String,
        CMFormatDescriptionGetExtension(description, extensionKey: kCMFormatDescriptionExtension_TransferFunction) as? String
    )
}
