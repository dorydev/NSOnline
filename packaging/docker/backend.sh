#!/usr/bin/env bash
# Runs in the Go container, without network: the only step that can read .env.
#
# Usage: backend.sh <linux|windows>   (/src: sources, /out: output, /run/nsonline.env)
set -euo pipefail

os="$1"
exe=""
[[ "$os" == windows ]] && exe=.exe

cp -R /src /tmp/src
cd /tmp/src
version="$(sed -n 's/^version:[[:space:]]*\([^+[:space:]]*\).*/\1/p' app/pubspec.yaml)"

go run ./shared/i18n/cmd/i18ncheck shared/i18n
NSONLINE_ENV_FILE=/run/nsonline.env go generate ./backend/internal/secrets
CGO_ENABLED=0 GOOS="$os" GOARCH=amd64 go build -trimpath \
  -ldflags "-s -w -X nsonline/internal/version.Version=$version" \
  -o "/out/nsonline-core$exe" ./backend/cmd/nsonline
echo "built nsonline-core$exe $version"

# Give the files back to the owner of the mounted folder (Linux hosts).
chown -R "$(stat -c %u:%g /out)" /out
