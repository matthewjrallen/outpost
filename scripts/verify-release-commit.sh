#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

commit=$(git rev-parse "${1:?Pass the merged release commit}^{commit}")
tag=${2:?Pass the release tag}
[[ "$tag" =~ ^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]
git rev-list --first-parent origin/main | grep -Fx "$commit" >/dev/null

python3 - "$commit" "${tag#v}" <<'PY'
import plistlib
import subprocess
import sys

commit, version = sys.argv[1:]

def read(revision):
    return plistlib.loads(subprocess.check_output(
        ["git", "show", f"{revision}:Resources/Info.plist"]
    ))

current = read(commit)
parent = commit + "^1"
if subprocess.run(["git", "cat-file", "-e", f"{parent}:Resources/Info.plist"], capture_output=True).returncode:
    previous = {"CFBundleShortVersionString": "0.0.0", "CFBundleVersion": "0"}
else:
    previous = read(parent)
    for key in ("CFBundleIdentifier", "SUFeedURL", "SUPublicEDKey"):
        if previous[key] != current[key]:
            raise SystemExit(f"Changed release identity: {key}")
release = current["CFBundleShortVersionString"]
old_release = previous["CFBundleShortVersionString"]
parse_version = lambda text: tuple(map(int, text.split(".")))
if release != version or parse_version(release) <= parse_version(old_release) or (
    int(current["CFBundleVersion"]) <= int(previous["CFBundleVersion"])
):
    raise SystemExit("The reviewed main commit must introduce the matching version and a higher build.")
for extension in ("md", "html"):
    subprocess.run(["git", "cat-file", "-e", f"{commit}:docs/releases/{version}.{extension}"], check=True)
PY
