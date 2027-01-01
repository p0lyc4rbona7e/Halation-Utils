# Halation Utils

Control music from the notch and switch windows from the Dock. Halation Utils lives in the menu bar, where you can turn either feature on or off.

**[Download for Apple silicon ↓](https://github.com/p0lyc4rbona7e/Halation-Utils/releases/latest/download/Halation-Utils-arm64.dmg)** · macOS 26 or later · [Release notes](https://github.com/p0lyc4rbona7e/Halation-Utils/releases/latest)

## Dynamic Notch

![Expanded notch with sample album art, playback controls, a waveform and a five-minute timer](dynamic-notch.png)

Hover over the notch to change tracks, start a timer, or pick up files from the shelf. Choose Classic, Compact, Mini, or Side by Side. You can also pin files, collect screenshots, and match the controls to the album artwork.

## Dynamic Dock

![Dock preview showing a landscape thumbnail and a full-screen window placeholder on a curved glass panel](dynamic-dock.png)

Hover over a Dock icon and click a thumbnail to bring that window forward. The strip adapts to the shape and number of windows. When macOS identifies a window on another Space but cannot supply an image, Halation shows a colored placeholder.

In **Settings → Dynamic Dock**, try different sizes, hover delays, and refresh rates in the live preview. You can hide titles, turn off placeholder motion, or enable edge refraction. Both pictures above use sample content.

## Install

1. [Download the DMG](https://github.com/p0lyc4rbona7e/Halation-Utils/releases/latest/download/Halation-Utils-arm64.dmg), open it, and drag **Halation Utils** to **Applications**.
2. Eject the disk image and open **Halation Utils** from Applications.
3. Click the halo in the menu bar and choose **Settings → General**. Enable the modules you want. If you use Dynamic Dock, grant the two permissions below and reopen the app if prompted.

> **First launch**  
> This build is ad hoc signed and has not been notarized by Apple. macOS may block the first launch. Only proceed if you trust the download. See [Apple’s guide to opening apps safely](https://support.apple.com/en-us/102445).

## Permissions and privacy

| Permission | What it enables |
| --- | --- |
| Accessibility | Detects the Dock icon under the pointer and brings the selected window forward. |
| Screen & System Audio Recording | Supplies thumbnails on hover. Optional edge refraction samples the region behind the panel. Halation processes the preview images in memory. |
| Optional Notch permissions | Features such as playback controls, calendar events, folder monitoring, Focus, and audio-reactive artwork may request additional access. |

If Halation is missing from a permission list, open **System Settings → Privacy & Security**, choose the permission, and use **+** to add the app from Applications. The optional clipboard history keeps up to ten items in memory and can include sensitive content.

## Build and test

Use the Swift toolchain and the macOS 26 SDK from Xcode or Command Line Tools.

```sh
./test.sh
./build.sh
./package.sh
```

The scripts build for the current Mac’s architecture. Look in `build/` for the app and disk image. Set `SIGN_IDENTITY` to choose a signing identity. Packaging does not notarize or upload the app.

For a live check of window detection, run `build/layout-tests --live` after the tests. It reports window counts without taking screenshots. Halation uses optional private SkyLight interfaces for Space membership and notch placement. These can change with macOS updates.

## Uninstall

Turn off **Open at Login**, quit from the halo menu, and move Halation Utils to the Trash. You can remove its permissions in **System Settings → Privacy & Security**.
