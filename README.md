# VideoKit

[![Tests](https://github.com/BenjiLoyaApple/VideoKit/actions/workflows/tests.yml/badge.svg)](https://github.com/BenjiLoyaApple/VideoKit/actions/workflows/tests.yml)

Videos in SwiftUI made simple, on iOS and macOS. Play a video from any URL in one line — VideoKit downloads it once, keeps it on disk and plays it inline. When people add their own videos, it compresses them for upload and takes a cover picture.

Use it for any short clips in your app: product and promo videos, feeds and stories, onboarding, animated backgrounds, banners, video attachments. iOS 26 and macOS 26, no dependencies, works with any backend.

<img src="Assets/videos.gif" width="700" alt="Three videos playing inline: a looping product video, a cached travel story and a background">

## Quick start

```swift
import VideoKit

AutoplayVideo(url: videoURL, loops: true)
    .frame(height: 240)
```

That's all. The video downloads once, plays muted in a loop and fills the frame. Next time — on this screen or after a relaunch — it starts at once from disk.

Show something while it downloads:

```swift
AutoplayVideo(url: videoURL, loops: true) {
    Color.black
}
```

## Why you need it

Showing a video inside a screen looks simple, but every step has a trap:

- **Videos load slower than the screen.** Streaming a video each time it appears costs traffic and shows a black frame first.
- **Without a cache, the same video downloads again** on every launch and every time the view appears.
- **`VideoPlayer` is made for watching, not for decorating a screen.** It shows controls, doesn't fill the frame, keeps the screen awake and doesn't tell you when the video ends.
- **Videos people pick are huge.** A 15-second iPhone clip in 4K is 30–60 MB. Uploaded as is, it costs storage, and everyone who watches it downloads all of it.

VideoKit solves each of these:

| Problem | What VideoKit does |
| --- | --- |
| Slow first frame, repeated downloads | `VideoCache` downloads each video once, keeps it on disk and can prefetch it ahead of time |
| Inline playback | `AutoplayVideo` takes any URL, downloads it through the cache and plays by itself, fills or fits its frame, loops if you want, lets touches through and tells you when it ends |
| Empty view while loading | `AutoplayVideo` shows your placeholder until the first frame; `VideoFile.poster` makes a cover picture for it |
| Huge uploads | `VideoFile.compress` keeps a video that already fits, otherwise re-encodes it to HEVC sized to fit your limit, whatever its length |

## What's inside

| Type | Use it to |
| --- | --- |
| `AutoplayVideo` | play a video from any URL inline: muted or with sound, fill or fit, once or in a loop, with a placeholder |
| `VideoCache` | get a local file for a video URL, downloading it once; prefetch videos ahead of time |
| `VideoFile` | compress a video for upload, take a poster frame, handle files from the file importer |
| `PhotosPickerItem.isVideo`, `loadVideo()` | tell a picked video from a photo and get it as a file |
| `VideoError` | what went wrong: the video couldn't be loaded or downloaded, or it's too long or too large for the limit |

You can use any part on its own: only the player, only the cache, or only compression.

## Installation

**Xcode:** File → Add Package Dependencies… → paste the URL below → add the `VideoKit` library to your app targets.

```
https://github.com/BenjiLoyaApple/VideoKit
```

**Package.swift:**

```swift
dependencies: [
    .package(url: "https://github.com/BenjiLoyaApple/VideoKit", from: "0.6.2")
]
```

Then `import VideoKit` in the files that use it.

## Playing videos

### `AutoplayVideo`

```swift
AutoplayVideo(
    url: videoURL,
    isPlaying: true,
    loops: false,
    isMuted: true,
    contentMode: .fill,
    onFinish: { /* the video reached its end */ },
    onReady: { seconds in /* the video is ready; it lasts this long */ }
) {
    // optional placeholder
}
```

| Parameter | Default | What it does |
| --- | --- | --- |
| `url` | — | a web URL (downloaded once through `VideoCache`) or a local file |
| `isPlaying` | `true` | `false` pauses the video |
| `loops` | `false` | `true` plays it again and again without a gap |
| `isMuted` | `true` | `false` plays the sound |
| `contentMode` | `.fill` | `.fill` covers the frame and crops the edges; `.fit` shows the whole video with bars |
| `onFinish` | nothing | called when the video ends; never called when `loops` is `true` |
| `onReady` | nothing | called once the video is on disk and ready to play, with its duration in seconds |
| `placeholder` | nothing | shown while the video downloads and until its first frame, and while autoplay is off |

What it does on its own, so you don't have to:

- lets touches through, so taps reach your buttons and gestures underneath;
- doesn't keep the screen awake;
- stops when the view leaves the screen;
- pauses when the app goes to the background and resumes when it comes back;
- switches to another video in place when you pass a new `url`;
- follows the iOS setting **Accessibility → Motion → Auto-Play Video Previews**: while it's off, the view shows only the placeholder and `onFinish` isn't called. `AutoplayVideo.isAutoplayEnabled` tells you the current value. On macOS there's no such setting and videos always play.

`AutoplayVideo` has no controls. For a video people watch with play, seek and full screen buttons, use Apple's `VideoPlayer` — and still give it the file from `VideoCache`, so it plays from disk:

```swift
let file = try await VideoCache.file(for: videoURL)
VideoPlayer(player: AVPlayer(url: file))
```

### Examples

**Animated background**

```swift
AutoplayVideo(url: videoURL, loops: true)
    .ignoresSafeArea()
```

**A clip with sound, shown whole**

```swift
AutoplayVideo(url: videoURL, isMuted: false, contentMode: .fit)
```

With `.fit` the video may not cover the whole view. The placeholder stays visible around it, so a poster shows in the bars; use `Color.black` for classic black bars.

On iPhone, sound follows the Ring/Silent switch: in silent mode the video plays without sound. To play sound even then — for a video people start on purpose — set the audio session once before playing:

```swift
try AVAudioSession.sharedInstance().setCategory(.playback)
```

**A poster while the video loads**

```swift
AutoplayVideo(url: videoURL, loops: true) {
    AsyncImage(url: posterURL) { image in
        image
            .resizable()
            .scaledToFill()
    } placeholder: {
        Color.secondary
    }
}
```

**A carousel** that plays only the visible slide, keeps it as long as its video lasts and moves on when the video ends:

```swift
AutoplayVideo(
    url: videoURL,
    isPlaying: isCurrentSlide,
    onFinish: showNextSlide,
    onReady: { seconds in slideDuration = seconds }
)
```

When autoplay is off, the video doesn't play and `onReady` isn't called, so keep your usual slide time for that case — `AutoplayVideo.isAutoplayEnabled` tells you which one applies.

**A feed** of video cells. Every `AutoplayVideo` has its own player, and the device decodes only a few videos at once. Play only the cell people are looking at:

```swift
ScrollView {
    LazyVStack {
        ForEach(posts) { post in
            AutoplayVideo(url: post.videoURL, isPlaying: post.id == visibleID, loops: true)
                .frame(height: 400)
        }
    }
    .scrollTargetLayout()
}
.scrollPosition(id: $visibleID)
```

## Caching and prefetching

### `VideoCache.file(for:)`

`AutoplayVideo` calls it for you. Call it yourself when you need the file — for another player, to read the duration, to share it:

```swift
do {
    let file = try await VideoCache.file(for: videoURL)
} catch {
    print(error.localizedDescription)
}
```

It returns a local file for any video URL:

- **A web URL** (Firebase Storage, a CDN, your server) is downloaded once into the app's Caches folder. The next call — and the next launch — returns that file immediately.
- **A file URL** (a CloudKit asset, a video in the app bundle) is already on the device, so it's returned as it is.
- If several views ask for the same video at the same time, it's downloaded once and all of them get the file.
- Only a successful response is kept. If the server answers with an error (404 for a deleted file, 403 for an expired link), nothing is saved and it throws `VideoError.downloadFailed(statusCode:)` with the server's status code; without a connection it throws the `URLError`. The next call tries again.
- The file keeps the extension from the URL (`.mp4`, `.mov`, `.m4v`), so the player recognizes its format.

### `VideoCache.prefetch(_:)`

Starts downloading before the screen appears, so the video is ready when it's needed. Call it as soon as you know which videos are coming — for example right after loading a feed, or during the splash screen:

```swift
let items = try await loadFeed()
VideoCache.prefetch(items.compactMap(\.videoURL))
```

It returns immediately and downloads in the background, one video after another, so it doesn't compete with the rest of your app for bandwidth. A later `file(for:)` gets the finished file, or joins the download that's already running.

### Size

The cache keeps up to 150 MB. When it's full, the videos watched longest ago are deleted first. Change the limit once at launch if your app needs more or less:

```swift
VideoCache.sizeLimit = 500_000_000
```

The system may also clear the Caches folder when the device runs low on space; the video is then simply downloaded again.

To clear the cache yourself — on sign-out, or from a "Clear cache" button:

```swift
VideoCache.removeAll()
```

### Links that change

Each video is cached by its full URL. Some services sign their links, so the same video gets a new URL every time (S3 and CloudFront signed URLs, links with a fresh token). Tell `VideoCache` which part identifies the video, once at launch:

```swift
VideoCache.cacheKey = { url in
    url.absoluteString.components(separatedBy: "?")[0]
}
```

Now `…/promo.mp4?token=a` and `…/promo.mp4?token=b` share one file and download once.

### Your own `URLSession`

Videos download through `URLSession.shared`. Pass your own session once at launch to add headers such as an auth token, or to change timeouts:

```swift
let configuration = URLSessionConfiguration.default
configuration.httpAdditionalHeaders = ["Authorization": "Bearer \(token)"]
VideoCache.session = URLSession(configuration: configuration)
```

## Adding videos people pick

When people add their own videos — an admin uploading a promo, a user posting a clip — make them small before uploading.

### 1. Pick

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

### 2. Compress and take a poster

```swift
func prepare(_ source: URL) async {
    defer { try? FileManager.default.removeItem(at: source) }
    do {
        let video = try await VideoFile.compress(source, maxFileSize: 15_000_000) { value in
            progress = value
        }
        let poster = try await VideoFile.poster(of: video)
        self.video = video
        self.poster = UIImage(cgImage: poster)
    } catch {
        self.error = error.localizedDescription
    }
}
```

```swift
ProgressView(value: progress)
```

`compress(_:maxFileSize:maxResolution:includesAudio:onProgress:)`:

- If the video already fits `maxFileSize` and `maxResolution`, it's copied as it is, without re-encoding: fast, and the quality stays.
- Otherwise it's re-encoded to HEVC with a bitrate worked out from `maxFileSize` and the video's length, so a 2-minute clip fits as well as a 10-second one. When the bitrate gets low, the picture is made smaller too (down to 640 px on the long side), so it stays sharp instead of blocky.
- A short video doesn't fill the whole limit: the bitrate stops at what looks good for the resolution (6 Mbit/s for 1080p).
- `maxResolution` is `.hd1080` by default. Use `.uhd4K` to keep 4K, or `.hd720` for small previews.
- Keeps the sound. For videos that always play muted, pass `includesAudio: false` — the file gets smaller.
- Keeps the video's orientation, so portrait clips stay portrait.
- When it re-encodes, HDR video (what iPhone records by default) becomes standard colors, so it looks the same on every screen and in every player. A video copied as it is keeps its HDR, which Apple devices play correctly.
- When it re-encodes, the frame rate is limited to 30 fps: 60 fps and slow-motion clips don't spend the limit on frames nobody needs.
- Reports progress from 0 to 1 on the main actor, ending with 1. It only moves forward.
- Throws `VideoError.tooLong` when the video is too long for the limit to give it a watchable bitrate (about 150 kbit/s): "The video is too long to fit in 15 MB." In the rare case that even a second, smaller attempt doesn't fit, it throws `VideoError.tooLarge`.

`poster(of:at:)` takes the first frame by default. If the video starts with a fade from black, take a later one:

```swift
let poster = try await VideoFile.poster(of: video, at: CMTime(seconds: 0.5, preferredTimescale: 600))
```

Both results are temporary files: show the poster right away, upload both, then remove them.

### 3. Upload

VideoKit doesn't depend on any backend. Upload the two files with yours.

**Firebase Storage**

```swift
let ref = storage.reference(withPath: "videos/\(id).mp4")
_ = try await ref.putFileAsync(from: video)
let videoURL = try await ref.downloadURL()
```

**CloudKit**

```swift
record["video"] = CKAsset(fileURL: video)
record["poster"] = CKAsset(fileURL: posterFile)
try await database.save(record)
```

With CloudKit, keep the asset files between launches with [`CloudKitAssetCache` from CloudKitImages](https://github.com/BenjiLoyaApple/CloudKitImages#1-keep-asset-files-between-launches) (`fileExtension: "mp4"`): an asset's own `fileURL` is temporary and changes on every fetch. Then pass that file to `AutoplayVideo` — file URLs play as they are, without a download.

## Localization

Error messages come translated into English, Russian and Arabic. For other languages, add the keys to your app's `Localizable.xcstrings`:

- `Failed to load the selected video.`
- `The video couldn't be downloaded.`
- `The video is larger than %@.`

## Changes

See [CHANGELOG.md](CHANGELOG.md) and [Releases](https://github.com/BenjiLoyaApple/VideoKit/releases).

## License

MIT. See [LICENSE](LICENSE).
