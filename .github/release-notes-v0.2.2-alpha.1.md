## Screen controls and launch at login

- Put **Reselect Screen…** at the top of **Screens**, separated from the display list.
- Hide the dashboard when its selected display disconnects, without automatically opening the screen picker. Keep the previous selection until another display is chosen. Reconnecting the selected display keeps the dashboard hidden until you show it manually.
- Keep the screen picker above the dashboard so the picker remains reachable.
- Provide **Launch at login** in the main menu and **General**. It starts off when the system login item is disabled and respects an existing system choice. First launch and upgrades do not automatically register a login item.

## Install or update

This Pre-release is built from commit `4b44eca8` on the development branch. Stable v0.2.1 remains Latest and stable installations do not offer Alpha updates. To try this Alpha from stable, quit bardesk and install the DMG manually. Compatible Alpha clients can check for a newer Alpha and confirm **Download and install**.

Open the macOS arm64 DMG and drag bardesk.app into Applications. The app uses ad-hoc signing; if macOS blocks first launch, open it once, then use **System Settings → Privacy & Security → Open Anyway** and confirm **Open**.

Requires Apple Silicon and macOS 14 or later.

```sh
shasum -a 256 -c bardesk-0.2.2-alpha.1-macOS-arm64.dmg.sha256
```
