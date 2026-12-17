Helium Neo 0.23.3.1 updates to Helium 0.23.3 and latest upstream main (Chromium 159.0.8154.107), bringing upstream Containers, UI contrast and color mixer improvements, Widevine DRM consent, Web Push, captive portal detection, and Neo's new Page Media sidebar.

Download **Helium-Neo-0.23.3.1-macOS-arm64-signed.dmg**, open it, and drag **Helium Neo** to Applications, replacing an existing copy. Requires an Apple Silicon Mac running macOS 13 or later. WebKit streaming tabs require macOS 14 or later. Installations of 0.19.4.1 or later with browser updates enabled receive this release automatically. Users of earlier betas must install it manually once.

**New in Helium Neo**

- **Page Media sidebar:** open the **Page Media** sidebar to scan the active page for images and videos (including higher-resolution variants discovered from `srcset` and page source), filter by media type, minimum dimensions, or search query, multi-select with `Shift` / `⌘` click, and batch-download assets with embedded context metadata.
- **Containers & Spaces coexistence:** separated upstream Containers' pin storage from Neo Spaces' Global Pin containers (automatically migrating existing Global Pin container assignments) so both features work cleanly together.
- **Frameless mode & Chromium 159.0.8154.107 updates:** updated Neo's Command Bar, frameless progress bar, and screenshot/image overlays for upstream's `ZenModeController` refactor and refreshed all Neo patches onto Helium 0.23.3 and Chromium 159.0.8154.107.

**From upstream Helium (0.23.1–0.23.3 + latest main)**

- Updated to **Chromium 159.0.8154.107**, **uBlock Origin 1.77.4-5** (with DNS lookup during uBlock uncloaking), and onboarding `202612141911`.
- **Containers:** enabled Containers by default with Profiles settings, rounded container icons in Settings and native menus, container-colored tab outlines, profile menu switching, **Open in Container** tab and link menus, keeping blank new tabs in their container, isolated per-container storage and fingerprint noise, container-aware pinned tabs and session restore, and per-container browsing-data clearing.
- **UI styling & contrast improvements:** moved Helium color overrides into dedicated mixers, restored high-contrast frame colors and selected tab outlines, fixed toggle and tab contrast, and consolidated Views, toast, status bubble, and WebUI styling overrides.
- **Widevine DRM consent:** prompts before installing and using Widevine, with dedicated DRM settings and page info controls.
- **Web Push & captive portal detection:** enabled Web Push by default (with Helium Services consent, keeping containers excluded) and added opt-in captive portal connectivity checks.
- **Privacy, frameless mode & cleanup:** disabled page preloading, moved Zen mode out of `BrowserView` (with drag-to-reveal chrome and RTL sidebar fixes), left audio `baseLatency` untouched when noise is off, switched bang engines to on-demand lookup, added Chrome Google speech voice listing, improved Japanese translations, and cleaned up additional unused WebUI and resources.

The installer is Developer ID signed and Apple notarized. `SHA256SUMS` covers the final stapled installer. Release feeds and `update-manifest.json` accompany the download for update delivery and verification.

Neo is an independent fork of Helium. Report Neo issues to this repository; it is not an official imput release. Split layouts, WebKit streaming, image matching and the search overlay remain experimental.
