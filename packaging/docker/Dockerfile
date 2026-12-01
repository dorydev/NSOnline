# syntax=docker/dockerfile:1
# Release toolchains, driven by packaging/docker/build.sh. The images contain
# neither sources nor secrets. To bump a tool, change its version and SHA-256.

# 22.04 sets the glibc floor (2.35) of the Linux packages; it has webkit2gtk 4.1.
FROM --platform=linux/amd64 ubuntu:22.04@sha256:f64b2ffc2f10ab8f8505aa56b2664bd846cbb9df87c7e2532e30f7667021c0e6 AS flutter
ENV DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      ca-certificates curl git unzip xz-utils zip file make python3 \
      clang cmake ninja-build pkg-config libstdc++-12-dev \
 && rm -rf /var/lib/apt/lists/*

ARG FLUTTER_VERSION=3.50.1
ARG FLUTTER_SHA256=4ad17fc8462fbcef2ba19ff4a78c0a16b7147fde1add8578e267ea62cdb92678
RUN curl -fsSL --retry 3 -o /tmp/flutter.tar.xz \
      "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz" \
 && echo "${FLUTTER_SHA256}  /tmp/flutter.tar.xz" | sha256sum -c - \
 && tar -xJf /tmp/flutter.tar.xz -C /opt --no-same-owner \
 && rm /tmp/flutter.tar.xz
ENV PATH=/opt/flutter/bin:$PATH FLUTTER_SUPPRESS_ANALYTICS=true
RUN git config --global --add safe.directory /opt/flutter \
 && flutter config --no-analytics >/dev/null \
 && flutter --version


FROM flutter AS linux
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      libgtk-3-dev libwebkit2gtk-4.1-dev libayatana-appindicator3-dev libnotify-dev dpkg \
 && rm -rf /var/lib/apt/lists/* \
 && flutter precache --linux

# Rosetta and qemu-user refuse the AppImage magic in the ELF header, so
# appimagetool is extracted once from a copy with that magic cleared.
ARG APPIMAGETOOL_SHA256=ed4ce84f0d9caff66f50bcca6ff6f35aae54ce8135408b3fa33abfc3cb384eb0
ARG RUNTIME_SHA256=2fca8b443c92510f1483a883f60061ad09b46b978b2631c807cd873a47ec260d
RUN mkdir /opt/appimage && cd /opt/appimage \
 && curl -fsSL --retry 3 -o tool https://github.com/AppImage/appimagetool/releases/download/1.9.1/appimagetool-x86_64.AppImage \
 && curl -fsSL --retry 3 -o runtime-x86_64 https://github.com/AppImage/type2-runtime/releases/download/20251108/runtime-x86_64 \
 && echo "${APPIMAGETOOL_SHA256}  tool" | sha256sum -c - \
 && echo "${RUNTIME_SHA256}  runtime-x86_64" | sha256sum -c - \
 && dd if=/dev/zero of=tool bs=1 seek=8 count=3 conv=notrunc status=none \
 && chmod +x tool && ./tool --appimage-extract >/dev/null && rm tool \
 && chmod -R a+rX /opt/appimage
ENV APPIMAGETOOL=/opt/appimage/squashfs-root/AppRun APPIMAGE_RUNTIME_FILE=/opt/appimage/runtime-x86_64


# Flutter cannot cross-build for Windows, so this stage provides what it lacks:
# clang-cl + lld-link for the runner and plugins, the MSVC runtime and Windows
# SDK (xwin), and Wine to run the official Windows gen_snapshot.exe.
# The image holds Microsoft's SDK: keep it local, never push it to a registry.
FROM --platform=linux/amd64 ubuntu:24.04@sha256:9c7f200c07e3d4a03e7249d2c16bf66a51120fb876aa2242cf31451412543289 AS windows
ENV DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8
ARG ACCEPT_MSVC_LICENSE=
RUN [ "$ACCEPT_MSVC_LICENSE" = yes ] || { echo "ACCEPT_MSVC_LICENSE=yes is required" >&2; exit 1; }
# clang 19+ is required by the current MSVC STL.
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      ca-certificates curl git unzip xz-utils zip file python3 \
      clang-20 clang-tools-20 lld-20 llvm-20 cmake ninja-build wine64 \
 && rm -rf /var/lib/apt/lists/*

ARG XWIN_SHA256=d870eb4b2f390878af6da1ccd3cf321d22fcb72720984853b4be732ae597fc88
RUN mkdir /tmp/xwin && cd /tmp/xwin \
 && curl -fsSL --retry 3 -o xwin.tgz https://github.com/Jake-Shadle/xwin/releases/download/0.10.0/xwin-0.10.0-x86_64-unknown-linux-musl.tar.gz \
 && echo "${XWIN_SHA256}  xwin.tgz" | sha256sum -c - \
 && tar -xzf xwin.tgz --strip-components=1 --no-same-owner \
 && ./xwin --accept-license --manifest-version 17 --cache-dir /tmp/xwin/cache splat --output /opt/xwin \
 && cd / && rm -rf /tmp/xwin

COPY --from=flutter /opt/flutter /opt/flutter
ENV PATH=/opt/flutter/bin:/usr/lib/llvm-20/bin:/usr/lib/wine:$PATH \
    FLUTTER_SUPPRESS_ANALYTICS=true WINEDEBUG=-all
RUN git config --global --add safe.directory /opt/flutter \
 && flutter config --no-analytics --enable-windows-desktop >/dev/null \
 && flutter precache --linux

# Engine of Flutter 3.50.1: change these four values with FLUTTER_VERSION.
ARG ENGINE=4d35714800b9266b6693a58e1225ecd7e9e45ed7
ARG ENGINE_SHA256=e83516fbb24ac63df68c7a422e2dcce66d6e741ceb5c0ce3d6c293fe814ed50b
ARG ARTIFACTS_SHA256=114ee9563f7faa96bd352ae9cc94f3ce8dc6c0a1e56bdae38653cfd26e91f8e0
ARG WRAPPER_SHA256=6e9f434b0d37e0be667f0db608c7fb5e1156a78ce891f14956e50d572ccbdd3a
RUN test "$(cat /opt/flutter/bin/cache/engine.stamp)" = "$ENGINE" \
 && base="https://storage.googleapis.com/flutter_infra_release/flutter/$ENGINE" \
 && dir=/opt/flutter/bin/cache/artifacts/engine \
 && curl -fsSL --retry 3 -o /tmp/engine.zip "$base/windows-x64-release/windows-x64-flutter.zip" \
 && curl -fsSL --retry 3 -o /tmp/wrapper.zip "$base/windows-x64/flutter-cpp-client-wrapper.zip" \
 && curl -fsSL --retry 3 -o /tmp/artifacts.zip "$base/windows-x64/artifacts.zip" \
 && echo "${ARTIFACTS_SHA256}  /tmp/artifacts.zip" | sha256sum -c - \
 && echo "${ENGINE_SHA256}  /tmp/engine.zip" | sha256sum -c - \
 && echo "${WRAPPER_SHA256}  /tmp/wrapper.zip" | sha256sum -c - \
 && mkdir -p "$dir/windows-x64-release" "$dir/windows-x64" \
 && unzip -q /tmp/engine.zip -d "$dir/windows-x64-release" \
 && unzip -qo /tmp/wrapper.zip -d "$dir/windows-x64" \
 && unzip -qo /tmp/artifacts.zip icudtl.dat -d "$dir/windows-x64" \
 && rm /tmp/engine.zip /tmp/wrapper.zip /tmp/artifacts.zip \
 && printf '#!/bin/sh\nexec wine64 "$(dirname "$0")/gen_snapshot.exe" "$@"\n' > "$dir/windows-x64-release/gen_snapshot" \
 && chmod +x "$dir/windows-x64-release/gen_snapshot" \
 && "$dir/windows-x64-release/gen_snapshot" --version

# Dart build hooks ask vswhere for Visual Studio and abort without it. None of
# this app's hooks compiles C for Windows, so report "no compiler" instead.
RUN f=/opt/flutter/packages/flutter_tools/lib/src/isolated/native_assets/targets.dart \
 && old='await cCompilerConfigWindows(throwIfNotFound: mustMatchAppBuild)' \
 && grep -qF "$old" "$f" \
 && sed -i "s/$old/null/" "$f" \
 && rm /opt/flutter/bin/cache/flutter_tools.snapshot \
 && flutter --version


# Inno Setup 6 is 32-bit and Rosetta has no 32-bit support: separate i386 image.
FROM --platform=linux/386 debian:bookworm-slim@sha256:734a72b3d6142a71993b4bc580ca01d8ca687f77a2c422d96a961d3376b179bc AS installer
ENV DEBIAN_FRONTEND=noninteractive WINEDEBUG=-all
RUN apt-get update \
 && apt-get install -y --no-install-recommends wine wine32 xvfb xauth ca-certificates curl \
 && rm -rf /var/lib/apt/lists/*
ARG INNO_SHA256=a549929319f9120716677c685535ca4671e4b937b5fdc87e2585f32d8eb30e8c
RUN cd /tmp \
 && curl -fsSL --retry 3 -o inno.exe https://github.com/jrsoftware/issrc/releases/download/is-6_7_4/innosetup-6.7.4.exe \
 && echo "${INNO_SHA256}  inno.exe" | sha256sum -c - \
 && xvfb-run -a wine inno.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /ALLUSERS '/DIR=C:\inno' \
 && wineserver -w \
 && test -f /root/.wine/drive_c/inno/ISCC.exe \
 && rm inno.exe
