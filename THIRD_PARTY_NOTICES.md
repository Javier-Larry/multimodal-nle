# Third-party notices

This repository's own source is licensed under the MIT License (see `LICENSE`).
The following third-party material is included or fetched by the project.

## Bundled assets

- **Twemoji** stickers (a small 72×72 PNG subset under
  `packages/AppUI/Sources/AppUI/Resources/Stickers/`) — CC-BY 4.0,
  <https://creativecommons.org/licenses/by/4.0/>. Copyright 2020 Twitter, Inc.
  and other contributors; maintained fork: <https://github.com/jdecked/twemoji>.
  See the bundled `ATTRIBUTION.md` for details.

## Downloaded at run time (not redistributed in this repository)

- Python dependencies installed with `uv` from the lockfiles in
  `services/semantic/uv.lock` and `services/agent/uv.lock`; each package keeps
  its own license.
- Whisper small and Chinese-CLIP weights downloaded by the optional local
  semantic sidecar. Review their model cards and licenses before
  redistribution.
- DeepSeek API services are governed by DeepSeek's own terms; this project only
  sends requests with the user's key.

System frameworks (Swift, SwiftUI, AppKit, AVFoundation, Metal, Vision, SceneKit)
are supplied by macOS/Xcode and are not bundled here.
