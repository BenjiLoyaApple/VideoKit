# VideoKit

Short silent videos for SwiftUI apps on iOS and macOS: let people pick a video, compress it for upload, take a poster frame, keep downloaded videos on disk, and play them in a loop-free autoplay view.

Built for promo and hero videos — the kind that play muted in a card or a carousel.

## What's inside

| Type | What it does |
| --- | --- |
| `VideoFile` | compress a picked video under a size limit, take its first frame as a poster, copy files from the file importer |
| `PhotosPickerItem.isVideo` / `loadVideo()` | tell a picked video from a photo and load it as a file |
| `VideoCache` | download remote videos once, keep them on disk (up to 150 MB), prefetch them ahead of time |
| `AutoplayVideo` | a muted, aspect-filled player that plays, pauses and reports when the video ends |
| `VideoError` | what went wrong while loading or compressing |

## Requirements

- iOS 26 / macOS 26
- Swift 6.2

## Installation

In Xcode: **File → Add Package Dependencies…** and paste `https://github.com/BenjiLoyaApple/VideoKit`.

Or in `Package.swift`:

```swift
.package(url: "https://github.com/BenjiLoyaApple/VideoKit", from: "0.1.0")
```

## 1. Let people pick a video

`PhotosPicker` can return photos and videos. Check which one was picked and load the video as a temporary file:

```swift
PhotosPicker(selection: $item, matching: .any(of: [.images, .videos])) {
    Label("Choose Media", systemImage: "photo.on.rectangle")
}
.onChange(of: item) { _, item in
    guard let item, item.isVideo else { return }
    Task {
        let source = try await item.loadVideo()
        // compress it, see step 2
    }
}
```

From the file importer (macOS), the URL is security-scoped. Copy it first:

```swift
.fileImporter(isPresented: $isImporting, allowedContentTypes: [.movie]) { result in
    guard case .success(let url) = result, VideoFile.isVideo(url) else { return }
    let source = try? VideoFile.temporaryCopy(of: url)
}
```

## 2. Compress it and take a poster

```swift
let video = try await VideoFile.compress(source, maxFileSize: 15_000_000)
let poster = try await VideoFile.poster(of: video)
try? FileManager.default.removeItem(at: source)
```

- `compress` makes two versions at once — HEVC at up to 1920×1080, and the original stream copied without re-encoding when the format allows — and keeps the smaller one.
- The sound is dropped by default. Pass `includesAudio: true` to keep it.
- If even the smaller version is over `maxFileSize`, it throws `VideoError.tooLarge`.
- `poster` returns the first frame as a `CGImage`. Save it next to the video and show it while the video loads.

Both files are temporary. Upload them (or wrap them in a `CKAsset`) and remove them afterwards.

## 3. Show it

```swift
ZStack {
    Image(posterName)
        .resizable()
        .scaledToFill()
    if let file {
        AutoplayVideo(url: file, isPlaying: isVisible) {
            showNextSlide()
        }
    }
}
.task {
    file = await VideoCache.file(for: videoURL)
}
```

- `AutoplayVideo` is muted, fills its frame and ignores touches.
- `isPlaying` plays or pauses it; `onFinish` is called when the video reaches its end.
- Give it another URL and it switches to that video in place.
- It stops when the view leaves the screen.

## 4. Keep videos on disk

`VideoCache.file(for:)` returns a local file for any video URL:

- A web URL is downloaded once into the Caches folder. The next call — and the next launch — returns that file at once.
- A file URL (a CloudKit asset, a bundled video) is returned as it is.
- If two views ask for the same video at the same time, it is downloaded once.
- The cache keeps up to 150 MB; the videos watched longest ago go first.
- It returns `nil` when the download fails.

**Prefetch** to have videos ready before the screen appears — for example while the splash screen loads the data:

```swift
let promos = try await loadPromotions()
VideoCache.prefetch(promos.compactMap(\.videoURL))
```

`prefetch` returns at once and downloads in the background, one video after another.

## Localization

Error messages are looked up in your app's `Localizable.xcstrings`. Add these keys to translate them:

- `Failed to load the selected video.`
- `The video is larger than %@.`

## License

MIT. See [LICENSE](LICENSE).
