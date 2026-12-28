#!/usr/bin/env python3
"""Verify that a configured build embeds the expected in-app update trust policy."""
import base64
import plistlib
import subprocess
import sys
from pathlib import Path

app = Path(sys.argv[1])
with (app / 'Contents/Info.plist').open('rb') as fp:
    info = plistlib.load(fp)
assert info.get('CFBundleIdentifier') == 'local.frontdrop.wallpaper'
assert info.get('SUFeedURL') == 'https://github.com/Qu4rk/Frontdrop/releases/latest/download/appcast.xml', 'Missing official Sparkle feed'
assert len(base64.b64decode(info['SUPublicEDKey'], validate=True)) == 32
for key in ('SUVerifyUpdateBeforeExtraction', 'SURequireSignedFeed', 'SURequireFeedBundleIdentifier'):
    assert info.get(key) is True, f'Missing required update policy: {key}'
for key in ('SUEnableAutomaticChecks', 'SUAllowsAutomaticUpdates', 'SUAllowsPackageUpdates', 'SUAllowsKeyRotationBeforeExtraction'):
    assert info.get(key) is False, f'Unexpected setting: {key}'
assert (app / 'Contents/Frameworks/Sparkle.framework/Sparkle').is_file()
loader = subprocess.check_output(['/usr/bin/otool', '-L', str(app / 'Contents/MacOS/Frontdrop')], text=True)
assert '@rpath/Sparkle.framework/Versions/B/Sparkle' in loader
subprocess.run(['/usr/bin/codesign', '--verify', '--deep', '--strict', str(app)], check=True)
print('PASS: packaged Frontdrop embeds a signed, bundle-bound, manual-only updater')
