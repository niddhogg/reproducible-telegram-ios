#!/bin/bash
# Compare our TDLib build with the released package: strip our static libraries the way `xcodebuild archive` strips the
# package's library (strip -D -S -T), then check that every object file of the release is in ours, byte for byte, per
# watch architecture (armv7k, arm64_32, arm64). Expected: ALL MATCH: every object identical, and TDLibFramework_vers.o,
# the version stub Xcode generates when it packs the framework (our build does not run that step), accepted only because
# it holds exactly the expected text and the number 1.0 and nothing else (arcmp.py checks that).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
THEIRS="$here/release/TDLibFramework.xcframework/watchos-arm64_arm64_32_armv7k/TDLibFramework.framework/TDLibFramework"
[ -f "$THEIRS" ] || { echo "run setup.sh first (downloads the release)"; exit 1; }
[ -d "$here/out/install-watchOS" ] || { echo "run build-tdlib-watch.sh all first"; exit 1; }
export DEVELOPER_DIR=/Applications/Xcode_16.4.app/Contents/Developer
rm -rf "$here/out/stripped"; mkdir -p "$here/out/stripped"
for lib in "$here"/out/install-watchOS/lib/*.a "$here"/out/openssl-watchOS/lib/*.a; do
  cp "$lib" "$here/out/stripped/"
  xcrun strip -D -S -T "$here/out/stripped/$(basename "$lib")"
done
python3 "$here/arcmp.py" "$THEIRS" "$here"/out/stripped/*.a --arch arm64,arm64_32,armv7k | tee "$here/out/arcmp.txt"
