Helium Neo 0.23.4.1 updates to Helium 0.23.4 (Chromium 159.0.8154.112), adds HLS stream merging to Page Media, populates editable URLs when arrowing through Command Bar suggestions, and fixes auto-refresh on tabs with `beforeunload` listeners.

Download **Helium-Neo-0.23.4.1-macOS-arm64-signed.dmg**, open it, and drag **Helium Neo** to Applications, replacing an existing copy. Requires an Apple Silicon Mac running macOS 13 or later. WebKit streaming tabs require macOS 14 or later. Installations of 0.19.4.1 or later with browser updates enabled receive this release automatically. Users of earlier betas must install it manually once.

**New in Helium Neo**

- **Page Media HLS stream merging:** detects unencrypted HLS playlists (`.m3u8`) from network loads, page scripts, and resource timing, stops individual `.ts` / `.m4s` segment chunks from flooding the sidebar (collapsing orphan `.ts` segments into a single stream when no playlist is observed), downloads segments using the tab's session and container context, and concatenates them directly in C++ into a unified `.ts` (or fMP4 `.mp4`) file with a Helium context metadata sidecar.
- **Optional FFmpeg MP4 rewrapping:** when `ffmpeg` is installed on the system (including Homebrew/MacPorts paths on macOS), the Page Media sidebar offers lossless `-c copy` rewrapping to `.mp4` (including merging separate master-playlist video and audio renditions) via a footer toggle and card context menu, falling back cleanly to direct `.ts` concatenation if `ffmpeg` is absent or fails.
- **Command Bar URL editing on keyboard selection:** pressing Up/Down (or `Ctrl+N`/`Ctrl+P`) onto a suggested URL, open tab, archived tab, or search suggestion in the Command Bar overlay now populates the input field with the suggestion's editable URL/text (cursor at the end) so you can trim a specific article URL back to a category or base URL directly.
- **Pinned-tab & auto-refresh fixes:** removed the overly broad `NeedToFireBeforeUnload()` skip that silently blocked auto-refresh on sites and iframes with non-blocking `beforeunload` listeners (auto-refresh now pauses only if a `beforeunload` prompt is actually cancelled, resuming on navigation/reload or re-selecting an interval), and restored container storage partition config for pinned tabs in `PinnedTabCodec::ReadPinnedTabs` so container-pinned tabs keep their saved pane settings across restarts.

**From upstream Helium (0.23.4)**

- Updated to **Chromium 159.0.8154.112** and refreshed upstream patches (including removing an unused Safe Browsing `GetExperimentStatus` call across all platforms).

The installer is Developer ID signed and Apple notarized. `SHA256SUMS` covers the final stapled installer. Release feeds and `update-manifest.json` accompany the download for update delivery and verification.

Neo is an independent fork of Helium. Report Neo issues to this repository; it is not an official imput release. Split layouts, WebKit streaming, image matching and the search overlay remain experimental.
