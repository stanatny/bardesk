#!/usr/bin/env python3
"""生成已验收正式版与 Alpha 的备用更新目录；只有 --publish 才提交和推送 update-feed。"""

import argparse
import base64
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path
from urllib.parse import urlparse

sys.dont_write_bytecode = True
from release_identity import expected_identity, version_key


ROOT = Path(__file__).resolve().parents[1]
REPOSITORY = "stanatny/bardesk"
FEED_BRANCH = "update-feed"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def command(*arguments, cwd=ROOT):
    result = subprocess.run(arguments, cwd=cwd, capture_output=True, text=True)
    if result.returncode:
        raise RuntimeError(f"Command failed: {arguments[0]} ({result.returncode})\n{result.stderr.strip()}")
    return result.stdout


def gh(path):
    return json.loads(command("gh", "api", path))


def inside_local(path):
    path = path.expanduser().resolve()
    require(path.is_relative_to(ROOT / ".local"), "Working files must stay inside this repository's .local directory")
    return path


def verify_origin(path):
    origin = command("git", "remote", "get-url", "origin", cwd=path).strip()
    if origin.startswith("git@github.com:"):
        repository = origin.removeprefix("git@github.com:")
    else:
        parsed = urlparse(origin)
        require(parsed.hostname == "github.com", "Origin must be the expected GitHub repository")
        repository = parsed.path.lstrip("/")
    require(repository.rstrip("/").removesuffix(".git") == REPOSITORY, "Origin must be the bardesk GitHub repository")


def expected_assets(tag):
    version = tag.removeprefix("v")
    return {f"bardesk-{version}-macOS-arm64.{suffix}" for suffix in ("zip", "zip.sha256", "dmg", "dmg.sha256")}


def release_record(tag, alpha):
    version_key(tag, alpha)
    record = gh(f"repos/{REPOSITORY}/releases/tags/{tag}")
    require(record.get("tag_name") == tag and record.get("draft") is False and record.get("prerelease") is alpha,
            "Release tag, draft state or channel flag does not match")
    require(record.get("html_url") == f"https://github.com/{REPOSITORY}/releases/tag/{tag}", "Release repository URL does not match")
    assets = record.get("assets", [])
    names = expected_assets(tag)
    require(len(assets) == 4 and {asset.get("name") for asset in assets} == names, "Release must contain exactly four expected assets")
    for asset in assets:
        require(type(asset.get("size")) is int and asset["size"] > 0 and asset.get("state") == "uploaded", "Release asset is incomplete")
        require(asset.get("browser_download_url") == f"https://github.com/{REPOSITORY}/releases/download/{tag}/{asset['name']}",
                "Release asset download URL does not match the expected repository and tag")
    return record


def tag_commit(tag):
    result = command("git", "ls-remote", "--tags", "origin", f"refs/tags/{tag}", f"refs/tags/{tag}^{{}}")
    refs = dict(line.split()[::-1] for line in result.splitlines() if line.strip())
    commit = refs.get(f"refs/tags/{tag}^{{}}", refs.get(f"refs/tags/{tag}"))
    require(commit is not None and re.fullmatch(r"[0-9a-f]{40}", commit), "Remote release tag could not be resolved")
    return commit


def verify_report(path, record):
    path = inside_local(path)
    report = json.loads(path.read_text())
    version = record["tag_name"].removeprefix("v")
    require(report.get("success") is True and report.get("version") == version, "Verification report did not succeed for this release version")
    app = report.get("app", {})
    require(app.get("version") == version and app.get("buildVersion") == version,
            "Verification report's application versions do not match")
    require(app.get("bundleID") == "com.stanatny.bardesk" and app.get("architecture") == "arm64",
            "Verification report's application identity or architecture is invalid")
    identity = expected_identity(version)
    require(all(app.get(key) == value for key, value in identity.items()),
            "Verification report has the wrong release signing identity")
    if identity["signature"] == "self-signed":
        require(report.get("dmgApp") == app, "DMG and ZIP signing evidence does not match")
    expected = report.get("expectedSourceCommit", "")
    require(re.fullmatch(r"[0-9a-f]{8,40}", expected), "Verification report lacks a valid source revision")
    commit = tag_commit(record["tag_name"])
    require(commit.startswith(expected) and app.get("revision") == commit[:8], "Verification source revision differs from the remote tag")
    assets = report.get("assets", {})
    require(set(assets) == expected_assets(record["tag_name"]), "Verification report does not cover all four assets")
    for asset in record["assets"]:
        verified = assets[asset["name"]]
        digest = verified.get("sha256", "")
        require(re.fullmatch(r"[0-9a-f]{64}", digest) and verified.get("bytes") == asset["size"], "Verification asset size or checksum is invalid")
        require(asset.get("digest") == "sha256:" + digest, "Remote asset digest differs from the recovered and verified file")
    return {"version": version, "sourceCommit": commit, "report": str(path.relative_to(ROOT))}


