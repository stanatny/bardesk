**Alpha updates are now opt-in on every installation.** Even if you run an Alpha, bardesk offers only newer stable versions unless you explicitly enable **Include Alpha releases**. You can still upgrade from an Alpha to the stable release of the same version. When enabled, the highest eligible stable or Alpha version wins.

- Change the option in **Settings → General → Software Update** or in the update window. Manual and automatic checks use the same preference. Changing it immediately filters the last successful results.
- Your saved choice carries over. If Alpha.5 checked the box automatically and you want to keep receiving Alphas, turn it off and back on once to save your choice.
- AI Quotas now requests Keychain access once per connected source if the helper cannot read its saved key silently. The helper is unchanged from Alpha.5. If prompted, check the source and the requesting app (bardeskQuota) before choosing **Always Allow**. You may see one prompt for each previously saved key.
- If you decline, automatic checks will not keep prompting. To try again, open the source in Settings, leave the key field blank and click **Test connection**. Look for a quota reading to confirm access.

**Upgrading from v0.2.5 or v0.2.6-alpha.2 and earlier?** Quit bardesk and replace the app in Applications using the DMG. Those versions cannot accept the current signing identity in the updater.

Requires Apple Silicon and macOS 14 or later. This build is self-signed and has not been notarized by Apple.
