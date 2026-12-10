# Verified update catalogue

Public release metadata for bardesk update fallback. This branch contains no credentials. Entries are published only after the release assets have been recovered and verified.

Stable and Alpha versions remain separate. Each downloadable archive retains its matching checksum and the app verifies version, bundle identity and code signature before installation.

Clients resolve the latest update-feed commit through the public commit feed, then fetch releases.json by immutable commit ID so a cached branch URL cannot hide a newly verified release.
