## Portrait layout and update acceptance build

- Fix portrait dashboard clipping and overlapping in both skins. Automatic portrait grids use at most two columns; manual rows, columns and spans stay intact. Header and tile sizing respect available width and height.
- Show a result window immediately for manual update checks, including checking, up-to-date and failure states. New versions show release notes and require **Download and install** confirmation.
- Keep update channels separate: Alpha builds receive only newer Alpha releases; stable builds receive only newer stable releases. Automatic checks remain silent.

## Acceptance sequence

Alpha.1 remains the original portrait/update baseline. A reported HTTP 403 depends on the request/network path and cannot be repaired inside an already distributed binary. If this build cannot check for updates on your network, manually install **v0.2.1-alpha.2**, the repaired update baseline. Then upgrade in-app to **v0.2.1-alpha.3** to validate the merged power widget.

This Release and its tag remain unchanged as the original baseline; only these acceptance instructions have been updated. All Alpha builds remain Pre-releases; stable Latest stays v0.2.0.

## Install

Download the macOS arm64 DMG, open it, and drag `bardesk.app` into Applications. Requires Apple Silicon and macOS 14 or later. The app uses ad-hoc signing; if macOS blocks first launch, allow it in **System Settings → Privacy & Security → Open Anyway**.

Verify with the matching checksum:

```sh
shasum -a 256 -c bardesk-0.2.1-alpha.1-macOS-arm64.dmg.sha256
```

Physical portrait-display feedback and extended M4 Max performance/sleep testing remain part of acceptance.
