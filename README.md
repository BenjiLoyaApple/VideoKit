# VideoKit

Short, silent videos for SwiftUI apps — the kind that play muted on a promo card, a banner or a hero carousel. VideoKit covers the whole path of such a video: from the moment an admin picks it on their phone to the moment it plays on a customer's screen. iOS 26 and macOS 26, no dependencies.

## Why you need it

Showing a video on a card looks simple, but every step has a trap:

- **Picked videos are huge.** A 15-second clip from an iPhone camera is 30–60 MB in 4K. Uploaded as is, it costs storage, and every customer downloads all of it.
- **The video loads slower than the screen.** Until the file arrives, the card is empty or black.
- **Without a cache, the same video downloads again** on every launch and every time the card appears.
- **`VideoPlayer` is the wrong tool for a background video.** It shows controls, plays sound, keeps the screen awake and doesn't tell you when the video ends — so a carousel can't move on to the next slide.

VideoKit solves each of these:

| Problem | What VideoKit does |
| --- | --- |
| Huge files | `VideoFile.compress` re-encodes to HEVC up to 1080p, drops the sound and checks a size limit |
| Empty card while loading | `VideoFile.poster` takes the first frame, so you show it as a picture until the video is ready |
| Repeated downloads | `VideoCache` downloads each video once and keeps it on disk |
| Video arrives late | `VideoCache.prefetch` starts downloading before the screen appears |
| Background playback | `AutoplayVideo` plays muted, fills its frame, lets touches through, pauses on demand and tells you when it ends |

## What's inside

| Type | Use it to |
| --- | --- |
| `PhotosPickerItem.isVideo`, `loadVideo()` | tell a picked video from a photo and get it as a file |
| `VideoFile.compress(_:maxFileSize:includesAudio:)` | make a picked video small enough to upload |
| `VideoFile.poster(of:)` | take the first frame as a picture |
| `VideoFile.temporaryCopy(of:)`, `isVideo(_:)` | handle files from the file importer |
| `VideoCache.file(for:)` | get a local file for a video URL, downloading it once |
| `VideoCache.prefetch(_:)` | start downloading videos ahead of time |
| `AutoplayVideo` | play a video in the background of a view |
| `VideoError` | what went wrong: the video couldn't be loaded, or it's too large |

## How it works

A video goes through two sides of your app.

**Admin side — adding a video:**

1. The admin picks a video in `PhotosPicker`. `loadVideo()` copies it to a temporary file.
2. `VideoFile.compress` makes it small: HEVC up to 1920×1080, no sound, under your size limit.
3. `VideoFile.poster` takes its first frame.
4. You upload both files — the video and the poster — to your backend (Firebase Storage, a `CKAsset`, your own server).

**Customer side — showing it:**

1. While the app starts, `VideoCache.prefetch` begins downloading the videos the first screen will show.
2. The card shows the poster at once, as a normal picture.
3. `VideoCache.file(for:)` returns the downloaded file — instantly if prefetch has already finished.
4. `AutoplayVideo` plays it on top of the poster. When it ends, you move to the next slide.

On the next launch the videos are already on disk, so nothing is downloaded again.

## Firebase, CloudKit or your own server

VideoKit doesn't depend on any backend. It works with video URLs, and both kinds work the same way in your code:

| Backend | What the app gets | What VideoKit does |
| --- | --- | --- |
| Firebase Storage, a CDN, your own server | a web URL (`https://…`) | `VideoCache` downloads it once and keeps the file on disk |
| CloudKit | a `CKAsset` already downloaded to the device (a file URL) | `VideoCache` returns the file as it is — nothing to download |

So the code that shows a video stays the same whichever backend you use: `VideoCache.file(for:)` → `AutoplayVideo`. Picking, compressing and taking a poster don't touch the backend at all — only the upload step (step 3) differs.

