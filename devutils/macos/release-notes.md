Helium Neo 0.23.4.2 (Helium 0.23.4 / Chromium 159.0.8154.112) adds live HLS stream recording with Stop & Save controls, recording indicators, video-frame thumbnails for `.m3u8` / `.ts` streams, clearer video labeling, and one-click video downloading from direct `.m3u8` downloads.

Download **Helium-Neo-0.23.4.2-macOS-arm64-signed.dmg**, open it, and drag **Helium Neo** to Applications, replacing an existing copy. Requires an Apple Silicon Mac running macOS 13 or later. WebKit streaming tabs require macOS 14 or later. Installations of 0.19.4.1 or later with browser updates enabled receive this release automatically. Users of earlier betas must install it manually once.

**New in Helium Neo**

- **Live HLS stream recording & Stop controls:** detects ongoing live sliding-window HLS playlists (`.m3u8` without `#EXT-X-ENDLIST`), continuously polls and captures new segments until you click **Stop & Save**, and merges/remuxes captured video cleanly into `.mp4` (via system FFmpeg) or `.ts` with a Helium context sidecar. VOD HLS downloads also include a **Stop** button to cancel cleanly.
- **Recording indicators across the browser:** active recordings and HLS downloads are owned at the window level so they continue safely across tab switches and sidebar close/reopen. A pulsing red recording indicator, elapsed duration, segment count, and **Stop & Save** button appear in the Page Media sidebar footer, directly on active media cards (`● REC` badge and persistent Stop button), and in a compact floating bottom-right overlay whenever the sidebar is closed.
- **Video-frame thumbnails & clearer `.m3u8` presentation:** automatically probes `.m3u8` playlists to detect live vs. on-demand status, resolution, and duration, collapses duplicate child variant playlists under their master playlist, extracts scaled first-frame PNG thumbnails from the first segment when system FFmpeg is installed, and replaces cryptic `HLS` / `manifest.m3u8`-only labels with clear **`● LIVE` / `VIDEO`** badges, readable subtitles, and **`Video (HLS)`** / **`Video (TS)`** filter chips.
- **Direct `.m3u8` download action:** downloading a `.m3u8` playlist directly in the browser now labels it as `Video stream (HLS)` in the download overlay and offers a one-click button to download or record the video stream.

The installer is Developer ID signed and Apple notarized. `SHA256SUMS` covers the final stapled installer. Release feeds and `update-manifest.json` accompany the download for update delivery and verification.

Neo is an independent fork of Helium. Report Neo issues to this repository; it is not an official imput release. Split layouts, WebKit streaming, image matching and the search overlay remain experimental.
