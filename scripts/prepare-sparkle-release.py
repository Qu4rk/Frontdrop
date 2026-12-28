#!/usr/bin/env python3
"""Create and verify the signed update assets for an already-packaged Frontdrop app."""
import argparse
import base64
import email.utils
import plistlib
import re
import subprocess
import tempfile
import xml.etree.ElementTree as ET
from datetime import datetime, timezone
from pathlib import Path

HOST = 'https://github.com/Qu4rk/Frontdrop/releases'
FEED = f'{HOST}/latest/download/appcast.xml'
BUNDLE_ID = 'local.frontdrop.wallpaper'
NS = 'http://www.andymatuschak.org/xml-namespaces/sparkle'


def run(*args):
    return subprocess.check_output(args, text=True).strip()


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def make_feed(path, *, version, build, minimum, architecture, archive, signature):
    ET.register_namespace('sparkle', NS)
    sparkle = lambda tag: f'{{{NS}}}{tag}'
    root = ET.Element('rss', version='2.0')
    channel = ET.SubElement(root, 'channel')
    ET.SubElement(channel, 'title').text = 'Frontdrop Updates'
    ET.SubElement(channel, sparkle('bundleIdentifier')).text = BUNDLE_ID
    item = ET.SubElement(channel, 'item')
    ET.SubElement(item, 'title').text = f'Frontdrop {version}'
    ET.SubElement(item, 'link').text = f'{HOST}/tag/v{version}'
    ET.SubElement(item, 'pubDate').text = email.utils.format_datetime(datetime.now(timezone.utc), usegmt=True)
    ET.SubElement(item, sparkle('version')).text = build
    ET.SubElement(item, sparkle('shortVersionString')).text = version
    ET.SubElement(item, sparkle('minimumSystemVersion')).text = minimum
    if architecture == 'arm64':
        ET.SubElement(item, sparkle('hardwareRequirements')).text = 'arm64'
    ET.SubElement(item, 'enclosure', {
        'url': f'{HOST}/download/v{version}/{archive.name}',
        sparkle('edSignature'): signature,
        'length': str(archive.stat().st_size),
        'type': 'application/zip',
    })
    ET.indent(root)
    ET.ElementTree(root).write(path, encoding='utf-8', xml_declaration=True)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('app', type=Path)
    ap.add_argument('output', type=Path)
    ap.add_argument('--account', default='frontdrop-release')
    args = ap.parse_args()
    app = args.app.resolve(strict=True)
    with (app / 'Contents/Info.plist').open('rb') as fp:
        info = plistlib.load(fp)
    require(app.name == 'Frontdrop.app' and info.get('CFBundleIdentifier') == BUNDLE_ID, 'Not a production Frontdrop bundle')
    require(info.get('SUFeedURL') == FEED, 'This build is not configured for the official Sparkle feed')
    require(all(info.get(key) is True for key in ('SURequireSignedFeed', 'SUVerifyUpdateBeforeExtraction', 'SURequireFeedBundleIdentifier')), 'Unsafe updater policy')
    version, build, minimum = (info.get(key, '') for key in ('CFBundleShortVersionString', 'CFBundleVersion', 'LSMinimumSystemVersion'))
    require(re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+', version), 'Invalid semantic version')
    require(re.fullmatch(r'[1-9][0-9]*', build), 'Invalid build number')
    require(re.fullmatch(r'[0-9]+\.[0-9]+(?:\.[0-9]+)?', minimum), 'Invalid minimum OS version')
    archs = set(run('/usr/bin/lipo', '-archs', str(app / 'Contents/MacOS/Frontdrop')).split())
    require(archs in ({'arm64'}, {'arm64', 'x86_64'}), 'The stable feed requires an Apple silicon or universal build')
    architecture = 'universal' if len(archs) == 2 else 'arm64'
    subprocess.run(['/usr/bin/codesign', '--verify', '--deep', '--strict', app], check=True)
    sparkle = Path(run('/bin/bash', str(Path(__file__).with_name('fetch-sparkle.sh').resolve())))
    public_key = run(sparkle / 'bin/generate_keys', '--account', args.account, '-p')
    require(public_key == info.get('SUPublicEDKey'), 'The signing account does not match this app’s embedded public key')
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    name = f'Frontdrop-{version}-{architecture}.zip'
    require(not any((output / n).exists() for n in (name, 'appcast.xml')), 'Use fresh output so verified assets cannot be overwritten')
    sign = [sparkle / 'bin/sign_update', '--account', args.account]
    with tempfile.TemporaryDirectory(dir=output) as stage:
        archive, feed = Path(stage) / name, Path(stage) / 'appcast.xml'
        subprocess.run(['/usr/bin/ditto', '-c', '-k', '--sequesterRsrc', '--keepParent', app, archive], check=True)
        signature = run(*sign, '-p', archive)
        require(len(base64.b64decode(signature, validate=True)) == 64, 'Invalid archive signature from Sparkle')
        subprocess.run([*sign, '--verify', archive, signature], check=True)
        make_feed(feed, version=version, build=build, minimum=minimum, architecture=architecture, archive=archive, signature=signature)
        subprocess.run([*sign, feed], check=True)
        subprocess.run([*sign, '--verify', feed], check=True)
        archive.rename(output / name)
        feed.rename(output / 'appcast.xml')
    print(f'Verified signed update assets: {output / name} and {output / "appcast.xml"}')


if __name__ == '__main__':
    main()
