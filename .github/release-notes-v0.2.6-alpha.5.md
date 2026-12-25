**Upgrading from Alpha.3 or Alpha.4?** Keep “Include Alpha releases” enabled and use Check for Updates. If you use v0.2.5 or v0.2.6-alpha.2 or earlier, quit bardesk and replace the app in Applications using the DMG. The older updater cannot accept the current signing identity.

**This is the first release with a separate Keychain helper for AI Quotas.** Your saved API keys stay in Keychain. If a source needs permission, open its settings, leave the key field blank and click **Test connection**. When macOS asks about the expected item, choose **Always Allow** to remember access for bardeskQuota. You may need to do this once per saved key.

- Background refresh now waits for you to authorize a key in Settings instead of interrupting you with a prompt.
- Ordinary app updates will keep the same helper. If the helper itself changes, macOS may request access again. Sign-ins managed by external CLIs such as Codex are unchanged.

Requires Apple Silicon and macOS 14 or later. This build is self-signed and has not been notarized by Apple.
