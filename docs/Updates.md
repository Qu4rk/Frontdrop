# Frontdrop updates

## Installing updates

In a release with the in-app updater, go to **Settings → Updates → Check for Updates**. Choose **Install Update**, then **Install and Relaunch**. Frontdrop verifies the download before replacing the app. Nothing is installed in the background.

Existing releases without Sparkle cannot replace themselves. Install the first Sparkle-enabled release from its DMG once. Keep Frontdrop in Applications (not on a mounted DMG). Your wallpaper library is stored outside the app and carries over. The separately installed screen saver is not replaced by the updater.

## Publishing (maintainers)

The bundle identity stays `local.frontdrop.wallpaper`. Sparkle accepts only a signed appcast bound to that bundle and verifies every update before extraction. It uses a dedicated EdDSA release key; it does not draw trust from the GitHub checksum alone. The community build remains ad-hoc signed and not Apple-notarized.

1. Create the dedicated update key **once** in the maintainer’s login Keychain: run `sparkle=$(bash scripts/fetch-sparkle.sh)`, then `"$sparkle/bin/generate_keys" --account frontdrop-release`. Back up the key securely and offline before shipping. Commit **only the printed public key** as a single newline-terminated line in `packaging/UpdatePublicKey`. The publisher refuses empty or mismatched keys. Never put the private key in this repository, in the feed, or in release assets. Do not generate a new key for each release; installed clients are pinned to the original public key.
2. Increment the app version and build in `packaging/Info.plist`. Add `docs/releases/vVERSION.md`. Test before publishing. `./scripts/build.sh` stays manual-only unless `FRONTDROP_UPDATE_PUBLIC_KEY` is supplied.
3. Run `./scripts/publish-release.sh` on a clean `main`, signed into `gh` as **Qu4rk**. It builds the DMG and signed update ZIP, creates `appcast.xml`, uploads all four files to a draft, downloads and checks them, then publishes them together. The feed address is the latest release’s `appcast.xml` asset; every stable release after cutover must contain it.
4. For the first rollout, verify an older installed client still discovers the DMG. Before publishing future updates, exercise an actual in-app installation from the previous version using a disposable app copy. A source/configuration test alone does not verify install and relaunch.

If the release key is lost, do not try to ship a replacement key through the old feed. Use a new manual installer and explain the reset to users.
