#!/usr/bin/env bash
# Assemble a Linux/Proton package for the no-mesh LARP patch.
#
# The patched larp.exe and its shaders are the upstream Windows release
# binaries (verified against that release's SHA256SUMS.txt); this script only
# adds the linux/ launcher layer and Linux documentation. No cross-compiling.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
REPO="${NOMESH_REPO:-cgz12345/larp-nomesh-patch}"
TAG=""
OUT="$ROOT/dist"
WINDOWS_ZIP=""
WORK=""

usage() {
  cat <<'EOF'
Usage: tools/package-linux.sh [options]

Build larp-nomesh-<tag>-linux.zip from a verified no-mesh Windows release.

Options:
  --tag <tag>           Release tag (default: latest release)
  --repo <owner/repo>   Release source (default: cgz12345/larp-nomesh-patch)
  --windows-zip <file>  Use a local Windows release zip instead of downloading
  --out <dir>           Output directory (default: ./dist)
  -h, --help            Show this help message

Environment: NOMESH_REPO (same as --repo).
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --tag)
      [[ $# -ge 2 ]] || { printf 'error: --tag requires a value\n' >&2; exit 1; }
      TAG="$2"; shift 2 ;;
    --repo)
      [[ $# -ge 2 ]] || { printf 'error: --repo requires a value\n' >&2; exit 1; }
      REPO="$2"; shift 2 ;;
    --windows-zip)
      [[ $# -ge 2 ]] || { printf 'error: --windows-zip requires a value\n' >&2; exit 1; }
      WINDOWS_ZIP="$(cd "$(dirname "$2")" && pwd -P)/$(basename "$2")"; shift 2 ;;
    --out)
      [[ $# -ge 2 ]] || { printf 'error: --out requires a value\n' >&2; exit 1; }
      OUT="$2"; shift 2 ;;
    -h|--help)
      usage; exit 0 ;;
    *)
      printf 'error: unknown option: %s\n' "$1" >&2; usage >&2; exit 1 ;;
  esac
done

for tool in unzip zip sha256sum curl; do
  command -v "$tool" >/dev/null 2>&1 || { printf 'error: %s is required\n' "$tool" >&2; exit 1; }
done

[[ -d "$ROOT/linux" && -f "$ROOT/linux/run.sh" ]] || {
  printf 'error: linux/run.sh not found in %s\n' "$ROOT" >&2; exit 1;
}

WORK="$(mktemp -d)"
cleanup() { [[ -n "$WORK" ]] && rm -rf "$WORK"; }
trap cleanup EXIT

mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd -P)"

api() {
  curl -fsSL -H 'Accept: application/vnd.github+json' "$1"
}

if [[ -n "$WINDOWS_ZIP" ]]; then
  [[ -f "$WINDOWS_ZIP" ]] || { printf 'error: no such zip: %s\n' "$WINDOWS_ZIP" >&2; exit 1; }
  cp "$WINDOWS_ZIP" "$WORK/windows.zip"
  WINDOWS_NAME="windows.zip"
  SOURCE_DESC="local zip: $WINDOWS_ZIP"
  RELEASE_TAG="${TAG:-local}"
  UPSTREAM_SHA="$(sha256sum "$WINDOWS_ZIP" | awk '{print $1}')"
  COMMIT="local"
else
  if [[ -z "$TAG" ]]; then
    TAG="$(api "https://api.github.com/repos/$REPO/releases/latest" |
      sed -n 's/^[[:space:]]*"tag_name":[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)"
    [[ -n "$TAG" ]] || { printf 'error: could not find the latest release of %s\n' "$REPO" >&2; exit 1; }
  fi
  RELEASE_TAG="$TAG"
  release_json="$WORK/release.json"
  api "https://api.github.com/repos/$REPO/releases/tags/$TAG" > "$release_json"
  WINDOWS_NAME="$(python3 - "$release_json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
names = [a["name"] for a in d.get("assets", []) if a["name"].endswith("-win64.zip")]
if not names:
    sys.exit("error: release has no *-win64.zip asset")
print(sorted(names)[-1])
PY
)"
  COMMIT="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("target_commitish","unknown"))' "$release_json")"

  printf 'Downloading %s from %s %s...\n' "$WINDOWS_NAME" "$REPO" "$TAG"
  curl -fsSL -o "$WORK/$WINDOWS_NAME" \
    "https://github.com/$REPO/releases/download/$TAG/$WINDOWS_NAME"
  curl -fsSL -o "$WORK/SHA256SUMS.txt" \
    "https://github.com/$REPO/releases/download/$TAG/SHA256SUMS.txt"

  expected="$(awk -v name="$WINDOWS_NAME" '$2 == name || $2 == "*"name {print $1; exit}' "$WORK/SHA256SUMS.txt")"
  [[ -n "$expected" ]] || { printf 'error: no checksum for %s in SHA256SUMS.txt\n' "$WINDOWS_NAME" >&2; exit 1; }
  (cd "$WORK" && printf '%s  %s\n' "$expected" "$WINDOWS_NAME" | sha256sum -c -)
  UPSTREAM_SHA="$expected"
  SOURCE_DESC="https://github.com/$REPO/releases/tag/$TAG ($WINDOWS_NAME)"
fi

STAGE="$WORK/stage/larp-nomesh-linux"
mkdir -p "$STAGE"
unzip -q "$WORK/$WINDOWS_NAME" -d "$STAGE"
cp -R "$ROOT/linux" "$STAGE/linux"
cp "$ROOT/linux/README-LINUX.md" "$STAGE/README-LINUX.md"
chmod +x "$STAGE"/linux/*.sh

cat > "$STAGE/LINUX-BUILD.txt" <<EOF
No-mesh LARP Linux package
Release:        $RELEASE_TAG
Binaries from:  $SOURCE_DESC
Upstream SHA256 of the Windows zip: $UPSTREAM_SHA
Upstream commit: $COMMIT
Linux launcher: $(git -C "$ROOT" describe --always --dirty 2>/dev/null || echo local)
Built:          $(date -u '+%Y-%m-%dT%H:%M:%SZ')

The Windows binaries are unmodified; only linux/ and README-LINUX.md were added.
See linux/README-LINUX.md for setup and known limitations.
EOF

required=(
  larp.exe
  shader-replace/no-ray
  shader-replace/heap-2097152
  D3D12/D3D12Core.dll
  fidelityfx/amd_fidelityfx_loader_dx12.dll
  dittosr/amd_fidelityfx_dx12.dll
  linux/run.sh
  linux/setup.sh
  linux/common.sh
  linux/config.example.env
  README-LINUX.md
  LINUX-BUILD.txt
)
for rel in "${required[@]}"; do
  [[ -e "$STAGE/$rel" ]] || { printf 'error: packaged file missing: %s\n' "$rel" >&2; exit 1; }
done

ZIP_NAME="larp-nomesh-$RELEASE_TAG-linux.zip"
ZIP_PATH="$OUT/$ZIP_NAME"
rm -f "$ZIP_PATH"
(cd "$STAGE" && zip -qr "$ZIP_PATH" .)
unzip -tqq "$ZIP_PATH"

(cd "$OUT" && sha256sum "$ZIP_NAME" > SHA256SUMS.txt)
printf 'Built %s\n' "$ZIP_PATH"
printf 'SHA256: %s\n' "$(sha256sum "$ZIP_PATH" | awk '{print $1}')"
printf 'Verify in the output directory: sha256sum -c SHA256SUMS.txt\n'
