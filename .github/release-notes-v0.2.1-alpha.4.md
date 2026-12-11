## Compact widgets and update improvements

- Thermals & Power now defaults to one column. The 30-second power trend sits inside its dial, alongside temperature, fan speed and peak power; saved two-column layouts remain supported.
- Charts use the clock's visible size as a reference, with an 8% optical adjustment for the open CPU fan. Memory, battery and network keep their proportions. Narrow layouts reduce overlapping labels.
- Clock colons are vertically centered and have clearer spacing, including the large clock header.
- Alpha builds can offer newer stable releases as well as newer Alphas. Stable builds continue to ignore Alphas. The update window explains when installation will switch to the stable channel, and installation still requires confirmation.

## Install or update

Existing v0.2.1 Alpha.2 and Alpha.3 users can choose **Check for update → Download and install**. After restart, About should show **0.2.1-alpha.4**. Alpha.1 users with persistent API errors can install the DMG manually once.

For a first install, open the macOS arm64 DMG, drag bardesk.app into Applications and open the installed copy. The app uses ad-hoc signing. If macOS blocks first launch, open it once, then use **System Settings → Privacy & Security → Open Anyway** and confirm **Open**.

Requires Apple Silicon and macOS 14 or later. This is a **Pre-release**; stable Latest remains v0.2.0. Detailed English and Chinese installation and update steps are in the README.

```sh
shasum -a 256 -c bardesk-0.2.1-alpha.4-macOS-arm64.dmg.sha256
```