def feed_record(record):
    return {
        "tag_name": record["tag_name"], "draft": False, "prerelease": record["prerelease"], "body": record.get("body") or "",
        "assets": [{"name": asset["name"], "size": asset["size"], "browser_download_url": asset["browser_download_url"]}
                   for asset in sorted(record["assets"], key=lambda asset: asset["name"])],
    }


def current_feed():
    content = gh(f"repos/{REPOSITORY}/contents/releases.json?ref={FEED_BRANCH}")
    require(content.get("encoding") == "base64", "Existing feed is not a normal repository file")
    records = json.loads(base64.b64decode(content["content"]))
    require(isinstance(records, list), "Existing feed is not a release list")
    return records


def same_assets(left, right):
    def signatures(record):
        return sorted((asset["name"], asset["size"], asset["browser_download_url"]) for asset in record.get("assets", []))
    return signatures(left) == signatures(right)


def common_git_dir(path):
    directory = Path(command("git", "rev-parse", "--git-common-dir", cwd=path).strip())
    return (path / directory).resolve() if not directory.is_absolute() else directory.resolve()


def publish(candidate, worktree, alpha_tag):
    worktree = inside_local(worktree)
    verify_origin(ROOT)
    command("git", "fetch", "--no-tags", "origin", f"refs/heads/{FEED_BRANCH}:refs/remotes/origin/{FEED_BRANCH}")
    if not worktree.exists():
        local = subprocess.run(["git", "show-ref", "--verify", "--quiet", f"refs/heads/{FEED_BRANCH}"], cwd=ROOT)
        if local.returncode == 1:
            command("git", "branch", FEED_BRANCH, f"origin/{FEED_BRANCH}")
        else:
            require(local.returncode == 0, "Could not inspect the local feed branch")
        command("git", "worktree", "add", str(worktree), FEED_BRANCH)
    require((worktree / ".git").is_file() and common_git_dir(worktree) == common_git_dir(ROOT), "Feed worktree is not owned by this repository")
    require(command("git", "symbolic-ref", "--short", "HEAD", cwd=worktree).strip() == FEED_BRANCH, "Feed worktree is on the wrong branch")
    verify_origin(worktree)
    require(not command("git", "status", "--porcelain", "--untracked-files=all", cwd=worktree).strip(), "Feed worktree has local changes; inspect them before publishing")
    command("git", "merge", "--ff-only", f"origin/{FEED_BRANCH}", cwd=worktree)
    head = command("git", "rev-parse", "HEAD", cwd=worktree).strip()
    remote = command("git", "rev-parse", f"origin/{FEED_BRANCH}", cwd=worktree).strip()
    require(head == remote, "Feed branch has unpublished commits; inspect them before publishing")
    previous = json.loads((worktree / "releases.json").read_text())
    # 拉取完成后再次校验单调递增，拒绝把别人刚发布的更高版本覆盖掉。
    for next_record in candidate:
        for old in previous:
            if old.get("prerelease") is next_record["prerelease"]:
                require(version_key(next_record["tag_name"]) >= version_key(old["tag_name"]), "Refusing to downgrade an existing update channel")
    payload = json.dumps(candidate, ensure_ascii=False, indent=2) + "\n"
    target = worktree / "releases.json"
    if target.read_text() != payload:
        target.write_text(payload)
        command("git", "add", "--", "releases.json", cwd=worktree)
        command("git", "commit", "-m", f"chore: publish verified catalogue through {alpha_tag}", cwd=worktree)
    commit = command("git", "rev-parse", "HEAD", cwd=worktree).strip()
    pushed = subprocess.run(["git", "push", "--set-upstream", "origin", FEED_BRANCH], cwd=worktree, capture_output=True, text=True)
    if pushed.returncode:
        # 连接中断不等于推送失败；先对账，不盲目重试写操作。
        remote_result = command("git", "ls-remote", "origin", f"refs/heads/{FEED_BRANCH}").split()
        require(remote_result and remote_result[0] == commit, "Feed push did not confirm this commit; inspect remote state before retrying")
    return commit


