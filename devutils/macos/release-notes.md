Helium Neo 0.22.6.1 updates to Helium 0.22.6 and Chromium 158.0.8127.107, and adds Spaces, automatic tab archival, drag-to-split, and broad stability fixes across Neo features.

Download **Helium-Neo-0.22.6.1-macOS-arm64-signed.dmg**, open it, and drag **Helium Neo** to Applications, replacing an existing copy. Requires an Apple Silicon Mac running macOS 13 or later. WebKit streaming tabs require macOS 14 or later. Installations of 0.19.4.1 or later with browser updates enabled receive this release automatically. Users of earlier betas must install it manually once.

**New in Neo**

- **Spaces:** added Spaces workspaces with Global Pins, custom switcher icons and accents, macOS shortcuts, swipe/audio/group polish, collapsed Space right-click, reusable session containers, per-tab container overrides, and cleaner new-tab opener handling in empty Spaces.
- **Automatic tab archival & URL bar switch-to-tab:** added automatic archival for inactive tabs and fixed URL bar switch-to-tab matching across tabs and Spaces.
- **Command+Shift drag-to-split:** drag a tab in the tab bar while holding Command+Shift to drop it directly into a split view, plus fixes for split resize persistence, handle safety, modifier drops, and pinned splits.
- **Helium Neo onboarding:** updated the setup screen branding and design for Helium Neo.
- **Stability, security, and bug fixes:** resolved issues across Spaces, containers, auto-archive, splits, macOS WebKit domain allowlists and URL handling, overlay teardown safety, page monitor, tab preview, find-image, archive-page, screenshot documentation/quick-save, update feeds, and Neo team signing configuration.

**From upstream Helium**

- Helium 0.22.6, updated to Chromium 158.0.8127.107.
- **Container tabs (behind flag):** imported container tabs support with persistence, pinned-tab container retention, and `--container` / `--temporary-container` CLI flags.
- **Component server & CRLSet:** switched to Helium's own component server and compact CRLSet storage.
- **UI, shortcuts & performance:** added a frameless mode toggle and dynamic keyboard layout option in shortcuts, tab-icon spinner when address bar progress is hidden, more vibrant toned theme colors, faster canvas readback noising, and Send Tab to Self support with custom sync backends.
- Updated bundled uBlock Origin to 1.77.2 and applied services changes on the first reload.

The installer is Developer ID signed and Apple notarized. `SHA256SUMS` covers the final stapled installer. Release feeds and `update-manifest.json` accompany the download for update delivery and verification.

Neo is an independent fork of Helium. Report Neo issues to this repository; it is not an official imput release. Split layouts, WebKit streaming, image matching and the search overlay remain experimental.
