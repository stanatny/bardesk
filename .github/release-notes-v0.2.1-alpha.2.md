## Update-channel repair baseline

This build keeps the portrait-layout and update-feedback features from Alpha.1 and adds a fallback update catalogue for networks where the GitHub API request is rejected or unavailable. The fallback contains only verified public releases and needs no user token. Alpha and stable channels remain separate; installation still requires user confirmation and the same checksum, bundle, version and signature checks.

HTTP 403 is now distinguished from confirmed API rate limits. If neither source is reachable, the result window gives a clear reason and retry guidance. A 403 screenshot alone does not establish that rate limiting caused the failure.

## Acceptance sequence

If Alpha.1 cannot check for updates on your network, install **v0.2.1-alpha.2** manually once. Then use **Check for update → Download and install** to move to **v0.2.1-alpha.3**, which merges the duplicate Thermals & Power and Power History widgets. This Alpha.2 baseline intentionally retains those two widgets so the upgrade demonstrates their migration.

Both are Pre-releases; stable Latest remains v0.2.0.

## Install

Download the macOS arm64 DMG and drag bardesk.app into Applications. Requires Apple Silicon and macOS 14 or later. The app uses ad-hoc signing; if macOS blocks first launch, allow it in System Settings → Privacy & Security → Open Anyway.

```sh
shasum -a 256 -c bardesk-0.2.1-alpha.2-macOS-arm64.dmg.sha256
```

## Build provenance

The hosted macOS runner could not be acquired and its job ended before any build step. This acceptance baseline was built locally with the same project packaging scripts, then downloaded from this Release and verified for checksums, version, source revision, arm64 architecture, icons and strict ad-hoc signing. The incomplete hosted job must not be rerun over these published assets.
