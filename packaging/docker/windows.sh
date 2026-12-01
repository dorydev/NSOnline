#!/usr/bin/env bash
# Runs in the `windows` image: the folder `flutter build windows --release`
# would produce, plus the backend. The installer is made by installer.sh.
set -euo pipefail

cp -R /src /tmp/src
cd /tmp/src/app
app="$PWD"
ephemeral="$app/windows/flutter/ephemeral"

flutter pub get --enforce-lockfile
dart run tool/gen_i18n.dart

# pub only creates these links on a Windows host.
python3 -I - <<'PY'
import json, pathlib
links = pathlib.Path("windows/flutter/ephemeral/.plugin_symlinks")
links.mkdir(parents=True, exist_ok=True)
for p in json.load(open(".flutter-plugins-dependencies"))["plugins"]["windows"]:
    link = links / p["name"]
    if not link.exists():
        link.symlink_to(p["path"])
PY

echo "==> Dart AOT and assets"
flutter assemble --no-version-check --output=build \
  -dTargetPlatform=windows-x64 -dBuildMode=release \
  -dTargetFile=lib/main.dart -dTreeShakeIcons=true \
  release_bundle_windows-x64_assets
mkdir -p build/native_assets/windows

# What `flutter build windows` writes for CMake. The re-entrant tool_backend.bat
# step has nothing left to do: assemble ran above.
tool=/tmp/flutter-shim/packages/flutter_tools/bin
mkdir -p "$tool"
printf '#!/bin/sh\nexit 0\n' > "$tool/tool_backend.bat"
chmod +x "$tool/tool_backend.bat"

full="$(sed -n 's/^version:[[:space:]]*\([^[:space:]]*\).*/\1/p' pubspec.yaml)"
IFS='.+' read -r major minor patch build <<<"$full"
cat > "$ephemeral/generated_config.cmake" <<CFG
set(FLUTTER_ROOT "/tmp/flutter-shim")
set(PROJECT_DIR "$app")
set(FLUTTER_VERSION "$full" PARENT_SCOPE)
set(FLUTTER_VERSION_MAJOR $major PARENT_SCOPE)
set(FLUTTER_VERSION_MINOR $minor PARENT_SCOPE)
set(FLUTTER_VERSION_PATCH $patch PARENT_SCOPE)
set(FLUTTER_VERSION_BUILD ${build:-0} PARENT_SCOPE)
list(APPEND FLUTTER_TOOL_ENVIRONMENT "PROJECT_DIR=$app")
CFG

echo "==> runner and plugins"
# In the container copy only: clang-cl rejects the quotes in /wd"4100", and it
# warns where MSVC does not, so /WX would fail on third-party plugins.
sed -i 's#/W4 /WX /wd"4100"#/W4 /wd4100#' windows/CMakeLists.txt
# llvm-rc doesn't take backslashes as separators on Linux.
sed -i 's#"resources\\\\app_icon.ico"#"resources/app_icon.ico"#' windows/runner/Runner.rc
x=/opt/xwin
export INCLUDE="$x/crt/include;$x/sdk/include/ucrt;$x/sdk/include/um;$x/sdk/include/shared;$x/sdk/include/winrt;$x/sdk/include/cppwinrt"
export LIB="$x/crt/lib/x86_64;$x/sdk/lib/ucrt/x86_64;$x/sdk/lib/um/x86_64"

bundle=/tmp/bundle
cmake -S windows -B /tmp/cmake -G Ninja \
  -DCMAKE_TOOLCHAIN_FILE=/scripts/windows-toolchain.cmake \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_POLICY_DEFAULT_CMP0091=NEW \
  -DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded \
  -DCMAKE_INSTALL_PREFIX="$bundle" \
  -DFLUTTER_TARGET_PLATFORM=windows-x64
cmake --build /tmp/cmake
cmake --install /tmp/cmake
install -m 755 /backend/nsonline-core.exe "$bundle/nsonline-core.exe"

echo "==> checking DLL dependencies"
for f in "$bundle"/*.exe "$bundle"/*.dll; do
  deps="$(llvm-readobj --coff-imports "$f" | sed -n 's/^ *Name: //p')"
  if grep -qiE '^(msvcp|vcruntime|concrt|ucrtbased)' <<<"$deps"; then
    echo "error: $(basename "$f") needs the VC++ redistributable" >&2
    exit 1
  fi
done

mkdir -p /out/bundle
cp -R "$bundle/." /out/bundle/

# Give the files back to the owner of the mounted folder (Linux hosts).
chown -R "$(stat -c %u:%g /out)" /out
