#!/usr/bin/env bash
# Runs in the `linux` image: Flutter bundle, AppImage and .deb.
set -euo pipefail

cp -R /src /tmp/src
cd /tmp/src/app

flutter pub get --enforce-lockfile
dart run tool/gen_i18n.dart
flutter build linux --release --no-pub

install -m 755 /backend/nsonline-core build/linux/x64/release/bundle/nsonline-core

cd ..
make package-linux SKIP_BUILD=1 DIST=/out

# Give the files back to the owner of the mounted folder (Linux hosts).
chown -R "$(stat -c %u:%g /out)" /out
