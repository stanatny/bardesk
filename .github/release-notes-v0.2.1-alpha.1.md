## Portrait layout and update acceptance build

- Fix portrait dashboard clipping and overlapping in both skins. Automatic portrait grids use at most two columns; manual rows, columns and spans stay intact. Header and tile sizing respect available width and height.
- Show a result window immediately for manual update checks, including checking, up-to-date and failure states. New versions show release notes and require **Download and install** confirmation.
- Keep update channels separate: Alpha builds receive only newer Alpha releases; stable builds receive only newer stable releases. Automatic checks remain silent.

## Two-build acceptance test

1. Install this **v0.2.1-alpha.1** build manually and validate your portrait display.
2. Choose **Check for update**, then **Download and install** to upgrade to **v0.2.1-alpha.2**.
3. After restart, open About or check again to confirm **v0.2.1-alpha.2** is current.

Both Alpha releases use the same source commit. Alpha.2 only increases the version for upgrade testing; it adds no functionality. These are Pre-releases; stable Latest remains v0.2.0.

## Install

Download the macOS arm64 DMG, open it, and drag `bardesk.app` into Applications. Requires Apple Silicon and macOS 14 or later. The app uses ad-hoc signing; if macOS blocks first launch, allow it in **System Settings → Privacy & Security → Open Anyway**.

Verify with the matching checksum:

```sh
shasum -a 256 -c bardesk-0.2.1-alpha.1-macOS-arm64.dmg.sha256
```

Physical portrait-display feedback and extended M4 Max performance/sleep testing remain part of acceptance.
