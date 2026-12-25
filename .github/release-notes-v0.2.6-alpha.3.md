**One-time manual install required when coming from v0.2.5 or v0.2.6-alpha.2 and earlier.** The old updater will reject the new signature. Quit bardesk, download the DMG below, replace bardesk in Applications, and open the installed copy. Keep your settings and saved keys.

- bardesk now uses a consistent signing certificate across releases. macOS may ask once more for each key saved by bardesk. After verifying the app and the item, choose Always Allow to keep that permission for future builds signed with this identity. External clients such as Codex CLI manage their own credentials.
- Updates verify the signing certificate and application identity, then recheck both apps immediately before replacement.
- Codex shows remaining credits below the quota when available. Hide amounts also hides credits. No extra requests are needed.

Requires Apple Silicon and macOS 14 or later. This build is self-signed and has not been notarized by Apple. If macOS blocks the first launch, verify the download before using System Settings → Privacy & Security → Open Anyway for bardesk.
