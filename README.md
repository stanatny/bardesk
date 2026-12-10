# bardesk

**English | [简体中文](README.zh-CN.md)**

Turn any display — an ultra-wide strip monitor under your main screen, or the main screen itself — into a always-on-top system dashboard with two switchable skins, per-display themes, and a global show/hide hotkey.

![Skin A · Dial on a 1920×480 strip display](docs/assets/readme/skin-a-strip.png)

## Highlights

- **Works on any display.** Auto-detects an ultra-wide strip (1920×480 or any ≥ 4:1 panel) or pick a screen on first launch; the choice is remembered per display.
- **Two skins, one data set.**
  - **Skin A · Dial** — 12-hour 3-hand analog clock (smooth Core Animation sweep + 24-hour outer day-progress ring), radial per-core CPU gauge, isometric memory stack, concentric disk arcs, dual-curve network chart.
  - **Skin B · Matrix** — dot-matrix clock with 24-hour ruler, 14-row LED CPU bars, DIMM-tray memory cells, 100-cell disk grid, 30-bar network chart.
- **Skins and backgrounds are independent.** Solid color or any of 12 bundled themes — Nebula, Aurora, Soft Aurora, Synthwave, Chrome Flow, Abyss, Datastream, Solar Corona, Cyber Night, Arctic Glacier, Amethyst Dust, Jade Mist — picked from a thumbnail gallery, or an image of your own; saved per display.
- **Living backgrounds, your call.** Each display can stay still, add a subtle Core Animation layer of drifting light (the default), run a 24 fps Metal shader, or loop a local video. Motion steps down automatically on low power or with Reduce Motion, and pauses while the window is hidden or the Mac is asleep. Themes can rotate every 15 / 30 / 60 minutes or on wake, with a 1.2 s crossfade.
- **Pinned on top.** The dashboard covers the whole display, including the menu bar and Dock, and stays above other apps. Toggle "Stay on top" off to use it as a normal window.
- **Global hotkey.** `⌥ Esc` (configurable) shows or hides the dashboard from any app.
- **Live metrics, low footprint.** Clock, per-core CPU, unified memory, network status and throughput, disk, GPU, battery, system power, power + temperature, temperature + fan — ten widgets in all. Enable only what you need and only those are sampled. Load-colored elements turn green → yellow → red at 60 % / 85 %. Idle CPU is around 0.5 % with ~26 MB memory, with or without the default subtle motion.
- **Silent updates.** bardesk checks GitHub Releases in the background and never posts system notifications: a small dot on the menu bar icon and a highlighted menu item appear when a new version is ready. The download is verified against its checksum and code signature, swapped in atomically, and rolled back automatically if the swap fails.
- **Native, lightweight build.** Pure Swift (SwiftUI + AppKit), Swift Package, no Xcode project, no third-party runtime dependencies. Runs on Apple Silicon Macs with macOS 14 or later.

![Skin B · Matrix on a strip display](docs/assets/readme/skin-b-strip.png)

## Download & install

