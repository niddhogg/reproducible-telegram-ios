#!/bin/bash
# Rebuild Swiftgram/TDLibFramework 1.8.64-49b3bcbb (watchOS slice) the way
# their CI run 25551639684 did on 2026-05-08 (macos-15 arm64 image 20260427:
# Xcode 16.4 16F6, cmake 4.3.2, Homebrew gperf 3.3).
# Steps follow .github/workflows/build.yml: build-openssl, build-tdlib.
# Usage: setup.sh once, then build-tdlib-watch.sh openssl|tdlib|all, then compare.sh
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
R=/Users/runner/work/TDLibFramework/TDLibFramework
export DEVELOPER_DIR=/Applications/Xcode_16.4.app/Contents/Developer
export PLATFORM=watchOS
# no /usr/local/bin: the CI image had no php (TDLib would add doc comments to
# td_api.h with it); tools/bin/cmake links to the local cmake.
export PATH="$here/tools/bin:$here/tools/gperf/bin:/usr/bin:/bin:/usr/sbin:/sbin"
[ -d "$DEVELOPER_DIR" ] || { echo "no Xcode 16.4 at $DEVELOPER_DIR"; exit 1; }
xcodebuild -version
cmake --version | head -1
gperf --version | head -1

step=${1:-all}

if [ "$step" = openssl ] || [ "$step" = all ]; then
  echo "== build-openssl"
  cd "$R/td"
  git checkout -- . && git clean -ffdxq   # -ff: also the nested Python-Apple-support clone of an earlier run
  git apply ../builder/tdlib-patches/build-openssl.patch
  git apply ../builder/tdlib-patches/Python-Apple-Support-patch.patch
  cd example/ios
  ./build-openssl.sh $PLATFORM
  rm -rf "$here/out/openssl-$PLATFORM"; mkdir -p "$here/out"
  cp -R "third_party/openssl/$PLATFORM" "$here/out/openssl-$PLATFORM"
  cp Python-Apple-support/downloads/openssl-*.tar.gz "$here/out/" || true
fi

if [ "$step" = tdlib ] || [ "$step" = all ]; then
  echo "== build-tdlib (fresh checkout, as a new CI job)"
  cd "$R/td"
  git checkout -- . && git clean -ffdxq   # -ff: also the nested Python-Apple-support clone of an earlier run
  cd "$R"
  cp builder/tdlib-patches/build.sh td/example/ios
  mkdir -p "td/example/ios/third_party/openssl"
  cp -R "$here/out/openssl-$PLATFORM" "td/example/ios/third_party/openssl/$PLATFORM"
  echo "-- Pregenerate Sources"
  cd "$R/td"; mkdir native-build; cd native-build
  # cmake also searches /usr/local on its own; the CI image had nothing there
  cmake -DTD_GENERATE_SOURCE_FILES=ON -DCMAKE_IGNORE_PREFIX_PATH=/usr/local ..
  cmake --build .
  echo "-- Build TDLib"
  cd "$R/td/example/ios"
  ./build.sh $PLATFORM "$(python3 ../../../scripts/extract_os_version.py ${PLATFORM})"
  rm -rf "$here/out/install-$PLATFORM"
  cp -R "build/install-$PLATFORM" "$here/out/install-$PLATFORM"
fi
echo "== done $step"
