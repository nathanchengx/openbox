#!/usr/bin/env python3
"""Submit and export Open Box using Xcode's managed Developer ID signing."""
import argparse
from datetime import datetime, timezone
import os
from pathlib import Path
import plistlib
import re
import subprocess
import tempfile


def run(*args, **options):
    return subprocess.run(args, check=True, **options)


def submit(archive, app, info):
    if archive.exists():
        raise SystemExit(f"Archive already exists at {archive}. Export it or increment the build number.")
    if not os.environ.get("SIGN_IDENTITY"):
        raise SystemExit("Set SIGN_IDENTITY to the SHA-1 of your Apple Development identity.")
    run("./scripts/build.sh", env={**os.environ, "OBOX_UNIVERSAL": "1"})
    signature = run("codesign", "-dvv", app, capture_output=True, text=True).stderr
    team = re.search(r"^TeamIdentifier=([A-Z0-9]{10})$", signature, re.M)
    identity = re.search(r"^Authority=(Apple Development: .+)$", signature, re.M)
    if not team or not identity:
        raise SystemExit("Expected a team-signed development build.")
    target = archive / "Products" / "Applications" / app.name
    target.parent.mkdir(parents=True)
    run("ditto", app, target)
    properties = {key: info[key] for key in ("CFBundleIdentifier", "CFBundleShortVersionString", "CFBundleVersion")}
    properties.update(ApplicationPath=f"Applications/{app.name}", Team=team[1],
                      SigningIdentity=identity[1], Architectures=["arm64", "x86_64"])
    metadata = dict(ArchiveVersion=2, ApplicationProperties=properties, Name=app.stem,
                    SchemeName=app.stem, CreationDate=datetime.now(timezone.utc).replace(tzinfo=None))
    (archive / "Info.plist").write_bytes(plistlib.dumps(metadata))
    options = dict(method="developer-id", destination="upload", signingStyle="automatic",
                   teamID=team[1], manageAppVersionAndBuildNumber=False)
    with tempfile.TemporaryDirectory() as temp:
        plist = Path(temp) / "Export.plist"
        plist.write_bytes(plistlib.dumps(options))
        run("xcodebuild", "-exportArchive", "-archivePath", archive, "-exportPath", temp,
            "-exportOptionsPlist", plist, "-allowProvisioningUpdates")


def export(archive, app, info):
    metadata = plistlib.loads((archive / "Info.plist").read_bytes())["ApplicationProperties"]
    team = metadata["Team"]
    if not re.fullmatch("[A-Z0-9]{10}", team):
        raise SystemExit("Invalid development team.")
    app.parent.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=app.parent.resolve()) as temp:
        run("xcodebuild", "-exportNotarizedApp", "-archivePath", archive, "-exportPath", temp)
        signed = Path(temp) / app.name
        actual = plistlib.loads((signed / "Contents/Info.plist").read_bytes())
        for key in ("CFBundleIdentifier", "CFBundleShortVersionString", "CFBundleVersion"):
            if actual[key] != info[key]:
                raise SystemExit(f"Exported {key} does not match Resources/Info.plist")
        requirement = ('anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists'
                       f' and certificate leaf[subject.OU] = "{team}"')
        run("codesign", "--verify", "--strict", "--all-architectures", "-R=" + requirement, signed)
        for arch in ("arm64", "x86_64"):
            run("lipo", signed / "Contents/MacOS/OboxDriver", "-verify_arch", arch)
        run("xcrun", "stapler", "validate", signed)
        run("spctl", "--assess", "--type", "execute", "--verbose=2", signed)
        run("./scripts/package.sh", signed)
        if app.exists():
            app.rename(Path(temp) / "development.app")
        signed.rename(app)
        print("Verified notarized app packaged in dist/Open-Box.dmg")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["submit", "export"])
    args = parser.parse_args()
    os.chdir(Path(__file__).resolve().parents[1])
    info = plistlib.loads(Path("Resources/Info.plist").read_bytes())
    archive = Path(".build/releases").resolve() / f"Open-Box-{info['CFBundleShortVersionString']}-{info['CFBundleVersion']}.xcarchive"
    app = Path("dist/Open Box Driver.app")
    (submit if args.action == "submit" else export)(archive, app, info)