Prebuilt builds are published on the [Releases](https://github.com/stanatny/bardesk/releases) page: a `.dmg` with the classic drag-to-Applications window, plus a plain `.zip` (`bardesk-<version>-macOS-arm64.*`).

bardesk is **not signed with an Apple Developer certificate** and is not notarized. macOS will therefore block the first launch. This is expected and the app works normally once you allow it:

1. Open the `.dmg` and drag `bardesk.app` to **Applications** (or unzip the `.zip` and move the app to Applications).
2. Double-click `bardesk.app`. macOS shows a warning and refuses to open it — that is fine, it registers the attempt.
3. Open **System Settings → Privacy & Security**, scroll to the **Security** section and click **Open Anyway** next to the bardesk message. Authenticate with your password (or Touch ID).
4. Double-click `bardesk.app` again and confirm **Open**.

You only do this once. On macOS 14 or older you can instead right-click the app and choose **Open**.

Once installed, bardesk keeps itself up to date: it checks for new releases 10 seconds after launch and then every 6 hours (turn it off in Preferences → General), and installs on request after a checksum and signature check. In-app updates need bardesk to live in a writable location such as Applications.

Alternative from Terminal (removes the download quarantine flag):

```bash
xattr -dr com.apple.quarantine /Applications/bardesk.app
```

> On macOS 15 (Sequoia) and later Apple removed the right-click → Open shortcut for unidentified apps; the **Open Anyway** button in System Settings is the official route. No Apple Developer account is needed on your side.

## Getting started

On first launch bardesk asks which display to cover (hover a row to flash that screen). After that it starts directly on the chosen display; it only asks again if that display is removed.

Everything lives in the menu bar icon:

- **Show / hide** — `⌥ Esc`
- **Switch skin** — Dial or Matrix
- **Quick-switch background** — solid, one of 12 themes, or a custom image, plus *Next background*
- **Screen** — move the dashboard to another display, or *Choose display again…*
- **Stay on top** — cover the menu bar and other apps, or behave like a normal window
- **Check for Updates…**
- **Preferences & Layout…** — `⌘ ,`, three tabs: Widgets & Layout (presets, widget toggles, order); Screen · Background · Language (canvas, grid, themes and motion, slideshow, skin, interface language); General (stay on top, launch at login, refresh interval, network cell mode, target display, hotkey, software update)
- **Open log file** — `~/Library/Logs/bardesk/bardesk.log`
- **Quit**

![Skin A on a regular display](docs/assets/readme/skin-a-regular.png)

## Layouts

**Strip layout (1920×480 and other ultra-wide panels)** — one row (or several) of equal cells. Four presets — Lite (4), Classic (5), Developer (6) and Wide 4×2 — plus a free grid: choose the widgets, drag them into order, let one span two columns, or set the column and row counts by hand.

**Regular layout (standard displays)** — large clock header with day/week progress, then a grid that can hold all ten widgets.

**Custom canvas** — instead of covering the whole display, dock a window of a given size to any of nine anchor points, with an offset and a corner radius. Unlock it to drag or resize, lock it again, and the position is remembered per display.

The layout is chosen automatically from the display's aspect ratio and can be forced in Preferences. Content scales with the display height, so the same dashboard reads well on 1× low-DPI panels and on Retina screens; a 75 %–200 % scale override is available per display.

![Skin B on a regular display](docs/assets/readme/skin-b-regular.png)

## Network cell

The network cell shows the system connection state — Wi-Fi, wired, cellular, other, waiting, or offline — driven by `NWPathMonitor`, so it reacts instantly when you connect or disconnect.

Where the operating system reports interface byte counters, the cell also draws live download/upload charts (64-bit IFMIB counters). Some Wi-Fi drivers do not report inbound bytes; bardesk detects this and automatically falls back to the status-only view, which can also be forced in Preferences.

## Build from source

Requirements: a Mac with Apple Silicon and the **Command Line Tools** only (`xcode-select --install`). No Xcode needed.

```bash
git clone https://github.com/stanatny/bardesk.git
cd bardesk
./scripts/make-app.sh        # → build/bardesk.app
./scripts/install.sh         # copy to /Applications and launch
./scripts/package.sh         # → dist/bardesk-<version>-macOS-arm64.zip (for distribution)
```

The build script assembles the `.app` bundle from the Swift Package release build and applies an ad-hoc code signature, which is required on Apple Silicon but needs no certificate.

Unit tests use Swift Testing and likewise need only the Command Line Tools: `./scripts/test.sh`.

## How it works

- **App shell** — AppKit lifecycle with a menu-bar item; the dashboard is a borderless `NSWindow` locked to the target display's frame and raised above the menu bar when pinned.
- **Rendering** — SwiftUI shapes and paths only (no `Canvas`, no web views); the few continuous animations use Core Animation layers. Static grids are pre-rendered as equatable backdrops so the 1 Hz metric tick only redraws what changed.
- **Metrics** — per-core CPU via `host_processor_info`, memory via `host_statistics64`, disk via `URLResourceValues`, network state via `NWPathMonitor`, traffic via IFMIB sysctl. All sampling runs on a background queue.
- **Per-display profile** — layout, scale, skin and background are stored per `CGDirectDisplayID`, with a name + resolution fallback so the profile survives display re-enumeration after sleep.

Performance targets on the reference machine (M4 Max, 1920×480 1× panel): idle CPU ≤ 1 %, memory footprint ≤ 80 MB.

## Documentation

- [Design & requirements](docs/视觉设计方案-v2.md) — skins, layouts, network states, acceptance criteria (Chinese)
- [Product requirements & interaction](docs/需求与交互设计.md) (Chinese)
- [Technical research notes](docs/技术调研底稿.md) (Chinese)
- [Agent/contributor guide](AGENTS.md) — build constraints, rendering rules, logging
- [Packaging & release rules](docs/RELEASING.md) — versioning, DMG/zip scripts, GitHub Actions workflow (Chinese)

## Roadmap

- Custom theme packs
- Multi-display dashboards (one window per display)
- Intel builds

## License

[MIT](LICENSE)
