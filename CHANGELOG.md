# Changelog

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
