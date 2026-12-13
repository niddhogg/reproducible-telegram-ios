#!/usr/bin/env python3
"""Create the fake provisioning profile for Telegram's WidgetRuntime extension.

Telegram's public repository ships fake ("match") profiles for its fake-codesigning build, but none for the WidgetRuntime
extension, and the build includes that extension only when such a profile exists. This script derives one from the public
Widget profile: same team, app id ...WidgetRuntime, and the entitlements the App Store copy of WidgetRuntime carries
(hardened-process keys instead of the app group). It is wrapped in CMS with a throwaway self-signed key: the build only
reads the profile; the signature on it is never checked and never ends up in the app.

usage: make-widgetruntime-profile.py TELEGRAM_IOS_CHECKOUT
"""
import os, plistlib, subprocess, sys, tempfile, uuid

repo = sys.argv[1]
profiles = os.path.join(repo, 'build-system', 'fake-codesigning', 'profiles')
src, dst = os.path.join(profiles, 'Widget.mobileprovision'), os.path.join(profiles, 'WidgetRuntime.mobileprovision')

plist = subprocess.run(['security', 'cms', '-D', '-i', src], capture_output=True, check=True).stdout
p = plistlib.loads(plist)
team = p['TeamIdentifier'][0]
p['AppIDName'] = 'Telegram WidgetRuntime'
p['Name'] = 'match AppStore ph.telegra.Telegraph.WidgetRuntime'
p['UUID'] = str(uuid.uuid5(uuid.NAMESPACE_URL, 'telegram-ios/fake-codesigning/WidgetRuntime'))
p['ExpirationDate'] = p['ExpirationDate'].replace(year=2099)
e = p['Entitlements']
e['application-identifier'] = f'{team}.ph.telegra.Telegraph.WidgetRuntime'
e.pop('com.apple.security.application-groups', None)
e.update({
    'com.apple.security.hardened-process': True,
    'com.apple.security.hardened-process.checked-allocations': True,
    'com.apple.security.hardened-process.dyld-ro': True,
    'com.apple.security.hardened-process.enhanced-security-version-string': '1',
    'com.apple.security.hardened-process.hardened-heap': True,
    'com.apple.security.hardened-process.platform-restrictions-string': '2',
})

with tempfile.TemporaryDirectory() as t:
    body, key, cert = (os.path.join(t, n) for n in ('profile.plist', 'key.pem', 'cert.pem'))
    open(body, 'wb').write(plistlib.dumps(p))
    subprocess.run(['openssl', 'req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '3650', '-subj',
                    '/CN=throwaway fake profile signer', '-keyout', key, '-out', cert], check=True, capture_output=True)
    subprocess.run(['openssl', 'cms', '-sign', '-binary', '-nodetach', '-outform', 'DER', '-in', body, '-signer', cert,
                    '-inkey', key, '-out', dst], check=True)
print('wrote', dst)
