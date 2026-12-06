Helium Neo 0.22.7.1 updates to Helium 0.22.7 (Chromium 158.0.8127.107), bringing upstream Widevine VMP support, native uBlock Origin selector handoff, a more compact profile menu, and Neo's macOS helper signing updates for Widevine.

Download **Helium-Neo-0.22.7.1-macOS-arm64-signed.dmg**, open it, and drag **Helium Neo** to Applications, replacing an existing copy. Requires an Apple Silicon Mac running macOS 13 or later. WebKit streaming tabs require macOS 14 or later. Installations of 0.19.4.1 or later with browser updates enabled receive this release automatically. Users of earlier betas must install it manually once.

**From upstream Helium 0.22.7**

- **Widevine VMP support:** enabled CDM host verification and macOS helper library-constraint entitlements so Widevine CDM can load with Verified Media Path support.
- **uBlock Origin improvements:** added native class and ID token handoff to uBlock Origin and updated bundled uBlock Origin to 1.77.4-4.
- **Compact profile menu:** tightened the profile menu layout.
- **Privacy & debloating:** disabled additional unused Google features and deprecated Web APIs (including Web Payment APIs).
- **Consolidated upstream layout:** migrated Helium-owned source files into `chromium/` and consolidated platform patches into the main repository.

**In Helium Neo**

- Rebased all Neo features, patches, and updater integration onto Helium 0.22.7's `chromium/` and consolidated platform patch layout.
- Updated macOS release packaging and signing to apply Widevine helper entitlements and library constraints alongside Neo's Developer ID signing and notarization.

The installer is Developer ID signed and Apple notarized. `SHA256SUMS` covers the final stapled installer. Release feeds and `update-manifest.json` accompany the download for update delivery and verification.

Neo is an independent fork of Helium. Report Neo issues to this repository; it is not an official imput release. Split layouts, WebKit streaming, image matching and the search overlay remain experimental.
