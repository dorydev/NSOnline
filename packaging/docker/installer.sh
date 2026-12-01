#!/usr/bin/env bash
# Runs in the `installer` image: Inno Setup under Wine.
set -euo pipefail

version="$(sed -n 's/^version:[[:space:]]*\([^+[:space:]]*\).*/\1/p' /src/app/pubspec.yaml)"
wine 'C:\inno\ISCC.exe' \
  "/DAppVersion=$version" '/DBuildDir=Z:\out\bundle' '/OZ:\out' \
  'Z:\src\packaging\windows\nsonline.iss'
wineserver -w
test -f "/out/NSOnline-$version-windows-x64-setup.exe"

# Give the files back to the owner of the mounted folder (Linux hosts).
chown -R "$(stat -c %u:%g /out)" /out
