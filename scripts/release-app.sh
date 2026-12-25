#!/bin/bash
# 仅用于发行包。先检查发布机与精确标签，签名后再核对证书、身份要求、版本及源提交。
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ ${1:-} != "" && ${1:-} != --reuse ]] || (( $# > 1 )); then
  echo 'Usage: release-app.sh [--reuse]' >&2; exit 2
fi
if [[ -n "${GITHUB_ACTIONS:-}" ]]; then
  echo 'Release signing and packaging require the local publisher. Do not publish ad-hoc builds.' >&2
  exit 1
fi
tag=$(git describe --tags --exact-match HEAD)
git diff --quiet HEAD -- || { echo 'Refusing a modified release tree.' >&2; exit 1; }
if [ -n "$(git ls-files --others --exclude-standard)" ]; then
  echo 'Untracked files in release tree.' >&2; exit 1
fi
app="$PWD/build/bardesk.app"
if [[ ${1:-} != --reuse ]]; then
  signer=${BARDESK_RELEASE_SIGNER:-"$HOME/Library/Application Support/bardesk-signing/issuer"}
  if [[ "$signer" != /* || ! -x "$signer" ]]; then
    echo 'Provide a trusted local signer via BARDESK_RELEASE_SIGNER. No ad-hoc fallback.' >&2
    exit 1
  fi
  ./scripts/make-app.sh --release >/dev/null
  "$signer" "$app"
fi
mkdir -p .local
python3 -B - "$tag" "$(git rev-parse --short=8 HEAD)" "$app" <<'PY'
import runpy, sys
from pathlib import Path
sys.path.insert(0, str(Path("scripts").resolve()))
verify = runpy.run_path("scripts/verify-release-assets.py")
tag, rev, app = sys.argv[1:]
if not tag.startswith("v") or verify["expected_identity"](tag[1:])["signature"] != "self-signed":
    sys.exit("Expected a fixed-signature release tag")
verify["verify_app"](Path(app), tag[1:], rev)
print("Verified release identity for", tag, rev)
PY
