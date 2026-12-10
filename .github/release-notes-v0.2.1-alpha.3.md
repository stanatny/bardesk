## Upgrade acceptance target

This release merges **Thermals & Power** and **Power History** into one widget. The unified widget keeps temperature zones, fan speed, live power and the 30-second power trend while avoiding duplicate live-watt readouts. Existing layouts migrate automatically, including disabled widgets, ordering and spans.

Install **v0.2.1-alpha.2** first to test portrait layout, then use **Check for update → Download and install** to upgrade to this build. After restart, About should show **v0.2.1-alpha.3**, the two old widgets should appear as one, and a new update check should report that it is current.

Both releases are Pre-releases. Alpha builds receive Alpha updates only; stable builds continue to follow stable releases. Stable Latest remains v0.2.0.

## Manual install

The macOS arm64 DMG is also available for manual installation. Requires Apple Silicon and macOS 14 or later. The app uses ad-hoc signing; if macOS blocks first launch, allow it in **System Settings → Privacy & Security → Open Anyway**.

```sh
shasum -a 256 -c bardesk-0.2.1-alpha.3-macOS-arm64.dmg.sha256
```
