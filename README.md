# bardesk

**English | [简体中文](README.zh-CN.md)**

An always-on-top system dashboard for your Mac. Put it on an ultra-wide strip monitor or a regular display, choose a skin and wallpaper, and show or hide it with one shortcut.

**Stable v0.2.6** · [Download DMG](https://github.com/stanatny/bardesk/releases/download/v0.2.6/bardesk-0.2.6-macOS-arm64.dmg) · [Download ZIP](https://github.com/stanatny/bardesk/releases/download/v0.2.6/bardesk-0.2.6-macOS-arm64.zip) · [Release notes](https://github.com/stanatny/bardesk/releases/tag/v0.2.6)

Requires an **Apple Silicon Mac with macOS 14 or later**. Developed by **Stan Shan**.

The English screenshots use sample data. The dashboard and settings show **v0.2.6-alpha.1**. The Tips window shows **v0.2.7-alpha.5**.

![Dial Desk with Canal Lights and seven widgets](docs/assets/v0.2.6-alpha.1/dashboard-still-en.png)

## Stable highlights

- **Two skins.** Dial Desk uses analog gauges and a smooth three-hand clock. Dot Matrix uses LED bars, grids and a dot-matrix clock with a 24-hour ruler. Both show the same metrics.
- **Nine widgets.** Clock, CPU, Memory, Network, Storage, GPU, Battery, Thermals & Power, and AI Quotas. Thermals & Power combines temperature zones, fan speed, live power, thermal pressure and a 30-second trend in one widget. It defaults to one column and preserves saved two-column settings. Only enabled widgets are sampled.
- **Custom layouts.** Start with a preset or choose Custom, then toggle widgets, change their order and column spans, and set the grid and scale. Disabled widgets stay in the editor so you can add them back.
- **Wallpaper previews.** Browse 20 still wallpapers and 10 dynamic scenes before applying one. You can also choose a solid color, your own image or a looping local video.
- **Independent auto-switching.** Dynamic and Still remember separate selections and rotation settings per display. Choose sequential or shuffle order, a subset of bundled wallpapers, and an interval. Still images have an adjustable 0–10 second crossfade.
- **Display and window controls.** Pick a display, cover it or use a custom canvas, dock to any of nine positions, and unlock the window to drag or resize it. Keep on Top and the global `⌥ Esc` shortcut control visibility.
- **English and 简体中文.** Switch immediately from Language. A dedicated About window shows the app version, build and developer.
- **Silent updates.** Eligible new releases appear as a menu-bar indicator, without system notifications. Downloads are verified before replacement, with rollback if installation fails.

![Dot Matrix with a centered battery indicator and sample metrics](docs/assets/v0.2.6-alpha.1/matrix-en.png)

## Layouts and widgets

Four presets cover common arrangements: **Lite (4)**, **Classic (5)**, **Developer (6)** and **Wide 4×2 Full**. Custom mode keeps the current arrangement as a starting point. You can disable every widget to leave just the wallpaper, and the empty layout is preserved after restart.

The layout adapts to the display's aspect ratio. Regular displays use a large clock header above the widget grid; ultra-wide displays use a strip layout. Each display remembers its own widgets, order, spans, scale, skin, wallpaper and canvas geometry.

Portrait displays use a narrow grid and keep the main readings within each cell:

![Portrait layout at 720×1040](docs/assets/v0.2.6-alpha.1/portrait-en.png)

Sensor availability depends on the Mac. Battery is hidden automatically on desktops unless explicitly enabled; unavailable readings appear as `—`. The network widget shows connection status and, when the driver provides byte counters, live upload and download rates.

The purple trend tracks the last 30 seconds of system power, with the newest reading on the right. The battery icons below show external power without charging, charging, battery power and a completed charge, from left to right.

![Four battery states with sample readings](docs/assets/v0.2.6-alpha.1/battery-en.png)

### AI Quotas

Open **Settings → Widget Layout**, click **Configure…** beside **AI Quotas**, then **Select sources…**. Track remaining limits and reset times for subscriptions such as Codex and Kimi Code, or check balances for services such as DeepSeek. Connect your account or verify your key, then choose **Save and enable**. Some services only offer a link to their usage page.

One cell shows one source per page. Two cells pair sources in your chosen order. A single source across two cells can show two periods or, for one period with a known reset time, a countdown. Pages advance every 15 seconds by default. Click the left half of the widget for the previous page or the right half for the next. Pages wrap in both directions. Paging uses cached readings, which refresh every 15 minutes by default. Both intervals are adjustable.

In v0.2.7-alpha.7, drag AI quota sources between pages in the source list. Click **Save** to apply the new order across displays.

In v0.2.7-alpha.6, if a quota card says **Sign in again**, sign in through the service and click **Refresh** on the card. This checks only that service’s connected model groups. If the dashboard is hidden, open the source in **Settings → Widget Layout → AI Quotas → Configure…** and click **Test connection**.

Verified keys stay in the macOS Keychain. When you set up AI Quotas on another display, review the connections saved on this Mac and choose **Save and enable**. All displays share the source list, order, periods and refresh settings. You can hide amounts or turn the widget off on each display. See the [AI Quotas setup guide](docs/AI额度表盘.md) (Chinese).

## Choose a wallpaper

Open **Settings → Background & Screen**. Browse ten still images per page, filter by category or search in English or Chinese. Click the current wallpaper name to jump back to its page. Dynamic previews also support playback, pause and stepping through scenes.

| Still wallpapers · Canal Lights | Dynamic wallpapers · Koi Pond |
| --- | --- |
| ![Canal Lights on page two](docs/assets/v0.2.6-alpha.1/still-en.png) | ![Koi Pond preview](docs/assets/v0.2.6-alpha.1/dynamic-en.png) |

- **Preview.** Click a thumbnail to preview it inside Settings. Choose **Set wallpaper** to apply it. For immediate switching, select a dynamic or still wallpaper from the **Background** menu.
- **Rotate.** Use **Edit rotation** to pick across pages. Save your choices, then select sequential or shuffle order and a switching interval. Each wallpaper type has its own list. Still images can crossfade over 0–10 seconds.
- **Pin.** Fixing a wallpaper pauses that rotation. Turn **Auto-switch** back on to restore the saved interval, order and selection.

Dynamic scenes freeze in Low Power Mode or with Reduce Motion enabled. Rendering pauses when the dashboard is hidden or the system is suspended.

## Configure bardesk

Click the menu-bar icon to open these controls.

| Menu | What it controls |
| --- | --- |
| **Skin** | Dial Desk or Dot Matrix |
| **Background** | Dynamic / Still galleries, fixed wallpapers and Auto-switch |
| **Layout** | Presets and Custom mode |
| **Settings…** (`⌘ ,`) | Opens on General. Other tabs are Widget Layout, Background & Screen and Away Mode (v0.2.7-alpha.7) |
| **Start Away Mode** (v0.2.7-alpha.7) | Cover all displays without changing the dashboard layout |
| **Screens → Reselect Screen…** | Choose which display hosts the dashboard |
| **Launch at login** | Start when you sign in, off by default |
| **Keep on Top / Unlock Window** | Window level, dragging and resizing |
| **Language** | System, 简体中文 or English |
| **Check for update** | Check for a newer version |
| **Tips…** (v0.2.7-alpha.5) | Browse illustrated tips and copy a prompt for an AI agent |
| **About bardesk** | Version and build information |

### Displays and startup

- **Screens → Reselect Screen…** is the first item, separated from the display list.
- Disconnecting the selected display hides the dashboard. Reconnecting it leaves the dashboard hidden until you choose **Show bardesk** or press the default shortcut `⌥ Esc`.
- Show restores the last display and its settings. If that display is still disconnected, the dashboard moves to the primary display and remembers it. Reconnecting the old display later leaves the dashboard in place.
- Each display saves one current layout. Moving or resizing the unlocked dashboard saves its position and size when you finish the gesture. If the primary display has no settings when you switch to it this way, it gets a copy of the previous display’s settings. You can edit each display independently. Choosing a preset replaces the current layout on that display.
- The screen picker stays above the dashboard so it remains reachable.
- **Launch at login** is available in the main menu and **General**. It starts off when the system login item is disabled and respects an existing system setting. Enable it explicitly if you want bardesk to start when you sign in.

### Away Mode (v0.2.7-alpha.7)

Choose **Start Away Mode** from the menu bar or press `⌃⌥ L` by default. Press the shortcut again to restore your previous view. You can also right-click any covered display to return.

- In **Settings → Away Mode**, click **Identify** to match the numbers to your displays. Choose a background alone, a clock or widgets on each display. New or unrecognized displays show only a background.
- Pick a still or dynamic wallpaper for one display or all of them. Away Mode saves its own wallpapers and layouts. Widgets use the same library, and AI Quotas shares accounts, sources and refresh settings with your dashboard.
- In v0.2.7-alpha.8, click **Change…** next to **Away background** and enable **Auto-switch**. Still and dynamic wallpapers each remember their own selection, interval and order. Apply to all displays to rotate in sync, then set any single-display exceptions. Choosing a fixed wallpaper pauses that rotation.
- New setups use **Return Directly**. To require system authentication, choose **Verify on Return**. This requires macOS 15 or later and a login password. Away Mode does not lock your Mac.

### Tips

In v0.2.7-alpha.5, click the bardesk menu bar icon and choose **Tips…**. The window opens to **Keyboard Shortcut** the first time. The sidebar groups seven topics under **Display Controls**, **Customization** and **Automation**.

| AI Quota Pages | AI Agents |
| --- | --- |
| ![AI Quota Pages showing where to click for the previous and next pages](docs/assets/tips/quota-en.png) | ![AI Agents with a prompt you can copy into a chat](docs/assets/tips/agent-en.png) |

Choose **AI Agents** and click **Copy Prompt**. When you see **Copied**, paste the text into the chat you choose. If copying fails, select the text and copy it manually. bardesk leaves your agent’s settings untouched and sends nothing on your behalf.

> Do not quit or hide bardesk, turn off Keep on Top, or change the selected displays without my explicit permission. If bardesk is in the way, try operating the target window directly. If you still can’t continue, stop and explain why.

## Install

Download the stable build above. Open the DMG and drag `bardesk.app` into **Applications**; the ZIP contains the same app. Open the installed copy from Applications. Quit an existing copy before replacing it manually.

### First launch: Privacy & Security

v0.2.5 uses ad-hoc signing. Starting with v0.2.6-alpha.3, releases share a self-signed certificate. These builds have no Developer ID or Apple notarization. If macOS blocks first launch:

1. Try opening `bardesk.app` once.
2. Open **System Settings → Privacy & Security**, scroll to Security, and choose **Open Anyway** beside bardesk.
3. Authenticate if asked, then confirm **Open**.

This allows this downloaded app to run. Apple describes the [Open Anyway procedure](https://support.apple.com/en-us/102445). Future launches use the exception saved by macOS.

中文路径：先打开应用一次，再到 **系统设置 → 隐私与安全性 → 仍要打开**，按提示验证并确认 **打开**。

## Update from inside bardesk

**Install manually once when moving from an ad-hoc release to v0.2.6-alpha.3 or later.** The old updater rejects a signing change. Quit bardesk and replace it in Applications. Keep your settings and saved keys. If prompted, verify the app and Keychain item before choosing Always Allow. External CLIs manage their own credentials.

From v0.2.6 Alpha 3–7, choose **Check for update** to install v0.2.6. You can leave **Include Alpha releases** off.

To try new features early, turn on **Include Alpha releases** in **Settings → General → Software Update** or in the update window. Starting with v0.2.6-alpha.6, this option defaults to off even if you already run an Alpha. An explicit choice from an earlier version is preserved. When enabled, bardesk offers the newest eligible stable or Alpha build. You still confirm each download and installation. Turn the option off to wait for a newer stable release without downgrading. Your choice persists across restarts and upgrades.

1. Click the menu-bar icon and choose **Check for update**.
2. The window shows checking, up to date, an error, or a newer version with its release notes.
3. Choose **Download and Install**. bardesk verifies the download, replaces the app and restarts with your settings preserved. Failed replacement restores the previous copy.

Keep bardesk in a writable location such as Applications and run the installed copy rather than the copy inside the DMG. Automatic checks run 10 seconds after launch and every 6 hours; they show a menu-bar indicator and leave installation to you. They can be disabled in **General**.

On v0.2.0, check the result in General and use the update entry in the menu. For v0.1.x, v0.2.1-alpha.1 through .3, or persistent update errors, quit bardesk and install the stable DMG manually.

To verify the DMG, download its matching checksum from [Releases](https://github.com/stanatny/bardesk/releases). Run this in the folder containing both files.

```sh
shasum -a 256 -c bardesk-0.2.6-macOS-arm64.dmg.sha256
```

## Build from source

Build the app with Apple's **Command Line Tools**. Packaging the DMG also requires `uvx` or `dmgbuild`.

```sh
git clone https://github.com/stanatny/bardesk.git
cd bardesk
./scripts/make-app.sh        # build/bardesk.app
./scripts/install.sh         # install in /Applications and launch
./scripts/package.sh         # publisher only, fixed signature
./scripts/package-dmg.sh --reuse     # distribution DMG and checksum
./scripts/test.sh            # Swift Testing suite
```

The app uses SwiftUI and AppKit, Core Animation for clock motion, Metal for dynamic wallpapers, and AVPlayer for local video. Metric providers run off the main thread and are enabled only as needed. AppleSMC and IOHID access is read-only through a small C bridge.

Hardware readings and settings stay on this Mac. There is no analytics SDK. If enabled, AI Quotas fetches readings through the services or local tools you choose. Update checks and downloads contact GitHub. Disable automatic checks in **General**.

Extended 10-minute performance and sleep testing, plus M4 Max battery and sensor verification, remain pending. Short-run measurements and earlier validation are recorded in the project documents; they are not substitutes for those checks.

## Documentation

- [v0.2.5 release verification and checksums](docs/发布记录-v0.2.5.md) (Chinese)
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
