#!/usr/bin/env bash
# Build the Linux and Windows release artifacts with Docker
# (macOS or Linux host; arm64 needs amd64 and 386 emulation, built into Docker Desktop).
#
# Usage: packaging/docker/build.sh [linux] [windows]   (default: both)
#   REF=<git ref>              what to build (default: HEAD; uncommitted changes are ignored)
#   NSONLINE_ENV_FILE=<path>   .env to embed (default: <repo>/.env)
#   ACCEPT_MSVC_LICENSE=yes    needed for windows: you accept Microsoft's license
#     https://visualstudio.microsoft.com/license-terms/vs2022-ga-diagnosticbuildtools/
#
# Writes to dist/. Never commits, tags or uploads anything.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
DIST="$ROOT/dist"
REF="${REF:-HEAD}"
ENV_FILE="${NSONLINE_ENV_FILE:-$ROOT/.env}"
GO_IMAGE="golang:1.27.3-bookworm@sha256:dc0963f32053e4bc451d24d87e3892d42d01021b61f093e98eb95c0352bb84b0"

die() { echo "error: $*" >&2; exit 1; }

targets=("$@")
(( ${#targets[@]} )) || targets=(linux windows)
for t in "${targets[@]}"; do
  [[ "$t" == linux || "$t" == windows ]] || die "unknown target $t (linux or windows)"
  if [[ "$t" == windows && "${ACCEPT_MSVC_LICENSE:-}" != yes ]]; then
    die "windows needs ACCEPT_MSVC_LICENSE=yes, see the top of $0"
  fi
done

docker info >/dev/null 2>&1 || die "Docker is not running"
[[ -f "$ENV_FILE" ]] || die "$ENV_FILE not found (see CONTRIBUTING.md, section 'Secrets')"
ENV_FILE="$(cd "$(dirname "$ENV_FILE")" && pwd)/$(basename "$ENV_FILE")"
commit="$(git -C "$ROOT" rev-parse --verify "$REF^{commit}")"

mkdir -p "$ROOT/build/docker" "$DIST"
work="$(mktemp -d "$ROOT/build/docker/run.XXXXXX")"
trap 'rm -rf "$work"' EXIT
mkdir "$work/src"
git -C "$ROOT" archive "$commit" | tar -x -C "$work/src"
echo "==> building $commit"

for t in "${targets[@]}"; do
  mkdir -p "$work/$t/backend" "$work/$t/out"

  echo "==> $t: backend"
  docker run --rm --network none \
    -e GOTOOLCHAIN=local -e GOPROXY=off \
    -v "$work/src:/src:ro" \
    -v "$HERE:/scripts:ro" \
    -v "$ENV_FILE:/run/nsonline.env:ro" \
    -v "$work/$t/backend:/out" \
    "$GO_IMAGE" bash /scripts/backend.sh "$t"

  echo "==> $t: toolchain image"
  args=(--platform linux/amd64 --target "$t" -t "nsonline-build:$t")
  if [[ "$t" == windows ]]; then
    args+=(--build-arg "ACCEPT_MSVC_LICENSE=${ACCEPT_MSVC_LICENSE:-}")
  fi
  docker build "${args[@]}" "$HERE"

  echo "==> $t: app and packages"
  docker run --rm --init --platform linux/amd64 \
    -v "$work/src:/src:ro" \
    -v "$HERE:/scripts:ro" \
    -v "$work/$t/backend:/backend:ro" \
    -v "$work/$t/out:/out" \
    -v "nsonline-pub-$t:/root/.pub-cache" \
    "nsonline-build:$t" bash "/scripts/$t.sh"

  if [[ "$t" == windows ]]; then
    echo "==> windows: installer"
    docker build --platform linux/386 --target installer -t nsonline-build:installer "$HERE"
    docker run --rm --init --network none --platform linux/386 \
      -v "$work/src:/src:ro" \
      -v "$HERE:/scripts:ro" \
      -v "$work/$t/out:/out" \
      nsonline-build:installer bash /scripts/installer.sh
  fi

  cp -f "$work/$t/out/NSOnline-"* "$DIST/"
done

version="$(sed -n 's/^version:[[:space:]]*\([^+[:space:]]*\).*/\1/p' "$work/src/app/pubspec.yaml")"
"$ROOT/scripts/checksums.sh" "$DIST" "$version"
