This is a pre-release (alpha) build for testing, not a stable release.

- The in-app updater does not offer this release. People on a stable build will not see it, and "Check for Updates…" on an older build will not find it either. Install it manually.
- Alpha builds are not offered to each other either. Once the stable version is out, the updater will offer it as usual.
- It replaces the bardesk in Applications. To go back to the stable version, download the previous release from the Releases page and install it again.

Installation is the same as for a stable release: drag `bardesk.app` into Applications. The first launch is blocked by macOS; allow it in System Settings → Privacy & Security → Open Anyway.

Verify the download: `shasum -a 256 -c bardesk-<version>-macOS-arm64.dmg.sha256`
