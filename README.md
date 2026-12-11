# bardesk

**English | [简体中文](README.zh-CN.md)**

An always-on-top system dashboard for your Mac. Put it on an ultra-wide strip monitor or a regular display, choose a skin and wallpaper, and show or hide it with one shortcut.

**Stable v0.2.0** · [Download DMG](https://github.com/stanatny/bardesk/releases/download/v0.2.0/bardesk-0.2.0-macOS-arm64.dmg) · [Download ZIP](https://github.com/stanatny/bardesk/releases/download/v0.2.0/bardesk-0.2.0-macOS-arm64.zip) · [Release notes](https://github.com/stanatny/bardesk/releases/tag/v0.2.0)

**Alpha v0.2.1-alpha.4** · [Download DMG](https://github.com/stanatny/bardesk/releases/download/v0.2.1-alpha.4/bardesk-0.2.1-alpha.4-macOS-arm64.dmg) · [Download ZIP](https://github.com/stanatny/bardesk/releases/download/v0.2.1-alpha.4/bardesk-0.2.1-alpha.4-macOS-arm64.zip) · [Release notes](https://github.com/stanatny/bardesk/releases/tag/v0.2.1-alpha.4)

Requires an **Apple Silicon Mac with macOS 14 or later**. Developed by **Stan Shan**.

Screenshots below show the native app with sample metrics.

![Dial Desk on a 1920×480 strip display](docs/assets/readme/skin-a-strip.png)

## Highlights

- **Two skins.** Dial Desk uses analog gauges and a smooth three-hand clock. Dot Matrix uses LED bars, grids and a dot-matrix clock with a 24-hour ruler. Both show the same metrics.
- **Widgets.** Stable v0.2.0 has nine widgets; Alpha.4 combines Power History into Thermals & Power for eight. In the stable build: Clock, CPU, Memory, Network, Storage, GPU, Battery, Thermals & Power, and Power History. Thermals & Power combines temperature zones, fan speed, live power and thermal pressure; Power History shows a 30-second trend. Only enabled widgets are sampled.
- **Custom layouts.** Start with a preset or choose Custom, then toggle widgets, change their order and column spans, and set the grid and scale. Disabled widgets stay in the editor so you can add them back.
- **Four dynamic wallpapers.** Flowing Aurora, Cosmic Nebula, Solar Corona and Ocean Glow, including a drifting galaxy, a planet and comet, and a swimming whale with fish. Still wallpapers have a separate gallery of 12 bundled themes, solid color and your own image. Local video playback is also supported.
- **Independent auto-switching.** Dynamic and Still remember separate selections and rotation settings per display. Choose sequential or shuffle order, a subset of bundled wallpapers, and an interval. Still images have an adjustable 0–10 second crossfade.
- **Display and window controls.** Pick a display, cover it or use a custom canvas, dock to any of nine positions, and unlock the window to drag or resize it. Keep on Top and the global `⌥ Esc` shortcut control visibility.
- **English and 简体中文.** Switch immediately from Language. A dedicated About window shows the app version, build and developer.
- **Silent updates.** Eligible new releases appear as a menu-bar indicator, without system notifications. Downloads are verified before replacement, with rollback if installation fails.

![Dot Matrix on a strip display](docs/assets/readme/skin-b-strip.png)

## Layouts and widgets

Four presets cover common arrangements: **Lite (4)**, **Classic (5)**, **Developer (6)** and **Wide 4×2 Full**. Custom mode keeps the current arrangement as a starting point. You can disable every widget to leave just the wallpaper, and the empty layout is preserved after restart.

The layout adapts to the display's aspect ratio. Regular displays use a large clock header above the widget grid; ultra-wide displays use a strip layout. Each display remembers its own widgets, order, spans, scale, skin, wallpaper and canvas geometry.

<table>
  <tr><th>Dial Desk · regular display</th><th>Dot Matrix · regular display</th></tr>
  <tr>
    <td><img src="docs/assets/readme/skin-a-regular.png" alt="Dial Desk with a clock header and widget grid" width="100%"></td>
    <td><img src="docs/assets/readme/skin-b-regular.png" alt="Dot Matrix with a clock header and widget grid" width="100%"></td>
  </tr>
</table>

Sensor availability depends on the Mac. Battery is hidden automatically on desktops unless explicitly enabled; unavailable readings appear as `—`. The network widget shows connection status and, when the driver provides byte counters, live upload and download rates.

## Wallpapers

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

<table>
  <tr><th>Custom widget layout</th><th>Wallpaper gallery and settings</th></tr>
  <tr>
    <td><img src="docs/assets/readme/custom-layout.png" alt="Custom layout editor with enabled and disabled widgets" width="100%"></td>
    <td><img src="docs/assets/readme/wallpaper-gallery.png" alt="Wallpaper gallery with separate dynamic and still choices" width="100%"></td>
  </tr>
</table>

## Install

Choose the stable build or the Alpha above. Open the DMG and drag `bardesk.app` into **Applications**; the ZIP contains the same app. Open the installed copy from Applications. Quit an existing copy before replacing it manually.

### First launch: Privacy & Security

bardesk currently uses **ad-hoc signing**, without a Developer ID certificate or notarization. If macOS blocks first launch:

1. Try opening `bardesk.app` once.
2. Open **System Settings → Privacy & Security**, scroll to Security, and choose **Open Anyway** beside bardesk.
3. Authenticate if asked, then confirm **Open**.

This allows this downloaded app to run. Apple describes the [Open Anyway procedure](https://support.apple.com/en-us/102445). Future launches use the exception saved by macOS.

中文路径：先打开应用一次，再到 **系统设置 → 隐私与安全性 → 仍要打开**，按提示验证并确认 **打开**。

## Update from inside bardesk

The result-window steps below apply to v0.2.1 Alpha builds. In stable v0.2.0, **Check for update** starts a check; status is shown in **General**, and an update entry appears in the menu when a stable release is available.

1. Click the menu-bar icon and choose **Check for update**.
2. The window shows checking, up to date, an error, or a newer version with its release notes.
3. Choose **Download and install**. bardesk verifies the download, replaces the app and restarts with your settings preserved. Failed replacement restores the previous copy.

Keep bardesk in a writable location such as Applications and run the installed copy rather than the copy inside the DMG. Automatic checks run 10 seconds after launch and every 6 hours; they show a menu-bar indicator and leave installation to you. They can be disabled in **General**.

- **Already on v0.2.1 Alpha.2 or Alpha.3:** use the in-app steps above to install Alpha.4.
- **Alpha.4 and later:** newer Alpha and stable releases are eligible, ordered by SemVer. For example, `0.2.1-alpha.4` can offer `0.2.1` stable. Installing stable switches future checks to stable releases only; older stable versions are not offered as downgrades.
- **Stable installations:** only newer stable releases are offered. To opt into this Alpha, install its DMG manually once.
- **v0.1.x or Alpha.1 with persistent API errors:** install the current DMG manually once. The new updater includes a fallback catalogue for failed API requests.

Checksums and release history are on [Releases](https://github.com/stanatny/bardesk/releases). Download the matching checksum beside the DMG to verify it, for example:

```sh
shasum -a 256 -c bardesk-0.2.1-alpha.4-macOS-arm64.dmg.sha256
```

## Alpha.4: compact widgets and clearer updates

[Alpha.4 release notes](https://github.com/stanatny/bardesk/releases/tag/v0.2.1-alpha.4) describe the testing build. Stable v0.2.0 remains available separately.

- Thermals & Power defaults to **one column** and puts its 30-second power trend inside the dial. Explicit two-column settings are preserved.
- Circular charts use the approved clock size as their reference. The open CPU fan gets an 8% optical adjustment; memory, battery and network retain their proportions. Small portrait layouts reduce redundant labels.
- Time separators are vertically centered with clearer spacing, including the regular-layout clock header.
- Alpha can offer a newer stable release, with an explicit explanation before installation. A stable installation never offers an Alpha.

Native screenshots below use sample metrics:

![Alpha.4 Dial Desk with compact single-column thermals and balanced chart sizes](https://raw.githubusercontent.com/stanatny/bardesk/v0.2.1-alpha.4/docs/assets/cpu-optical-20261211/after-seven.png)

![Alpha.4 Dot Matrix with all eight widgets](https://raw.githubusercontent.com/stanatny/bardesk/v0.2.1-alpha.4/docs/assets/compact-components-20261211/matrix-eight.png)

Earlier Alpha.1–3 retain their original update policy until a newer build is installed. See the [layout decisions](https://github.com/stanatny/bardesk/blob/v0.2.1-alpha.4/docs/温控与功耗走势合并.md) and [Alpha.4 verification record](https://github.com/stanatny/bardesk/blob/fix/portrait-layout/docs/发布记录-v0.2.1-alpha.4.md).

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

- [v0.2.0 release notes](https://github.com/stanatny/bardesk/releases/tag/v0.2.0)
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
