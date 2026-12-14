# Telegram for iPhone 13.5, rebuilt from public source: MATCH with the App Store, Apple Watch app included

Telegram for iPhone 13.5 (37946), downloaded from the App Store, is the build that Telegram's public source produces.
That includes the Apple Watch app that ships inside it, and the third-party TDLib package the Watch app links, which we
rebuilt from its own source too.

The check needs no jailbreak and decrypts nothing. It uses [Reproducible IPA](https://github.com/niddhogg/reproducible-ipa), which compares the
encrypted pages of an App Store app with a build from source through the hashes Apple's signature keeps of every page
before encryption.

| | Result |
|---|---|
| Whole app, 14 executables (the app, 7 extensions, 6 frameworks) | MATCH: [13.5/expected-output.txt](13.5/expected-output.txt) |
| Apple Watch app, arm64_32 and arm64 | MATCH (part of the same check) |
| Files byte-identical | 913 |
| TDLib package of the Watch app, rebuilt from its source | **ALL MATCH**: 1474 object files identical per architecture, the 1475th Xcode's version stub with exactly the expected content: [tdlib-1.8.64/expected-output.txt](tdlib-1.8.64/expected-output.txt) |

## Check your own copy (any computer, minutes)

```
git clone https://github.com/niddhogg/reproducible-ipa ../reproducible-ipa
../reproducible-ipa/reproducible-ipa fetch --bundle-id ph.telegra.Telegraph --version-id 896515099 -o dl/
../reproducible-ipa/reproducible-ipa dl/ph.telegra.Telegraph.ipa 13.5/manifest.json
```

`fetch` uses [ipatool](https://github.com/majd/ipatool) with your own Apple Account; `--version-id 896515099` gets exactly
13.5, also after newer versions are out (13.5 was the current version on 2026-12-10). This trusts
[13.5/manifest.json](13.5/manifest.json), that is, that we built it honestly from Telegram's source. To trust nobody but
Apple and your own tools, rebuild it (below) and make your own manifest.

## Rebuild it (Mac with Apple Silicon, several hours, about 100 GB)

### Environment we used

| What | Version |
|---|---|
| Machine | Apple M1 Max, macOS 26.6.2 (25G83). Telegram's `versions.json` names macOS 27 for its CI; in the app the build machine's macOS shows only in `BuildMachineOSBuild` of the Info.plists |
| Telegram-iOS | tag `release-13.5`, commit `4334a025`, with submodules |
| Xcode for the app (system Xcode) | 27.1 (27A9275) at `/Applications/Xcode_27.1.app`, the version in Telegram's `versions.json` |
| Xcode for mozjpeg, libwebp, dav1d | 26.5 (17F42) at `/Applications/Xcode.app` |
| Bazel | 9.2.0, downloaded by Telegram's `Make.py`, pinned by SHA-256 in `versions.json` |
| Python | the system `/usr/bin/python3` (3.9.6) |
| Source path | `/Users/Shared/telegram-ios` (Telegram's CI path; it ends up in the binary through `__FILE__`) |
| Bazel root | `/Users/admin/Library/Caches/bazel/_bazel_admin` (Telegram's CI user is `admin`; also in the binary) |
| Homebrew tools | none visible to the build (consistent with Telegram's binaries: PHP would change a TDLib header) |

### Steps

1. Clone Telegram-iOS to `/Users/Shared/telegram-ios`, check out `4334a025` with submodules.
2. Create the Bazel root once, on a Mac with no user named `admin`: `[ -e /Users/admin ] && echo "/Users/admin exists: stop" ||
   { sudo mkdir -p /Users/admin/Library/Caches/bazel && sudo chown -R $USER /Users/admin; }`. (The path is Telegram's CI's
   and ends up in the binary; never take over a real user's home folder.)
3. Install Xcode 27.1 and 26.5 at the paths above; `sudo xcode-select -s /Applications/Xcode_27.1.app` (a setting for the
   whole Mac: note what `xcode-select -p` says before, and set it back afterwards).
4. Download your App Store copy (`fetch` above), then run [13.5/build.sh](13.5/build.sh) with it. It applies the
   [patches](13.5/patches), makes the missing WidgetRuntime profile, reads the Watch app's API id/hash from your copy (they
   are build arguments, not in the repository; every App Store copy carries them), hides them in the output it shows, and
   builds the way Telegram's CI does (`build-system/Make/Make.py`).
5. Make your manifest and check:

```
../reproducible-ipa/reproducible-ipa manifest /Users/Shared/telegram-ios/build/artifacts/Telegram.ipa \
  -o my-manifest.json --private-plist-key TG_API_ID --private-plist-key TG_API_HASH
../reproducible-ipa/reproducible-ipa dl/ph.telegra.Telegraph.ipa my-manifest.json
```

`--private-plist-key` keeps the Watch app's API id and hash as one hash of both values together: the id is a small number,
and a hash of it alone could be reversed by trying every number.

### What the patches change (no compiled code)

- `telegram-ios.patch`: mozjpeg, libwebp and dav1d use Xcode 26.5 (Telegram 13.5 ships them built by that older Xcode,
  apparently from a build cache that ignores the Xcode version: their sizes match a 26.5 build, not 27.1); no Homebrew
  paths in Bazel actions and in TDLib's CMake; `ditto` without extended attributes when packing the Watch app (macOS 26 tags
  files with `com.apple.provenance`, which would add `._` files).
- `rules_apple.patch`: ad-hoc signing instead of Telegram's fake identity, and no expiry check for the repository's fake
  provisioning profiles (they expired on 2026-10-30; the check only raises an error).
- [make-widgetruntime-profile.py](13.5/make-widgetruntime-profile.py): the repository has no fake profile for the
  WidgetRuntime extension, and the build includes the extension only when one exists; the script derives it from the
  Widget profile with the entitlements of the App Store copy. It reproduces the profile we used except its UUID and expiry
  date, which do not reach the app's code. Because these entitlements are taken from the App Store copy, the check's
  "entitlements identical" for WidgetRuntime proves nothing; its code is checked like every other executable.

### Tested from scratch

On 2026-12-10 we reran the recipe as written on a clean state: Telegram-iOS reset to `4334a025`, no Bazel output tree,
an empty build cache (only Bazel's cache of downloaded dependencies kept), the WidgetRuntime profile made by the script.
`build.sh` took 77 minutes on an M1 Max (14,934 Bazel actions). The App Store copy checked against a manifest of that
build: **MATCH**. Against our published manifest the new build differs only where the rules expect it: the signatures,
the icons actool renders into the asset catalog (random names, rendering noise), and the random linker choice below in
TelegramUIFramework (the manifest carries both outputs).

On 2026-12-13 `build.sh` and `control.sh` got stricter about their own errors (a patch that does not apply now stops the
build) and hide the API id and hash in the output; the rebuild was not repeated since.

**Cleaning up.** If you created them for this recipe: `sudo rm -r /Users/admin /Users/runner`, `/Users/Shared/telegram-ios` and
`~/.cache/telegram-ios-13.5-bazel`.

One random choice of Apple's linker can make a page differ between builds (which of two identical GOT slots a call stub
uses for `_objc_msgSend`); the manifest carries the hashes of both possible outputs.

## The Watch app's TDLib ([tdlib-1.8.64/](tdlib-1.8.64))

The Watch app links TDLib from a prebuilt package Telegram does not build: Swiftgram TDLibFramework `1.8.64-49b3bcbb`, pinned
as an exact version in `Telegram/WatchApp/Packages/TDShim/Package.swift` (revision `0fbc3759` in its `Package.resolved`);
the package's own manifest pins the release zip by SHA-256. A check of Telegram's source alone would take
that package on trust, so we rebuilt it from its own source, the way its GitHub Actions run 25551639684 did (2026-05-08):

| What | Version |
|---|---|
| Source | Swiftgram/TDLibFramework commit `8262abf`, submodule `td` at `49b3bcbb6` |
| Build path | `/Users/runner/work/TDLibFramework/TDLibFramework` (the CI runner's path) |
| Xcode | 16.4 (16F6), as on the CI image `macos-15-arm64` of 2026-04-27 |
| gperf | 3.3 (built from GNU's tarball by `setup.sh`) |
| CMake | 4.3.4 (the CI had 4.3.2; no effect on the output) |
| PHP | none (with PHP, TDLib adds documentation comments to a generated header) |

```
cd tdlib-1.8.64
./setup.sh                    # source at the runner path, gperf 3.3, the released package (checked by SHA-256)
./build-tdlib-watch.sh all    # OpenSSL 3.1.5 and TDLib for watchOS, as the CI workflow does (it fetches
                              # beeware/Python-Apple-support from GitHub and the OpenSSL 3.1.5 source itself)
./compare.sh                  # strip -D -S -T (what xcodebuild archive does), then compare every object file
```

Result: **ALL MATCH** for armv7k, arm64_32 and arm64. 1474 of the 1475 object files are identical byte for byte: all of
TDLib's code and OpenSSL's. The 1475th, `TDLibFramework_vers.o`, is not TDLib code: Xcode generates it when it packs a
library into a framework, and our build does not run that step. `arcmp.py` accepts it only if it holds exactly what Xcode
writes there and nothing else (no code, no relocations, no other symbols); a changed text, a changed number or one added
function makes it fail. It holds exactly two constants:

- `TDLibFrameworkVersionString`: the text `@(#)PROGRAM:TDLibFramework  PROJECT:TDLibFramework-1` and a line break;
- `TDLibFrameworkVersionNumber`: the number 1.0.

To see it yourself in Telegram's package:

```
lipo -thin arm64 release/TDLibFramework.xcframework/watchos-arm64_arm64_32_armv7k/TDLibFramework.framework/TDLibFramework -output t.a
ar -x t.a TDLibFramework_vers.o && nm TDLibFramework_vers.o && strings -a TDLibFramework_vers.o
```

We also rebuilt it by hand: the C file Xcode generates for it (the two constants above), compiled with Xcode 16.4 and
stripped like the rest, is byte-identical to Telegram's for arm64, and for armv7k with watchOS 4.0 as the minimum version
(as in Telegram's object). For arm64_32 the content (the text, the number, the three symbols, every load command) is the
same; only the padding of the symbol name table differs, which comes from the tool that packed the archive.

Tested from scratch on 2026-12-10 with these three scripts (35 minutes for the build): the output equal to
[tdlib-1.8.64/expected-output.txt](tdlib-1.8.64/expected-output.txt).

## What we found, and what Telegram could do

Telegram's iOS build is nearly deterministic (one random linker choice varied between our builds, rule 3), which made
this possible. What made it hard is that a build records facts of Telegram's CI machine that we found written down
nowhere public:

- the source path and the Bazel user root (`__FILE__` strings in the binary);
- three libraries whose code matches an older Xcode than the release names (consistent with a build cache that ignores
  the Xcode version);
- the Watch app's API id/hash as build arguments;
- fake provisioning profiles that expire, and one that is missing (WidgetRuntime);
- a prebuilt third-party package (TDLib) inside the Watch app.

Publishing, for each release, the exact build environment (paths, Xcode builds, tool versions) and a manifest of the
build turns this from a long reconstruction into one command against the published manifest, and a few hours of
rebuild on a Mac for anyone who wants their own. The Mac versions were much harder; see
[reproducible-telegram-macos-appstore](https://github.com/niddhogg/reproducible-telegram-macos-appstore) and
[reproducible-telegram-macos-direct](https://github.com/niddhogg/reproducible-telegram-macos-direct).

## What a MATCH proves, and what it does not

It proves that the App Store copy is exactly the build the published source produces: Telegram shipped what it published.
A control shows the check catches a change on encrypted code: one number changed in SwiftSignalKit gives NO MATCH
([13.5/controls/](13.5/controls), script [13.5/control.sh](13.5/control.sh)). It does not prove that the source is safe
(that needs an audit), that the app icons actool renders are pixel-exact (rule 6 allows rendering noise of 4/255), that
the encrypted bytes decrypt to that code (that rests on Apple's signed table), or anything about Telegram's servers.

## License

See [NOTICE](NOTICE). Scripts (`build.sh`, `make-widgetruntime-profile.py`, everything in `tdlib-1.8.64/`): MIT, see [LICENSE](LICENSE). The
patches in `13.5/patches/` modify Telegram-iOS and rules_apple (Apache-2.0) and are offered under the license of the code
they modify (the Telegram-iOS repository has no license file; its README asks others to publish their code "in order to
comply with the licences"). Not affiliated with Telegram, Swiftgram or Apple.

## Related repositories

- **[Reproducible IPA](https://github.com/niddhogg/reproducible-ipa)**: the tool and the overview: checks an App Store copy against a build from source, without decryption
- **reproducible-telegram-ios** (this one): Telegram for iPhone 13.5 with its Apple Watch app (and the Watch app's TDLib) rebuilt from source: MATCH
- **[reproducible-telegram-macos-appstore](https://github.com/niddhogg/reproducible-telegram-macos-appstore)**: Telegram for Mac 13.3.0, Mac App Store build, rebuilt from source: MATCH
- **[reproducible-telegram-macos-direct](https://github.com/niddhogg/reproducible-telegram-macos-direct)**: Telegram for Mac 13.3.0, the build from osx.telegram.org, rebuilt from source: MATCH
