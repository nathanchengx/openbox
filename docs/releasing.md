# Releasing Open Box for macOS

Use Xcode's direct distribution workflow for public releases. The Apple notarization ticket is attached to **Open Box Driver.app** inside the disk image. Local builds and CI artifacts use ad hoc signing by default.

## Submit the app

Use a Mac with Xcode, Python 3 and an Apple Developer Program team with access to [cloud-managed Developer ID signing](https://developer.apple.com/help/account/certificates/cloud-managed-certificates/). Sign in through Xcode and select the right team. Keep private keys, signing identities and account credentials out of the repository.

1. Start with a clean checkout. Update the short version and build number in `Resources/Info.plist` and the version in `Sources/OboxDriver/DesktopTools.swift`. Update the release links in the README, `docs/guide.md` and website on the release branch.
2. Run `swift test`. Run `security find-identity -v -p codesigning` to find the SHA-1 fingerprint of the team's **Apple Development** identity.
3. Build a universal archive and submit it to Apple's notary service.

```sh
SIGN_IDENTITY='YOUR_DEVELOPMENT_IDENTITY_SHA1' ./scripts/release.py submit
```

Xcode uses the selected team to sign for distribution with Developer ID. The upload is for notarization only. Keep the archive in `.build/releases/` until export completes. Upload success alone does not mean Apple accepted the build.

## Export and verify

```sh
./scripts/release.py export
(cd dist && shasum -a 256 -c Open-Box.dmg.sha256)
syspolicy_check distribution "dist/Open Box Driver.app"
```

If Xcode reports that the archive is still processing, wait and repeat **export**. Resolve any rejection from Apple before making a new submission. The export checks the bundle identifier, version, build, signing team, both Mac architectures, stapled ticket and Gatekeeper result before packaging. A failed command can leave earlier files in `dist/`.

Publish the verified `dist/Open-Box.dmg` and `dist/Open-Box.dmg.sha256` on the matching GitHub release. Download and verify the checksum, then mount the image. Run the following with the actual mount path before publishing the website links.

```sh
app="/Volumes/Open Box/Open Box Driver.app"
codesign --verify --deep --strict --all-architectures "$app"
xcrun stapler validate "$app"
spctl --assess --type execute --verbose=2 "$app"
```

Gatekeeper should report `source=Notarized Developer ID`. See [Apple's notarization guide](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) for details.
