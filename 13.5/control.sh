#!/bin/bash
# Control on encrypted code: change one number in SwiftSignalKit (a framework the App Store encrypts), rebuild with
# build.sh, make a manifest of that build and check the App Store copy against it. It must say NO MATCH, on
# SwiftSignalKitFramework, because one of its encrypted pages no longer matches Apple's pre-encryption hash. Then the
# source is restored and the build redone (from Bazel's cache, a few minutes).
#
# usage: control.sh /path/to/AppStore-Telegram.ipa /path/to/reproducible-ipa OUT_DIR
#   (run build.sh once first; the control rebuild then reuses its cache)
set -euo pipefail
IPA=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); V=$2; OUT=$3
HERE=$(cd "$(dirname "$0")" && pwd); mkdir -p "$OUT"
rm -f "$OUT/control-manifest.json" "$OUT/control-check.txt"   # never judge an earlier run's files
F=/Users/Shared/telegram-ios/submodules/SSignalKit/SwiftSignalKit/Source/Signal_Timing.swift
ART=/Users/Shared/telegram-ios/build/artifacts/Telegram.ipa
grep -q "if timeout <= granularity \* 1.1 {" "$F" || { echo "the line to change is not in $F"; exit 1; }
trap 'git -C /Users/Shared/telegram-ios checkout -- "$F"' EXIT
sed -i '' 's/if timeout <= granularity \* 1\.1 {/if timeout <= granularity * 1.2 {/' "$F"
git -C /Users/Shared/telegram-ios diff -- "$F" > "$OUT/oneword.patch"
bash "$HERE/build.sh" "$IPA" > "$OUT/build-control.log" 2>&1 || { echo "control build failed, see $OUT/build-control.log"; exit 1; }
cp -p "$ART" "$OUT/control-Telegram.ipa"
python3 -I "$V" manifest "$OUT/control-Telegram.ipa" -o "$OUT/control-manifest.json" \
  --private-plist-key TG_API_ID --private-plist-key TG_API_HASH \
  --source 'CONTROL: Telegram-iOS release-13.5 (4334a025) with one token changed in SwiftSignalKit (see oneword.patch)' > /dev/null
python3 -I "$V" check "$IPA" --manifest "$OUT/control-manifest.json" > "$OUT/control-check.txt" 2>&1 || true   # NO MATCH exits 1
verdict=$(sed -n '/^NO MATCH\|^MATCH/,$p' "$OUT/control-check.txt"); echo "$verdict"
want="NO MATCH
  - Frameworks/SwiftSignalKitFramework.framework/SwiftSignalKitFramework: code differs"
git -C /Users/Shared/telegram-ios checkout -- "$F"; trap - EXIT
bash "$HERE/build.sh" "$IPA" > "$OUT/build-restore.log" 2>&1 || { echo "the rebuild of the restored source failed, see $OUT/build-restore.log"; exit 1; }
echo "source restored and rebuilt"
[ "$verdict" = "$want" ] || { echo "CONTROL FAILED: expected NO MATCH on SwiftSignalKitFramework and nothing else"; exit 1; }
echo "CONTROL PASSED: the planted change is caught"
