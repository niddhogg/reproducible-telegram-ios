#!/bin/bash
# Rebuild Telegram for iPhone 13.5 (37946) with its Apple Watch app from Telegram's public source, the way Telegram's CI
# does (build-system/Make/Make.py), so that it can be compared with the App Store copy. See README.md for the why of each
# step. Tested on macOS 26 / Apple Silicon.
#
# usage: build.sh /path/to/AppStore-Telegram.ipa
#   the App Store copy (reproducible-ipa fetch --bundle-id ph.telegra.Telegraph) is read for one thing only: the Watch app's
#   API id/hash, which Telegram's build takes as arguments and which every App Store copy carries in plain text. They are
#   passed to the build; Make.py prints its whole command line, so their values are replaced in the output shown here.
set -euo pipefail
IPA=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=/Users/Shared/telegram-ios                                   # Telegram CI's checkout path: it ends up in the binary
BAZEL_USER_ROOT=/Users/admin/Library/Caches/bazel/_bazel_admin   # Telegram CI's Bazel root: also ends up in the binary
XCODE_MAIN=/Applications/Xcode_27.1.app                          # Xcode of the release (versions.json)
XCODE_LIBS=/Applications/Xcode.app                               # Xcode 26.5: Telegram shipped mozjpeg, libwebp, dav1d from it

die() { echo "error: $*" >&2; exit 1; }
[ -d "$SRC/.git" ] || die "clone Telegram-iOS to $SRC first (README.md, step 1)"
[ -w "$(dirname "$BAZEL_USER_ROOT")" ] || [ -w "$BAZEL_USER_ROOT" ] || die "create $BAZEL_USER_ROOT, writable by you (README.md, step 2)"
[ "$(/usr/bin/xcode-select -p)" = "$XCODE_MAIN/Contents/Developer" ] || die "sudo xcode-select -s $XCODE_MAIN (the watch app and some libraries use the system Xcode)"
"$XCODE_LIBS/Contents/Developer/usr/bin/xcodebuild" -version | grep '^Xcode 26.5' >/dev/null || die "Xcode 26.5 must be at $XCODE_LIBS"

cd "$SRC"
[ "$(git rev-parse HEAD)" = "$(git rev-parse 4334a025)" ] || die "check out 4334a025 (release-13.5) with submodules"
apply_patch() {   # FOLDER PATCH: apply it, or make sure it is applied already; anything else stops the build
  if git -C "$1" apply --check "$2" 2>/dev/null; then git -C "$1" apply "$2"; echo "applied $(basename "$2")"
  elif git -C "$1" apply --check -R "$2" 2>/dev/null; then echo "$(basename "$2"): already applied"
  else die "$2 does not apply to $1: start from a clean checkout of release-13.5 with submodules"; fi
}
apply_patch "$SRC" "$HERE/patches/telegram-ios.patch"
apply_patch "$SRC/build-system/bazel-rules/rules_apple" "$HERE/patches/rules_apple.patch"
[ -f build-system/fake-codesigning/profiles/WidgetRuntime.mobileprovision ] || /usr/bin/python3 "$HERE/make-widgetruntime-profile.py" "$SRC"

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
/usr/bin/unzip -q -o "$IPA" 'Payload/Telegram.app/Watch/tgwatch Watch App.app/Info.plist' -d "$T"
P="$T/Payload/Telegram.app/Watch/tgwatch Watch App.app/Info.plist"
WID="$(/usr/libexec/PlistBuddy -c 'Print :TG_API_ID' "$P")"; WHASH="$(/usr/libexec/PlistBuddy -c 'Print :TG_API_HASH' "$P")"

export DEVELOPER_DIR="$XCODE_MAIN/Contents/Developer"
export PATH=/usr/bin:/bin:/usr/sbin:/sbin                        # like Telegram's CI machine: no Homebrew tools
/usr/bin/python3 build-system/Make/Make.py --cacheDir="$HOME/.cache/telegram-ios-13.5-bazel" --bazelUserRoot="$BAZEL_USER_ROOT" build \
  --buildNumber=37946 \
  --configuration=release_arm64 \
  --configurationPath=build-system/appstore-configuration.json \
  --codesigningInformationPath=build-system/fake-codesigning \
  --outputBuildArtifactsPath="$SRC/build/artifacts" \
  --embedWatchApp --watchApiId="$WID" --watchApiHash="$WHASH" --watchSigningIdentity=- 2>&1 \
  | /usr/bin/sed -l -E -e "s/$WHASH/[API hash]/g" -e 's/(watchApiId=)[0-9]+/\1[API id]/g'
ls -la "$SRC/build/artifacts"
echo "next: reproducible-ipa manifest $SRC/build/artifacts/Telegram.ipa -o my-manifest.json --private-plist-key TG_API_ID --private-plist-key TG_API_HASH"
echo "then: reproducible-ipa $IPA my-manifest.json"
