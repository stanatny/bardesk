## Compact widgets and clearer updates

This stable release carries the dashboard and update behavior approved in v0.2.1-alpha.4.

- Eight widgets, with Power History integrated into Thermals & Power. Its 30-second trend stays inside the dial; the widget defaults to one column and preserves saved two-column settings.
- Charts are balanced against the clock's visible size, with an optical adjustment for the open CPU fan. Portrait layouts constrain the grid and reduce redundant labels.
- Clock colons are vertically centered with clearer spacing, including the regular-layout header.
- Manual update checks show progress, current / available versions and errors. A verified fallback catalogue handles failed API requests. Download and installation require confirmation.
- Stable installations only offer newer stable releases. Alpha.4 can offer this stable release and explains that future checks will then follow the stable channel.

## Install or update

Stable v0.2.0 users can choose **Check for update** and then use the update entry in the menu. Its older checker reports status in **General**. v0.2.1-alpha.4 users can choose **Check for update → Download and install**; after restart, About should show **0.2.1**.

Earlier v0.2.1 Alphas (1–3) only offer Alpha releases. To move directly to stable, quit bardesk and install this DMG manually once. v0.1.x users also need a manual installation.

For a first install, open the macOS arm64 DMG, drag bardesk.app into Applications and open the installed copy. The app uses ad-hoc signing. If macOS blocks first launch, try opening it once, then use **System Settings → Privacy & Security → Open Anyway** and confirm **Open**.

Requires Apple Silicon and macOS 14 or later. English and Chinese installation and update steps are in the README.

```sh
shasum -a 256 -c bardesk-0.2.1-macOS-arm64.dmg.sha256
```
