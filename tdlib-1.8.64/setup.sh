#!/bin/bash
# Prepare the rebuild of Swiftgram/TDLibFramework 1.8.64-49b3bcbb (the TDLib package Telegram's Apple Watch app links):
#  - the source at the CI runner's path (the path ends up in the objects),
#  - GNU gperf 3.3 built into tools/gperf (the CI image had Homebrew gperf 3.3),
#  - the released package to compare with (the zip Telegram's build pins by checksum).
# Needs: Xcode 16.4 at /Applications/Xcode_16.4.app, CMake 4.3.x on PATH, git, curl. Writes /Users/runner (sudo once).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
R=/Users/runner/work/TDLibFramework/TDLibFramework
SOURCE_COMMIT=8262abf1227a144c678ab706c8da70cfe6e26db9   # the commit the release was built from (CI run 25551639684, 2026-05-08)
TD_COMMIT=49b3bcbb6bfebf2ed44dd9f25102d2e1a94a58c4
RELEASE_URL=https://github.com/Swiftgram/TDLibFramework/releases/download/1.8.64-49b3bcbb/TDLibFramework.zip
RELEASE_SHA256=ce572346bfd91f7002018ee14dc9e0a627667952eafae036b0a1b122d44e90a1   # Package.swift at the 1.8.64-49b3bcbb tag
GPERF_URL=https://ftp.gnu.org/gnu/gperf/gperf-3.3.tar.gz
GPERF_SHA256=fd87e0aba7e43ae054837afd6cd4db03a3f2693deb3619085e6ed9d8d9604ad8

die() { echo "error: $*" >&2; exit 1; }
[ -d /Applications/Xcode_16.4.app ] || die "install Xcode 16.4 (16F6) at /Applications/Xcode_16.4.app"
command -v cmake >/dev/null || die "install CMake 4.3.x"
cmake --version | head -1 | grep -q ' 4\.3\.' || echo "warning: the CI had CMake 4.3.2 (we used 4.3.4, same output); yours: $(cmake --version | head -1)"

if [ ! -d "$R/.git" ]; then
  if [ ! -w /Users/runner ]; then
    [ ! -e /Users/runner ] || die "/Users/runner exists and you cannot write to it: it may be a real user's home folder (a CI runner's); do this on another Mac"
    sudo mkdir /Users/runner && sudo chown "$USER" /Users/runner
  fi
  mkdir -p "$(dirname "$R")"
  git clone https://github.com/Swiftgram/TDLibFramework "$R"
fi
git -C "$R" checkout -q "$SOURCE_COMMIT"
git -C "$R" submodule update --init --recursive
td=$(git -C "$R/td" rev-parse HEAD); [ "$td" = "$TD_COMMIT" ] || die "td is at $td, expected $TD_COMMIT"

mkdir -p "$here/tools/dl" "$here/tools/bin"
if [ ! -x "$here/tools/gperf/bin/gperf" ]; then
  curl -fL -o "$here/tools/dl/gperf-3.3.tar.gz" "$GPERF_URL"
  echo "$GPERF_SHA256  $here/tools/dl/gperf-3.3.tar.gz" | shasum -a 256 -c -
  tar -xzf "$here/tools/dl/gperf-3.3.tar.gz" -C "$here/tools/dl"
  ( cd "$here/tools/dl/gperf-3.3" && ./configure --prefix="$here/tools/gperf" >/dev/null && make -j8 >/dev/null && make install >/dev/null )
fi
ln -sf "$(command -v cmake)" "$here/tools/bin/cmake"
# TDLib's build.sh calls grealpath (GNU coreutils; their CI installs coreutils); macOS's realpath does the same job here
printf '#!/bin/sh\nexec /bin/realpath "$@"\n' > "$here/tools/bin/grealpath"; chmod +x "$here/tools/bin/grealpath"

if [ ! -d "$here/release/TDLibFramework.xcframework" ]; then
  mkdir -p "$here/release"
  curl -fL -o "$here/release/TDLibFramework.zip" "$RELEASE_URL"
  echo "$RELEASE_SHA256  $here/release/TDLibFramework.zip" | shasum -a 256 -c -
  ( cd "$here/release" && unzip -q TDLibFramework.zip )
fi
echo "ready: ./build-tdlib-watch.sh all, then ./compare.sh"
