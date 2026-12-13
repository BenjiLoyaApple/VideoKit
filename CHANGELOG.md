# Changelog

## 0.6.2

- Documentation for the whole public API: Quick Help in Xcode and DocC.
- README: HDR conversion and the 30 fps limit apply when a video is re-encoded; a video copied as it is keeps them.

## 0.6.1

- Re-encoded portrait videos are stored upright, so players that ignore the rotation flag show them correctly too.
- HDR videos, which iPhone records by default, are converted to standard colors when re-encoded.
- Re-encoded videos are limited to 30 fps.
- The encoder gets a hard data rate cap, so videos with a lot of detail no longer overshoot the limit.
- `VideoError.tooLong` with its own message when a video is too long for the limit.
- Compression progress only moves forward, even when a second attempt is needed.
- If the encoder fails, compression throws instead of waiting forever.
- Samples are copied with the async `AVAssetReader` and `AVAssetWriter` API instead of a polling loop.
- Tests for videos with sound, portrait, HDR and 60 fps; README: playing videos in a feed.

## 0.6.0

- `VideoFile.compress` fits a video of any length into `maxFileSize`: the bitrate is worked out from the limit and the duration, and the picture gets smaller when the bitrate is low. Before, a long video simply failed with `tooLarge`.
- A video larger than the limit is no longer copied first just to find out it doesn't fit, so compression starts right away and its progress moves from the start.
- `.hd720` now encodes to HEVC too.
- `VideoCache.cacheKey` lets links that change (signed URLs, fresh tokens) share one cached file.
- `VideoCache.removeAll()` clears the cache.
- `VideoError.downloadFailed(statusCode:)` carries the server's status code, so you can tell a deleted file (404) from an expired link (403).

## 0.5.0

- `AutoplayVideo(onReady:)` tells you when the video is ready to play and how long it lasts — no separate download to read the duration.
- `VideoFile.compress(maxResolution:)` picks the size: `.hd720`, `.hd1080` (default) or `.uhd4K`. A video above that size is always re-encoded.
- After turning **Auto-Play Video Previews** back on, the video starts without reopening the screen.
- README: how the placeholder shows around a `.fit` video, and how to play sound in silent mode.

## 0.4.0

- `AutoplayVideo(url:)` takes a web URL and downloads it through `VideoCache` itself — one line, no `.task` or state.
- `AutoplayVideo { placeholder }` shows a view while the video downloads, until its first frame, and while autoplay is off.
- `VideoCache.file(for:)` throws instead of returning `nil`: `VideoError.downloadFailed` for an error response, `URLError` without a connection.
- `VideoCache.session` sets the `URLSession` for downloads, for example to add an auth header.
- `VideoFile.compress` keeps a video that already fits as it is and re-encodes only when needed: faster, with no second export running alongside.
- Error messages come translated into English, Russian and Arabic.

## 0.3.0

- `AutoplayVideo(isMuted:)`: play with sound when you need it. Videos stay muted by default.
- `AutoplayVideo(contentMode:)`: `.fill` crops to the view, `.fit` shows the whole frame.
- `VideoFile.compress` keeps the sound by default; pass `includesAudio: false` to drop it.
- `VideoCache.sizeLimit` sets how much disk space cached videos may take.
- Quick start in the README.

## 0.2.0

- `AutoplayVideo(loops:)` plays a video in a seamless loop.
- Playback pauses while the app is in the background and resumes when it comes back.
- Videos don't autoplay when the person turned off **Auto-Play Video Previews** in Settings. Check `AutoplayVideo.isAutoplayEnabled` to adjust your own timing.
- The player doesn't take taps, so buttons and gestures on top keep working.
- `VideoFile.compress(onProgress:)` reports progress; two exports run in parallel and the smaller file wins.
- `VideoCache` saves only successful downloads and keeps the file extension from the URL.
- Tests.

## 0.1.0

- `AutoplayVideo` plays a local file inline, without controls.
- `VideoCache` downloads a video once and keeps it on disk; `prefetch` prepares videos ahead of time.
- `VideoFile.compress` shrinks a picked video to fit an upload limit, `VideoFile.poster` takes a cover picture.
- Loading videos people pick with `PhotosPicker`.
