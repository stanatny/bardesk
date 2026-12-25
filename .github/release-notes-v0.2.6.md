**Upgrading from v0.2.5 or earlier, or v0.2.6 Alpha 1–2?** Quit bardesk and replace the app in Applications using the DMG once. These versions can detect an update but cannot install it across the signing change. From v0.2.6 Alpha 3–7, use **Check for update**. You can install the stable release with **Include Alpha releases** turned off.

### What's new

- English and Simplified Chinese layouts keep long readings, dates and reset times legible on narrow, wide and portrait displays. Wallpaper previews match your display or custom canvas.
- In AI Quotas, click the left half to go back or the right half to go forward. Turning pages uses cached data. GLM labels estimated values once per source. Codex shows remaining credits when available, even if the weekly allowance runs out.
- Each provider refreshes independently, every 15 minutes by default. A provider waiting for permission no longer blocks the others.
- Future Alpha updates require an explicit opt-in, even on an Alpha build. Your saved choice carries over. Turning it off still allows newer stable releases.

### Saved keys

The quota helper may request access for each source. If a source cannot refresh, open its settings, leave the key field blank and click **Test connection**. Verify the source and requesting app (bardeskQuota) before allowing access. If Keychain blocks an existing entry, enter your key and use **Verify and save separately** when offered. The new entry must pass a readback check before bardesk switches to it.

Requires Apple Silicon and macOS 14 or later. The app is self-signed and has not been notarized by Apple.