def require_new_outputs(output):
    report = output.with_name("publication.json")
    require(output != report, "Candidate path must differ from publication.json")
    for path in (output, report):
        require(not path.exists() and not path.is_symlink(), "Candidate or publication report already exists; choose a fresh output directory")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--alpha", required=True, help="Verified Alpha tag, including v prefix")
    parser.add_argument("--alpha-verification", required=True, type=Path, help="Successful verify-release-assets.py report")
    parser.add_argument("--stable", help="Stable tag; defaults to GitHub Latest and must match it")
    parser.add_argument("--stable-verification", type=Path, help="Required for fixed signing identities or a new stable version")
    parser.add_argument("--output", type=Path, help="Candidate releases.json path inside project .local")
    parser.add_argument("--worktree", type=Path, default=ROOT / ".local/update-feed-worktree")
    parser.add_argument("--publish", action="store_true", help="Commit and push the validated candidate; default only writes local candidate files")
    args = parser.parse_args()
    try:
        output = None
        if args.output:
            require(not args.output.expanduser().is_symlink(), "Candidate output must not be a symbolic link")
            output = inside_local(args.output)
            require_new_outputs(output)
        verify_origin(ROOT)
        latest = gh(f"repos/{REPOSITORY}/releases/latest")
        stable_tag = args.stable or latest.get("tag_name")
        require(stable_tag == latest.get("tag_name"), "Stable tag must match GitHub Latest")
        stable = release_record(stable_tag, False)
        alpha = release_record(args.alpha, True)
        alpha_proof = verify_report(args.alpha_verification, alpha)
        previous = current_feed()
        if args.stable_verification:
            stable_proof = verify_report(args.stable_verification, stable)
        else:
            # 旧目录只保留大小和 URL，不能证明资产的签名。固定证书的正式版必须对照验包报告。
            require(expected_identity(stable_tag.removeprefix("v"))["signature"] == "adhoc",
                    "A fixed-identity stable release requires --stable-verification")
            existing = next((record for record in previous if record.get("tag_name") == stable_tag and record.get("draft") is False and record.get("prerelease") is False), None)
            require(existing is not None and same_assets(existing, feed_record(stable)), "A new stable entry requires --stable-verification")
            stable_proof = {"version": stable_tag.removeprefix("v"), "proof": "unchanged assets in previously verified published feed"}
        candidate = [feed_record(stable), feed_record(alpha)]
        if output is not None:
            output.parent.mkdir(parents=True, exist_ok=True)
        else:
            directory = ROOT / ".local/update-feed-candidates"
            directory.mkdir(parents=True, exist_ok=True)
            output = Path(tempfile.mkdtemp(prefix="candidate-", dir=directory)) / "releases.json"
        require_new_outputs(output)
        with output.open("x", encoding="utf-8") as destination:
            destination.write(json.dumps(candidate, ensure_ascii=False, indent=2) + "\n")
        result = {"published": False, "candidate": str(output.relative_to(ROOT)), "stable": stable_proof, "alpha": alpha_proof}
        if args.publish:
            result["commit"] = publish(candidate, args.worktree, args.alpha)
            result["published"] = True
        with output.with_name("publication.json").open("x", encoding="utf-8") as destination:
            destination.write(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
        print(json.dumps(result, ensure_ascii=False, indent=2))
        return 0
    except Exception as error:
        print(f"publish-update-feed: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
