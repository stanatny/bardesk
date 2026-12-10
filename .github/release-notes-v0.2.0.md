## What's new in v0.2.0

- **Nine configurable widgets:** Clock, CPU, Memory, Network, Storage, GPU, Battery, Thermals & Power, and Power History. The combined thermal widget includes temperature zones, fan speed and live power; the dedicated power chart shows a 30-second trend. Sampling follows the enabled widgets.
- **Custom layouts and canvases:** four presets, a persistent Custom mode, widget toggles, ordering, column spans, grid dimensions and per-display scaling. Disabled widgets stay available to add back, including after saving an empty layout. Custom window sizes, docking, offsets, dragging and resizing are remembered per display.
- **Separate Dynamic and Still wallpaper galleries:** four animated scenes—Flowing Aurora, Cosmic Nebula, Solar Corona and Ocean Glow—with a drifting galaxy, planet and comet, and swimming whale and fish. Still wallpapers include 12 bundled themes, solid color and your own image; local video can loop independently.
- **Auto-switch in both wallpaper menus:** sequential or shuffle rotation, wallpaper subsets, fixed or custom intervals, and wake-based switching. Dynamic and Still settings are independent. Picking a fixed wallpaper pauses rotation; re-enabling it restores the saved settings. Still-image crossfades are adjustable from 0 to 10 seconds.
- **English and Simplified Chinese:** immediate language switching, shorter menus, focused layout settings, and a standalone About window with version, build and developer information. Developed by Stan Shan.
- **Silent stable-release updates:** background checks, a menu-bar indicator, verified downloads and replacement with rollback on failure. No system notifications.
- **Menu positioning:** Options opens beneath the menu-bar icon, with a click-position fallback for relocated icons.

The README now includes current screenshots of both skins, the four dynamic scenes, Custom layouts and wallpaper settings.

## Download and install

Requires an **Apple Silicon Mac running macOS 14 or later**.

Download `bardesk-0.2.0-macOS-arm64.dmg`, open it and drag `bardesk.app` into **Applications**. The ZIP contains the same application.

bardesk uses ad-hoc signing and is not notarized. If macOS blocks first launch, try opening the app once, then allow it through **System Settings → Privacy & Security → Open Anyway**.

Install v0.2.0 manually when upgrading from v0.1.x, which did not include the updater. Existing Alpha installations can use **Check for update** once this stable release is available. The updater only offers stable releases. You can also install the DMG or ZIP manually.

Download the matching checksum file and verify the DMG with:

```sh
shasum -a 256 -c bardesk-0.2.0-macOS-arm64.dmg.sha256
```

## Validation notes

Extended 10-minute performance/sleep testing and target M4 Max battery/sensor verification remain pending. Sensor availability varies by Mac; unavailable readings display `—`.
