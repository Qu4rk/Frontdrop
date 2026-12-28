#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

REPOSITORY="Qu4rk/Frontdrop"
OWNER="${REPOSITORY%%/*}"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' packaging/Info.plist)"
TAG="v$VERSION"
NOTES="docs/releases/$TAG.md"

if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    printf 'Invalid app version: %s\n' "$VERSION" >&2; exit 1
fi
if [ "$(git branch --show-current)" != "main" ] || [ -n "$(git status --porcelain)" ]; then
    printf 'Publish from a clean, committed main branch.\n' >&2; exit 1
fi
if [ "$(git remote get-url origin)" != "https://github.com/$REPOSITORY.git" ] && [ "$(git remote get-url origin)" != "git@github.com:$REPOSITORY.git" ]; then
    printf 'The origin remote must be %s.\n' "$REPOSITORY" >&2; exit 1
fi
if [ "$(gh api user --jq .login)" != "$OWNER" ]; then
    printf 'Sign in to GitHub CLI as %s before publishing.\n' "$OWNER" >&2; exit 1
fi
if [ ! -f "$NOTES" ]; then
    printf 'Release notes missing: %s\n' "$NOTES" >&2; exit 1
fi
if gh release view "$TAG" --repo "$REPOSITORY" >/dev/null 2>&1; then
    printf 'Release %s already exists. Increment the app version.\n' "$TAG" >&2; exit 1
fi
git fetch origin main
if ! git merge-base --is-ancestor origin/main HEAD; then
    printf 'The local branch does not contain origin/main. Resolve this before publishing.\n' >&2; exit 1
fi

./scripts/test.sh
# The production release key belongs in the maintainer’s login Keychain.
SIGNING_ACCOUNT=frontdrop-release
if [ ! -s packaging/UpdatePublicKey ]; then
    printf 'Missing pinned Frontdrop release public key. See docs/Updates.md.\n' >&2; exit 1
fi
IFS= read -r PINNED_PUBLIC_KEY < packaging/UpdatePublicKey
SPARKLE_TOOLS=$(bash scripts/fetch-sparkle.sh)
UPDATE_PUBLIC_KEY=$("$SPARKLE_TOOLS/bin/generate_keys" --account "$SIGNING_ACCOUNT" -p)
if [ -z "$UPDATE_PUBLIC_KEY" ] || [ "$UPDATE_PUBLIC_KEY" != "$PINNED_PUBLIC_KEY" ]; then
    printf 'The Keychain release key does not match the pinned Frontdrop public key.\n' >&2; exit 1
fi
FRONTDROP_UPDATE_PUBLIC_KEY="$UPDATE_PUBLIC_KEY" ./scripts/package-dmg.sh
python3 scripts/test-updater-config.py dist/Frontdrop.app
ARCH="$(lipo -archs dist/Frontdrop.app/Contents/MacOS/Frontdrop)"
case "$ARCH" in
    arm64|x86_64) ;;
    "arm64 x86_64"|"x86_64 arm64") ARCH="universal" ;;
    *) printf 'Unsupported app architecture: %s\n' "$ARCH" >&2; exit 1 ;;
esac
DMG="dist/Frontdrop-$VERSION-$ARCH.dmg"
CHECKSUM="$DMG.sha256"
if [ ! -f "$DMG" ] || [ ! -f "$CHECKSUM" ]; then
    printf 'Release package is incomplete.\n' >&2; exit 1
fi
(
    cd dist
    shasum -a 256 -c "$(basename "$CHECKSUM")"
)
WORK=$(mktemp -d "${TMPDIR:-/tmp}/frontdrop-release.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
python3 scripts/prepare-sparkle-release.py dist/Frontdrop.app "$WORK/signed" --account "$SIGNING_ACCOUNT"
ZIP="$WORK/signed/Frontdrop-$VERSION-$ARCH.zip"
APPCAST="$WORK/signed/appcast.xml"
SHA=$(git rev-parse HEAD)
git push origin main
[ "$(gh api "repos/$REPOSITORY/git/ref/heads/main" --jq .object.sha)" = "$SHA" ]
gh release create "$TAG" "$DMG" "$CHECKSUM" "$ZIP" "$APPCAST" \
    --repo "$REPOSITORY" --target "$SHA" --draft \
    --title "Frontdrop $VERSION" --notes-file "$NOTES"
[ "$(gh release view "$TAG" --repo "$REPOSITORY" --json isDraft,targetCommitish --jq '[.isDraft,.targetCommitish] | @tsv')" = "$(printf 'true\t%s' "$SHA")" ]
mkdir "$WORK/readback"
gh release download "$TAG" --repo "$REPOSITORY" --dir "$WORK/readback" --pattern '*'
for asset in "$DMG" "$CHECKSUM" "$ZIP" "$APPCAST"; do
    cmp "$asset" "$WORK/readback/${asset##*/}"
done
(cd "$WORK/readback" && shasum -a 256 -c "${CHECKSUM##*/}")
gh release edit "$TAG" --repo "$REPOSITORY" --draft=false --latest
[ "$(gh api "repos/$REPOSITORY/releases/latest" --jq .tag_name)" = "$TAG" ]
[ "$(gh api "repos/$REPOSITORY/git/ref/tags/$TAG" --jq .object.sha)" = "$SHA" ]
gh release view "$TAG" --repo "$REPOSITORY" --json url --jq .url
