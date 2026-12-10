## Upgrade acceptance target

This release is functionally identical to **v0.2.1-alpha.1**, built from the same source commit. Only the package version is higher, to validate the Alpha update flow. It includes the same portrait-layout fixes and update feedback.

Install **v0.2.1-alpha.1** first to test portrait layout, then use **Check for update → Download and install** to upgrade to this build. After restart, About should show **v0.2.1-alpha.2**, and a new check should report that it is current.

Both releases are Pre-releases. Alpha builds receive Alpha updates only; stable builds continue to follow stable releases. Stable Latest remains v0.2.0.

## Manual install

The macOS arm64 DMG is also available for manual installation. Requires Apple Silicon and macOS 14 or later. The app uses ad-hoc signing; if macOS blocks first launch, allow it in **System Settings → Privacy & Security → Open Anyway**.

```sh
shasum -a 256 -c bardesk-0.2.1-alpha.2-macOS-arm64.dmg.sha256
```
