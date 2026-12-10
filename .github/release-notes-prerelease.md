## What's new

- Separate Dynamic and Still wallpaper galleries, with independent sequential/shuffle rotation and per-display settings.
- Four dynamic wallpapers: flowing aurora, drifting galaxy, solar corona with a planet and comet, and deep ocean with an articulated swimming whale and fish.
- Adjustable static-wallpaper transitions from 0 to 10 seconds, including instant switching. Crossfades preserve brightness, and rapid selections retain the latest requested image.
- A dedicated Custom widget layout editor that keeps disabled widgets available to add back, supports ordering and grid sizing, and saves empty layouts.
- Shorter menus, instant English/Simplified Chinese switching, a standalone About window credited to Stan Shan, and package icon validation.

## Install

Download the **macOS arm64 DMG**, open it, and drag `bardesk.app` into Applications. Requires an Apple Silicon Mac running macOS 14 or later.

The application uses ad-hoc signing. On first launch, allow it in **System Settings → Privacy & Security → Open Anyway** if macOS blocks it.

Alpha releases are installed manually. The in-app updater only offers stable releases.

Verify the download with the matching `.sha256` file:

```sh
shasum -a 256 -c bardesk-0.2.0-alpha.3-macOS-arm64.dmg.sha256
```

## Alpha testing

Extended performance/sleep testing and M4 Max battery/SMC verification remain pending. Please report any display, layout, wallpaper, or hardware-reading issues.
