## What's new

- Merge Power & Temp and Temp & Fan into **Thermals & Power**, with temperature zones, fan speed, live power and thermal pressure. Existing layouts migrate automatically without duplicate tiles.
- Rename the dedicated 30-second power chart to **Power History**. The widget catalog now has nine distinct entries, and disabled widgets remain available to add back.
- Add **Auto-switch** at the top of both Dynamic and Still wallpaper menus, separated from fixed wallpaper choices.
- Picking a fixed wallpaper pauses rotation for that type. Re-enabling Auto-switch restores its saved interval, order and selection; first use defaults to 15 minutes. Dynamic and Still settings remain independent.
- Keep the four dynamic scenes, adjustable still-image crossfades, Custom layout editor and About window from Alpha.3.

## Install

Download the **macOS arm64 DMG**, open it, and drag `bardesk.app` into Applications. Requires an Apple Silicon Mac running macOS 14 or later.

The application uses ad-hoc signing. On first launch, allow it in **System Settings → Privacy & Security → Open Anyway** if macOS blocks it.

Alpha releases are installed manually. The in-app updater only offers stable releases.

Verify the download with the matching `.sha256` file:

```sh
shasum -a 256 -c bardesk-0.2.0-alpha.4-macOS-arm64.dmg.sha256
```

## Alpha testing

Extended performance/sleep testing and M4 Max battery/SMC verification remain pending. Please report any display, layout, wallpaper, or hardware-reading issues.
