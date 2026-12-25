**AI Quotas can now recover from a blocked Keychain entry.** The updated helper can display the macOS permission prompt in your login session. Before replacing a key, it checks that it can read the old entry. After saving, it checks that background refreshes can read the new key.

- If an existing source needs access, open its settings, leave the key field blank and click **Test connection**. Check the source and the requesting app (bardeskQuota) before allowing access. You may need to authorize each source once.
- If access still fails, enter your key and click **Verify and save key**. If the provider accepts the key but Keychain blocks the save or readback, choose **Verify and save separately**. All displays switch to the new entry only after verification. The original entry stays in Keychain.
- A provider waiting for authorization no longer holds up Codex or other providers. Codex credits and quota windows refresh together every 15 minutes by default, even when the weekly allowance is exhausted. The credits line shows the last successful check when space allows.

To upgrade from Alpha.6, enable **Include Alpha releases** and check for updates. From v0.2.5 or v0.2.6-alpha.2 and earlier, quit bardesk and replace the app in Applications using the DMG to switch signing identities.

Requires Apple Silicon and macOS 14 or later. This build is self-signed and has not been notarized by Apple.