**With CloudKit**, keep the asset files between launches with [`CloudKitAssetCache` from ImageKit](https://github.com/BenjiLoyaApple/ImageKit#1-keep-asset-files-between-launches) (`fileExtension: "mp4"`). The asset's own `fileURL` is temporary and changes on every fetch.

## Installation

**Xcode:** File → Add Package Dependencies… → paste the URL below → add the `VideoKit` library to your app targets.

```
https://github.com/BenjiLoyaApple/VideoKit
```

**Package.swift:**

```swift
dependencies: [
    .package(url: "https://github.com/BenjiLoyaApple/VideoKit", from: "0.1.0")
]
```

Then `import VideoKit` in the files that use it.

## 1. Let the admin pick a video

`PhotosPicker` can return photos and videos together. `isVideo` tells which one was picked, and `loadVideo()` gives you the video as a temporary file you own:

```swift
@State private var item: PhotosPickerItem?

PhotosPicker(selection: $item, matching: .any(of: [.images, .videos])) {
    Label("Choose Photo or Video", systemImage: "photo.on.rectangle")
}
.onChange(of: item) { _, item in
    guard let item, item.isVideo else { return }
    Task {
        let source = try await item.loadVideo()
        await prepare(source)
    }
}
```

**On macOS with `fileImporter`**, the picked URL is security-scoped and may disappear. Copy it first:

```swift
.fileImporter(isPresented: $isImporting, allowedContentTypes: [.image, .movie]) { result in
    guard case .success(let url) = result, VideoFile.isVideo(url) else { return }
    Task {
        let source = try VideoFile.temporaryCopy(of: url)
        await prepare(source)
    }
}
```

## 2. Compress it and take a poster

```swift
func prepare(_ source: URL) async {
    defer { try? FileManager.default.removeItem(at: source) }
    do {
        let video = try await VideoFile.compress(source, maxFileSize: 15_000_000)
        let poster = try await VideoFile.poster(of: video)
        self.video = video
        self.poster = UIImage(cgImage: poster)
    } catch {
        self.error = error.localizedDescription
    }
}
```

What `compress` does:

- Makes two versions at the same time: HEVC at up to 1920×1080, and the original stream copied without re-encoding (when the format allows it). It keeps the smaller one and deletes the other.
- Drops the sound — background videos play muted, so sound is only extra size. Pass `includesAudio: true` to keep it.
- Keeps the video's orientation, so portrait clips stay portrait.
- Throws `VideoError.tooLarge` when even the smaller version is over `maxFileSize`. Its message states the limit in readable form: "The video is larger than 15 MB."

Both results are temporary files. Show the poster in your form right away, so the admin sees what they picked.

## 3. Save it

Upload the video and the poster with your backend, then remove the temporary files.

**Firebase Storage:**

```swift
let ref = storage.reference(withPath: "promos/\(id).mp4")
_ = try await ref.putFileAsync(from: video)
let videoURL = try await ref.downloadURL()
```

**CloudKit:**

```swift
record["video"] = CKAsset(fileURL: video)
record["poster"] = CKAsset(fileURL: posterFile)
try await database.save(record)
```

Keep the poster as an ordinary image field. Customers see it first, before the video loads.

## 4. Show it

Put the poster underneath and the video on top. Until the video file is ready, the customer sees the poster:

```swift
struct PromoCard: View {
    let promo: Promo
    @State private var file: URL?

    var body: some View {
        ZStack {
            AsyncImage(url: promo.posterURL) { image in
                image
                    .resizable()
                    .scaledToFill()
            } placeholder: {
                Color.secondary
            }
            if let file {
                AutoplayVideo(url: file)
            }
        }
        .task {
            file = await VideoCache.file(for: promo.videoURL)
        }
    }
}
```

`AutoplayVideo`:

- plays muted and fills its frame, cropping the edges like `scaledToFill()`;
- lets touches through, so taps reach your buttons and gestures underneath;
- doesn't keep the screen awake;
- stops when the view leaves the screen.

**In a carousel**, play only the visible slide and move on when its video ends:

```swift
AutoplayVideo(url: file, isPlaying: isCurrentSlide && !isPaused) {
    showNextSlide()
}
```

To decide how long a slide should stay, read the video's duration from the file:

```swift
let seconds = try await AVURLAsset(url: file).load(.duration).seconds
```

If you pass another URL to the same `AutoplayVideo`, it switches to that video in place.

## 5. Make it appear at once: cache and prefetch

`VideoCache.file(for:)` returns a local file for any video URL:

- **A web URL** (Firebase Storage, a CDN) is downloaded once into the app's Caches folder. The next call — and the next launch — returns that file immediately.
- **A file URL** (a CloudKit asset, a video in the app bundle) is already on the device, so it's returned as it is.
- If two cards ask for the same video at the same time, it's downloaded once and both get the file.
- It returns `nil` when the download fails — keep showing the poster.

The cache keeps up to 150 MB. When it's full, the videos watched longest ago are deleted first. The system may also clear the Caches folder when the device runs low on space; the video is then simply downloaded again.

**Prefetch** so the video is ready by the time the screen appears. Call it as soon as you know which videos the first screen will show — for example, right after loading the data during the splash screen:

```swift
let promos = try await loadPromotions()
VideoCache.prefetch(promos.compactMap(\.videoURL))
```

`prefetch` returns immediately and downloads in the background, one video after another, so it doesn't compete with the rest of your startup for bandwidth. When the card later calls `VideoCache.file(for:)`, it gets the finished file, or joins the download that's already running.

## Localization

Error messages are looked up in your app's `Localizable.xcstrings`. Add these keys to translate them:

- `Failed to load the selected video.`
- `The video is larger than %@.`

## License

MIT. See [LICENSE](LICENSE).
