#!/usr/bin/env python3
"""Build release assets from an authorized signed pair. Never connects to GitHub or publishes."""
import argparse
import hashlib
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tempfile
import zipfile


def require(ok, reason):
    if not ok:
        raise SystemExit(reason)


def run(*args):
    subprocess.run([str(x) for x in args], check=True)


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("folder", type=Path, help="folder containing notarized Remote Rium.app, Remote Rium.dmg, Remote Rium macOS.zip and signed Remote Rium.exe")
    cli.add_argument("output", type=Path, help="new output folder")
    cli.add_argument("--windows-certificate", required=True, help="public SHA-256 fingerprint of the authorized self-signed certificate")
    args = cli.parse_args()
    require(__debug__, "Run with Python checks enabled")
    src, out = args.folder.resolve(), args.output.absolute()
    os.chdir(Path(__file__).resolve().parent)
    require(not out.exists() and not out.is_symlink() and out.parent.is_dir(), "Choose a new output location")
    app = src / "Remote Rium.app"
    disk = src / "Remote Rium.dmg"
    zip_path, exe = src / "Remote Rium macOS.zip", src / "Remote Rium.exe"
    for file in (app, disk, zip_path, exe):
        require(file.exists() and not file.is_symlink(), "Invalid release input")
    plist = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    version = plist["CFBundleShortVersionString"]
    require(re.fullmatch(r"\d+\.\d+\.\d+", version) and
            version == plistlib.loads(Path("macOS/Info.plist").read_bytes())["CFBundleShortVersionString"] and
            f"<Version>{version}</Version>" in Path("Windows/RemoteRium.csproj").read_text(), "Version mismatch")
    require(plist["CFBundleIdentifier"] == "com.contentrium.remoterium", "Unexpected application")
    require(re.fullmatch(r"[0-9a-fA-F]{64}", args.windows_certificate), "Certificate SHA-256 expected")
    java = Path(os.environ["JAVA_HOME"]) / "bin/java"
    jar = Path(os.environ["JSIGN"])
    require(sha(jar) in Path("Windows/Sign.py").read_text(), "Check the pinned Jsign archive")
    run("codesign", "--verify", "--deep", "--strict", "--all-architectures",
        "-R=anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists", app)
    run("xcrun", "stapler", "validate", app)
    run("spctl", "--assess", "--type", "execute", app)
    run(os.environ.get("DMGPY", "python3"), "-B", "macOS/DiskImage.py", app, disk, "--verify")
    with zipfile.ZipFile(zip_path) as archive:
        expected = {x.relative_to(src).as_posix() for x in app.rglob("*") if x.is_file() and not x.is_symlink()}
        entries = [x for x in archive.namelist() if not x.endswith("/")]
        require(len(entries) == len(expected) and set(entries) == expected, "Wrong ZIP members")
        require(all(archive.read(x) == (src / x).read_bytes() for x in entries), "ZIP mismatch")
    with tempfile.TemporaryDirectory(dir=out.parent) as temp:
        root = Path(temp)
        dist = root / "assets"
        dist.mkdir()
        mac, win, feed = dist / "RemoteRium-macOS.zip", dist / "RemoteRium-Windows-x64.exe", dist / "RemoteRium-Update.json"
        dmg = dist / "RemoteRium-macOS.dmg"
        shutil.copyfile(disk, dmg)
        require(sha(dmg) == sha(disk), "DMG mismatch")
        shutil.copyfile(zip_path, mac)
        shutil.copyfile(exe, win)
        require(sha(zip_path) == sha(mac) and sha(exe) == sha(win), "Copy mismatch")
        run("Core/build.sh", "win-x64", root / "rium.dll")
        run("python3", "Tests/VerifyBundle.py", win, root / "rium.dll")
        run(java, "-cp", jar, "Tests/VerifySignature.java", win, args.windows_certificate)
        run("swift", "SignUpdate.swift", "sign", version, mac, win, feed)
        run(app / "Contents/MacOS/RemoteRium", "--verify-update", feed, mac)
        checksums = "".join(f"{sha(p)}  {p.name}\n" for p in sorted([dmg, mac, win, feed]))
        (dist / "SHA256SUMS.txt").write_text(checksums, encoding="ascii")
        dist.rename(out)
        print(f"v{version} ready for draft inspection")
        print(checksums, end="")


if __name__ == "__main__":
    main()
