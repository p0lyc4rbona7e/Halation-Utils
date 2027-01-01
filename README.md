# Halation Utils

One menu-bar app for Dynamic Notch and Dynamic Dock on macOS 26. Click the halo to toggle either module or open Settings. Both can be off at the same time.

## Install

1. Open **Halation Utils.dmg** and drag **Halation Utils** to **Applications**.
2. Open the app from Applications. Choose the features you want in General.
3. For Dock previews, use the two Allow buttons. If macOS requests a restart, reopen Halation Utils from Applications.

The local DMG is built for the Mac that created it. It uses an ad hoc signature by default. A copy downloaded from the internet may be blocked by Gatekeeper. Public distribution requires a Developer ID signature and notarization for a smooth first launch.

## Features and permissions

- **Dynamic Notch** includes playback, the file shelf, timers, layout and color settings. Optional integrations can request access to music apps, folders, screen audio, Focus or Calendar. Clipboard history is optional and held in memory.
- **Dynamic Dock** uses Accessibility to find icons and activate windows. Screen Recording supplies window thumbnails. Images are requested on hover and held in memory. Turn off other Spaces in Dock settings to limit previews to visible windows.
- Optional **Edge refraction** samples the display region directly behind the panel at the thumbnail refresh interval, excluding Halation itself. Only the narrow lens edge is retained in memory while the panel is open. Disable this setting to keep native glass without background sampling. Reduce Transparency uses a solid background instead.
- Dock settings show sample cards until you hover over a real Dock icon. The preview mirrors the same cards in memory. Adjust size, hover delay, titles, placeholder animation and refresh interval there.
- Full-screen Spaces use macOS tile window IDs when available to exclude auxiliary surfaces without merging same-sized windows in Split View.
- Window previews adapt to window shape and scroll when the strip is too wide. A moving color field marks a window that macOS identifies without supplying an image. Reduce Motion freezes the effect. WindowServer metadata lets the app show a card even when a window is absent from Accessibility and ScreenCaptureKit. The optional SkyLight lookup checks Space membership without moving windows.
- The Notch overlay uses an optional private SkyLight interface with an AppKit fallback. Future OS versions may change its behavior.

## Build

Install the Swift toolchain and macOS 26 SDK from Xcode or Command Line Tools. Run `./build.sh` for the app or `./package.sh` for the disk image. Both write to `build/`. Set SIGN_IDENTITY to select a signing identity. Packaging does not notarize or upload artifacts.

## Remove

Turn off Open at Login, quit from the halo menu, then move Halation Utils to the Trash. Permissions can be removed in System Settings under Privacy & Security.

Run `./test.sh` for sizing and Space matching checks. In a desktop session, `build/layout-tests --live` compares other-Space window IDs to the Dock card model without taking screenshots. It prints aggregate counts only.
