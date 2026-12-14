# bardesk

**English | [简体中文](README.zh-CN.md)**

An always-on-top system dashboard for your Mac. Put it on an ultra-wide strip monitor or a regular display, choose a skin and wallpaper, and show or hide it with one shortcut.

**Stable v0.2.1** · [Download DMG](https://github.com/stanatny/bardesk/releases/download/v0.2.1/bardesk-0.2.1-macOS-arm64.dmg) · [Download ZIP](https://github.com/stanatny/bardesk/releases/download/v0.2.1/bardesk-0.2.1-macOS-arm64.zip) · [Release notes](https://github.com/stanatny/bardesk/releases/tag/v0.2.1)

[Preview v0.2.2-alpha.3](https://github.com/stanatny/bardesk/releases/tag/v0.2.2-alpha.3) includes 20 still wallpapers and live previews for all 10 dynamic scenes.

Requires an **Apple Silicon Mac with macOS 14 or later**. Developed by **Stan Shan**.

Screenshots below show the native app with sample metrics.

![Dial Desk on a 1920×480 strip display, with sample metrics](docs/assets/cpu-optical-20261211/after-seven.png)

## Stable highlights

- **Two skins.** Dial Desk uses analog gauges and a smooth three-hand clock. Dot Matrix uses LED bars, grids and a dot-matrix clock with a 24-hour ruler. Both show the same metrics.
- **Eight widgets.** Clock, CPU, Memory, Network, Storage, GPU, Battery, and Thermals & Power. Thermals & Power combines temperature zones, fan speed, live power, thermal pressure and a 30-second trend in one widget. It defaults to one column; saved two-column settings remain supported. Only enabled widgets are sampled.
- **Custom layouts.** Start with a preset or choose Custom, then toggle widgets, change their order and column spans, and set the grid and scale. Disabled widgets stay in the editor so you can add them back.
- **Four dynamic wallpapers.** Flowing Aurora, Cosmic Nebula, Solar Corona and Ocean Glow, including a drifting galaxy, a planet and comet, and a swimming whale with fish. Still wallpapers have a separate gallery of 12 bundled themes, solid color and your own image. Local video playback is also supported.
- **Independent auto-switching.** Dynamic and Still remember separate selections and rotation settings per display. Choose sequential or shuffle order, a subset of bundled wallpapers, and an interval. Still images have an adjustable 0–10 second crossfade.
- **Display and window controls.** Pick a display, cover it or use a custom canvas, dock to any of nine positions, and unlock the window to drag or resize it. Keep on Top and the global `⌥ Esc` shortcut control visibility.
- **English and 简体中文.** Switch immediately from Language. A dedicated About window shows the app version, build and developer.
- **Silent updates.** Eligible new releases appear as a menu-bar indicator, without system notifications. Downloads are verified before replacement, with rollback if installation fails.

![Dot Matrix on a strip display with all eight widgets and sample metrics](docs/assets/compact-components-20261211/matrix-eight.png)

## Layouts and widgets

Four presets cover common arrangements: **Lite (4)**, **Classic (5)**, **Developer (6)** and **Wide 4×2 Full**. Custom mode keeps the current arrangement as a starting point. You can disable every widget to leave just the wallpaper, and the empty layout is preserved after restart.

The layout adapts to the display's aspect ratio. Regular displays use a large clock header above the widget grid; ultra-wide displays use a strip layout. Each display remembers its own widgets, order, spans, scale, skin, wallpaper and canvas geometry.

Portrait displays use a narrow grid and keep the main readings within each cell:

![Native portrait layout, sample metrics on a 720×1040 canvas](docs/assets/cpu-optical-20261211/after-portrait.png)

Sensor availability depends on the Mac. Battery is hidden automatically on desktops unless explicitly enabled; unavailable readings appear as `—`. The network widget shows connection status and, when the driver provides byte counters, live upload and download rates.

## Wallpapers in stable

Choose **Background → Dynamic wallpapers** or **Still wallpapers**. Skin and wallpaper are independent choices.

![The four dynamic wallpaper scenes](docs/assets/readme/wallpaper-scenes.png)

**Auto-switch** is the first item in each wallpaper menu, separated from fixed wallpaper choices. It rotates bundled wallpapers within that type, never between Dynamic and Still. Choose 15 / 30 / 60 minutes, every wake, or a custom interval from 10 seconds to 24 hours; first use defaults to 15 minutes.

Selecting a fixed wallpaper pauses that type's rotation. Turning Auto-switch back on restores its saved interval, order and selection. **Motion & Auto-switch…** opens the galleries and detailed settings, including still-image transition duration. Solid color, custom images and local video are selected individually; video loops on its own.

Dynamic scenes freeze in Low Power Mode or with Reduce Motion enabled. Rendering pauses when the dashboard is hidden or the system is suspended.

## Configure bardesk

Click the menu-bar icon to open the controls:

| Menu | What it controls |
| --- | --- |
| **Skin** | Dial Desk or Dot Matrix |
| **Background** | Dynamic / Still galleries, fixed wallpapers and Auto-switch |
| **Layout** | Presets and Custom mode |
| **Widget Layout…** (`⌘ ,`) | Widget toggles, order, spans, grid and scale |
| **Screens / Reselect Screen…** | Which display hosts the dashboard |
| **Keep on Top / Unlock Window** | Window level, dragging and resizing |
| **Language** | System, 简体中文 or English |
| **Check for update / About bardesk** | Software updates, version and build information |

The settings window has three tabs: **Widget Layout**, **Background & Screen**, and **General**. General contains launch at login, refresh interval, network display mode, language, hotkey and update settings.

![Wallpaper gallery with separate dynamic and still choices](docs/assets/readme/wallpaper-gallery.png)

## Alpha preview · Wallpaper gallery

[v0.2.2-alpha.3](https://github.com/stanatny/bardesk/releases/tag/v0.2.2-alpha.3) adds Pine Inlet, Red Canyon, Canal Lights, Blue Hour, Tea Terraces, Dusk Silk, Tidal Traces and Ink & Copper. Open **Background → Motion & Auto-switch…** to browse by category or search in English or Chinese. Click the current wallpaper name to jump back to it.

| 20 still wallpapers | 10 dynamic scenes |
| --- | --- |
| ![First page of the still gallery with Canal Lights in use and four images on shuffle](docs/assets/gallery-alpha/still-en.png) | ![Live Koi Pond preview and playback controls](docs/assets/gallery-alpha/dynamic-en.png) |

- **Still wallpapers** appear ten per page. Click once to apply. Choose **New** for the eight additions. Each image has a strip and a regular crop.
- **Dynamic wallpapers** play in the wide preview. Pause or step through the filtered results, then choose **Set wallpaper** to change the dashboard.
- **Edit rotation** keeps your picks across pages and filters. Your custom lists carry over. Unrestricted still rotations include the eight new images.

From v0.2.2-alpha.2, choose **Check for update → Download and Install**. Stable installations only offer stable updates. To try this preview from stable, quit the app and [install the Alpha DMG](https://github.com/stanatny/bardesk/releases/download/v0.2.2-alpha.3/bardesk-0.2.2-alpha.3-macOS-arm64.dmg). See the [release record](docs/发布记录-v0.2.2-alpha.3.md).

### Screen controls from Alpha 1

- **Screens → Reselect Screen…** is the first item, separated from the display list.
- Disconnecting the selected display hides the dashboard without opening the picker. Its selection is remembered until you choose another display. Reconnecting it leaves the dashboard hidden. Show it manually with the menu or shortcut.
- The screen picker stays above the dashboard so it remains reachable.
- **Launch at login** is available in the main menu and **General**. It starts off when the system login item is disabled and respects an existing system setting. Enable it explicitly if you want bardesk to start when you sign in.

The menu screenshots below are from Alpha 1.

![Options menu with Launch at login](docs/assets/screen-controls-alpha/options-en.png)

![Screens submenu with Reselect Screen above the display list](docs/assets/screen-controls-alpha/screens-en.png)

## Install

Download the stable build above. Open the DMG and drag `bardesk.app` into **Applications**; the ZIP contains the same app. Open the installed copy from Applications. Quit an existing copy before replacing it manually.

### First launch: Privacy & Security

bardesk currently uses **ad-hoc signing**, without a Developer ID certificate or notarization. If macOS blocks first launch:

1. Try opening `bardesk.app` once.
2. Open **System Settings → Privacy & Security**, scroll to Security, and choose **Open Anyway** beside bardesk.
3. Authenticate if asked, then confirm **Open**.

This allows this downloaded app to run. Apple describes the [Open Anyway procedure](https://support.apple.com/en-us/102445). Future launches use the exception saved by macOS.

中文路径：先打开应用一次，再到 **系统设置 → 隐私与安全性 → 仍要打开**，按提示验证并确认 **打开**。

## Update from inside bardesk

The steps below apply to stable v0.2.1, v0.2.1-alpha.4 and the v0.2.2 Alpha series. In stable v0.2.0, **Check for update** starts a check; status is shown in **General**, and an update entry appears in the menu when a stable release is available.

1. Click the menu-bar icon and choose **Check for update**.
2. The window shows checking, up to date, an error, or a newer version with its release notes.
3. Choose **Download and Install**. bardesk verifies the download, replaces the app and restarts with your settings preserved. Failed replacement restores the previous copy.

Keep bardesk in a writable location such as Applications and run the installed copy rather than the copy inside the DMG. Automatic checks run 10 seconds after launch and every 6 hours; they show a menu-bar indicator and leave installation to you. They can be disabled in **General**.

- **Stable v0.2.0:** choose **Check for update**, then use the available update entry in the menu. Its older checker reports status in **General**; after installing v0.2.1, manual checks use the result window above.
- **v0.2.1-alpha.4:** use **Check for update → Download and Install** to move to stable v0.2.1. The window explains that future checks will then follow stable releases only.
- **Earlier v0.2.1 Alphas (1–3):** those builds only offer Alphas. To move directly to stable v0.2.1, quit the app and install the stable DMG manually once.
- **Stable installations:** only newer stable releases are offered. Alpha.4 and later Alpha builds accept newer Alpha or stable releases, ordered by SemVer; older stable versions are never offered as downgrades.
- **v0.1.x or a build with persistent API errors:** install the current stable DMG manually once. The current updater includes a fallback catalogue for failed API requests.

Checksums and release history are on [Releases](https://github.com/stanatny/bardesk/releases). Download the matching checksum beside the DMG to verify it, for example:

```sh
shasum -a 256 -c bardesk-0.2.1-macOS-arm64.dmg.sha256
```

## v0.2.1: compact widgets and clearer updates

This stable release carries the layout and update behavior approved in Alpha.4:

- Thermals & Power defaults to **one column**, with its 30-second power trend inside the dial. Explicit two-column settings are preserved.
- Circular charts use the clock size as a reference. The open CPU fan gets an 8% optical adjustment; other shapes keep their proportions, and narrow layouts reduce redundant labels.
- Clock separators are vertically centered with clearer spacing, including the regular-layout header.
- Manual update checks show checking, current, available and error states. API failures can use the verified fallback catalogue; installation still requires confirmation.

The screenshots above are native app captures with sample metrics. See the [layout record](docs/温控与功耗走势合并.md) and [v0.2.1 release verification](docs/发布记录-v0.2.1.md). Older releases retain their original behavior until a newer build is installed.

## Build from source

Only Apple's **Command Line Tools** are required; there is no Xcode project or third-party runtime dependency.

```sh
git clone https://github.com/stanatny/bardesk.git
cd bardesk
./scripts/make-app.sh        # build/bardesk.app
./scripts/install.sh         # install in /Applications and launch
./scripts/package.sh         # distribution ZIP and checksum
./scripts/package-dmg.sh     # distribution DMG and checksum
./scripts/test.sh            # Swift Testing suite
```

The app uses SwiftUI and AppKit, Core Animation for clock motion, Metal for dynamic wallpapers, and AVPlayer for local video. Metric providers run off the main thread and are enabled only as needed. AppleSMC and IOHID access is read-only through a small C bridge.

Hardware readings and settings stay on this Mac. There is no analytics SDK. Optional update checks and downloads contact GitHub; automatic checks can be disabled in **General**.

Extended 10-minute performance and sleep testing, plus M4 Max battery and sensor verification, remain pending. Short-run measurements and earlier validation are recorded in the project documents; they are not substitutes for those checks.

## Documentation

- [v0.2.1 release notes](https://github.com/stanatny/bardesk/releases/tag/v0.2.1)
- [Requirements and interaction](docs/需求与交互设计.md) (Chinese)
- [Visual design](docs/视觉设计方案-v2.md) (Chinese)
- [Technical research](docs/技术调研底稿.md) (Chinese)
- [Component and wallpaper menu changes](docs/组件合并与壁纸菜单.md) (Chinese)
- [Packaging and release rules](docs/RELEASING.md) (Chinese)
- [Contributor / agent guide](AGENTS.md)

## Roadmap

- Custom theme packs
- One dashboard window per display
- Intel builds

## License

[MIT](LICENSE)
