## What's new in bardesk 0.2.2

- **Preview wallpapers before applying.** Browse 20 still wallpapers and 10 dynamic scenes under **Settings → Background & Screen**. Search, filter and page through results without changing your display. Select **Set wallpaper** to apply your choice. The Background menu still offers quick switching.
- **Manage each rotation separately.** Edit a selection across pages, choose shuffle or sequential playback, and adjust the still-image crossfade. Pinning a wallpaper keeps your rotation list for later.
- **Get to settings faster.** Settings (⌘,) opens on General, followed by Widget Layout and Background & Screen. Launch at login is opt-in.
- **Reconnect displays on your terms.** Screens puts Reselect Screen first. The picker stays above the dashboard. Disconnecting the selected display hides the dashboard. Reconnecting restores the selection unless you chose another display, and the dashboard stays hidden until you show it.
- **Read power and battery status at a glance.** Thermals & Power shows the last 30 seconds of system power, with the newest reading on the right. The battery gauge uses a plug for external power without charging, a bolt for charging, a down arrow for battery power and a full battery icon for a completed charge.

## Install or update

On v0.2.1 or any v0.2.2 Alpha, choose **Check for update** and confirm **Download and install**. Updating from Alpha moves you to the stable channel. Stable builds only offer newer stable releases.

For a new installation, download the DMG and drag bardesk.app to Applications. A ZIP is also available. Requires an Apple Silicon Mac running macOS 14 or later. The app is ad-hoc signed and has not been notarized. If macOS blocks first launch, verify your download before using **System Settings → Privacy & Security → Open Anyway**.

To check the downloaded DMG, save its matching checksum file in the same folder and run

```sh
shasum -a 256 -c bardesk-0.2.2-macOS-arm64.dmg.sha256
```
