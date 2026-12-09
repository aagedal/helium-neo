Helium Neo 0.23.0.1 updates to Helium 0.23.0 (Chromium 159.0.8154.58) with upstream UI compositing improvements, and fixes pinned tab login redirects, `Command + L` navigation, and quick return to pinned URLs.

Download **Helium-Neo-0.23.0.1-macOS-arm64-signed.dmg**, open it, and drag **Helium Neo** to Applications, replacing an existing copy. Requires an Apple Silicon Mac running macOS 13 or later. WebKit streaming tabs require macOS 14 or later. Installations of 0.19.4.1 or later with browser updates enabled receive this release automatically. Users of earlier betas must install it manually once.

**New in Helium Neo**

- **Pinned tab `Command + L` navigation:** pressing `Command + L` (in the address bar or Command Bar) now navigates a pinned tab in-place instead of forcing cross-origin URLs into a new tab (`Alt + Enter` and `Command + T` still open a new tab).
- **In-tab login & SSO redirects for pinned tabs:** multi-step authentication redirects, same-site auth subdomains, and OAuth/OIDC/SAML login flows stay inside the pinned tab instead of opening the logged-in destination in a new tab. Normal external links clicked on the pinned site still open in a new tab.
- **Quick return to pinned URL:** double-click a pinned tab (vertical or horizontal tab strip) to return to its pinned URL, or trigger **Return to Pinned URL** / **Use Current URL as Pinned URL** from the Command Bar, the macOS **Tab** menu, or a custom shortcut in **Settings → Shortcuts**.
- **Chromium 159 compatibility:** rebased all Neo patches onto Chromium 159.0.8154.58 (`TabHandle` tab strip/menu APIs, `TabSearch` proxy changes, and `ShouldActivateWindowForContextMenuCommand` handling).

**From upstream Helium 0.23.0**

- Updated to **Chromium 159.0.8154.58**.
- **Compositing & rendering performance:** cheaper rounded-frame compositing (corner-only masking, corner-aware occluder, scrollbar merging) and analytical mask-filter progress bar glow.
- **Tab reliability fixes:** skip protected tabs when hibernating others, stop MRU tab cycling when tabs change, and fix closing tabs to the left of focused groups.
- **Privacy & debloating:** disabled `depot_tools` telemetry and additional unused Google features and dead Web APIs.

The installer is Developer ID signed and Apple notarized. `SHA256SUMS` covers the final stapled installer. Release feeds and `update-manifest.json` accompany the download for update delivery and verification.

Neo is an independent fork of Helium. Report Neo issues to this repository; it is not an official imput release. Split layouts, WebKit streaming, image matching and the search overlay remain experimental.
