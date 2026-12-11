# DockPreview

Window previews for the macOS Dock. Hover an app's Dock icon to see thumbnails of its open
windows, then click one to bring that window forward. A native Apple silicon replacement for
the preview part of HyperDock, with no window management.

![DockPreview icon](Resources/AppIcon-preview.png)

## Features

- Thumbnails of every window of the hovered app, including minimized ones and windows on other Spaces
- Previews wrap into several rows instead of running across the whole screen
- Hover a thumbnail to peek at the real window at full size; nothing is activated until you click
- Close a window from its thumbnail
- Optional live thumbnails that refresh about once a second
- Drag a file onto a Dock icon, pause over a thumbnail, and that window comes forward for the drop
- Settings for preview size, number of rows, hover delay, and launch at login

## Requirements

- macOS 14 or later, Apple silicon
- Accessibility permission, to see which Dock icon is hovered and to raise windows
- Screen Recording permission, to capture the window thumbnails

DockPreview makes no network connections.

## Reporting a problem

Turn on **Diagnostic logging** in Settings, reproduce the problem, then press **Copy Log** and
paste the result into your issue. The log holds app names, window counts and pointer positions,
no window titles or contents, and it never leaves your Mac unless you paste it somewhere.

## Install

Download the DMG from the [Releases](../../releases) page, drag DockPreview to Applications and
open it. It lives in the menu bar and asks for the two permissions on first launch.

## Build from source

Needs Xcode (or the Swift toolchain) and a code-signing certificate.

```bash
./build.sh --install
```

This builds `build/DockPreview.app`, signs it and copies it to `/Applications`. Set
`CODESIGN_IDENTITY` to your own certificate; a stable identity keeps the permission grants
across rebuilds.

`Scripts/release.sh` builds the Developer ID signed, notarized DMG.

## Notes

DockPreview uses a few private macOS calls (window IDs for accessibility elements, bringing a
single window to the front, Space membership). They can break with a macOS update, and they
rule out the Mac App Store.

## License

MIT, see [LICENSE](LICENSE).
