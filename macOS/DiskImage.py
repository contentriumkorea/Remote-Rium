#!/usr/bin/env python3
"""Create or verify a Finder drag-install image. Build-only dependencies: ds-store and mac-alias."""
import argparse
from contextlib import contextmanager
import ctypes as C
import struct
import hashlib
import os
from pathlib import Path
import plistlib
import subprocess as sp
import tempfile
from ds_store import DSStore
from mac_alias import Alias

ROOT = Path(__file__).resolve().parents[1]
NAME = 'Remote Rium'
APP = NAME + '.app'
ART = '.background/Install.tiff'
LOCATIONS = {APP: (160, 215), 'Applications': (500, 215)}


def require(value, message):
    if not value:
        raise SystemExit(message)


def run(*cmd):
    return sp.run(cmd, check=True, stdout=sp.PIPE).stdout


@contextmanager
def mounted(disk, writable=False):
    # Only operate on our own verified mountpoint. Never traverse the Applications link.
    temp = tempfile.mkdtemp(prefix='rr-image-')
    try:
        folder = Path(temp).resolve() / 'mount'
        folder.mkdir()
        info = plistlib.loads(run('/usr/bin/hdiutil', 'attach', '-plist', '-nobrowse',
                                  '-noautoopen', '-mountpoint', folder,
                                  '-readwrite' if writable else '-readonly', disk))
        parts = [v for v in info['system-entities'] if v.get('mount-point')]
        require(len(parts) == 1 and Path(parts[0]['mount-point']).resolve() == folder, 'Unexpected mount')
        try:
            require(os.path.ismount(folder) and folder.stat().st_dev != folder.parent.stat().st_dev,
                    'Expected a new mounted volume')
            yield folder
        finally:
            run('/usr/bin/hdiutil', 'detach', parts[0]['dev-entry'])
    finally:
        if folder.exists() and not os.path.ismount(folder):
            folder.rmdir()
        Path(temp).rmdir()


def digest(root):
    require(root.is_dir() and not root.is_symlink(), 'Missing app')
    files = {}
    for path in root.rglob('*'):
        require(not path.is_symlink(), 'Unexpected app symlink')
        if path.is_file():
            files[path.relative_to(root).as_posix()] = (
                hashlib.sha256(path.read_bytes()).hexdigest(), path.stat().st_mode & 0o111)
    return files


def finder_window(volume, write=False):
    # HFS+ TN1150, finderInfo[2]. Update only the auto-open directory, never
    # a boot setting. This function is called on our own mounted image only.
    from mac_alias import osx
    require(os.path.ismount(volume) and volume.name == 'mount' and
            volume.parent.name.startswith('rr-image-') and volume.stat().st_ino == 2,
            'Expected a private HFS+ volume')
    attrs = osx.attrlist(5, 0, osx.ATTR_CMN_FNDRINFO, osx.ATTR_VOL_INFO, 0, 0, 0)
    buf = C.create_string_buffer(36)
    lib = C.CDLL(None, use_errno=True)
    path = os.fsencode(volume)
    if lib.getattrlist(path, C.byref(attrs), buf, len(buf), 0):
        raise OSError(C.get_errno(), 'Cannot read Finder volume information')
    info = buf.raw[4:]
    root_id = struct.pack('>I', 2)
    if write:
        value = info[:8] + root_id + info[12:]
        if lib.setattrlist(path, C.byref(attrs), value, len(value), 0):
            raise OSError(C.get_errno(), 'Cannot set the image auto-open directory')
    else:
        require(info[8:12] == root_id, 'Finder auto-open directory missing')


def verify(app, disk):
    require(disk.is_file() and not disk.is_symlink(), 'Invalid disk image')
    run('/usr/bin/hdiutil', 'verify', disk)
    with mounted(disk) as volume:
        finder_window(volume)
        require({f.name for f in volume.iterdir() if not f.name.startswith('.')} == set(LOCATIONS),
                'Only the application and the Applications shortcut should be visible')
        require(os.readlink(volume / 'Applications') == '/Applications', 'Bad Applications link')
        require((volume / ART).is_file() and not (volume / ART).is_symlink(), 'Missing art')
        require(digest(app) == digest(volume / APP), 'Application bytes or modes changed in image')
        run('/usr/bin/codesign', '--verify', '--strict', '--deep', '--all-architectures', volume / APP)
        with DSStore.open(str(volume / '.DS_Store'), 'r') as ds:
            for filename, point in LOCATIONS.items():
                require(ds[filename]['Iloc'] == point, 'Unexpected icon layout')
            blob = ds['.']['icvp']['backgroundImageAlias']
            ref = Alias.from_bytes(blob)
            require(ref.target.posix_path == '/' + ART and ref.volume.posix_path == '/Volumes/' + NAME and
                    ref.target.cnid == (volume / ART).stat().st_ino, 'Incorrect background alias')
        require(b'/var/folders/' not in (volume / '.DS_Store').read_bytes(), 'Build path in image')
    print('OK read-only DMG, Finder auto-open, signed application, icon locations, art and Applications shortcut')


def create(app, disk):
    require(not disk.exists() and not disk.is_symlink() and disk.suffix == '.dmg', 'Choose a new .dmg path')
    run('/usr/bin/codesign', '--verify', '--strict', '--deep', '--all-architectures', app)
    with tempfile.TemporaryDirectory(prefix='rr-package-', dir=disk.parent) as tmp:
        raw = Path(tmp) / 'writable.dmg'
        final = Path(tmp) / 'finished.dmg'
        run('/usr/bin/hdiutil','create','-size','40m','-fs','HFS+','-layout','SPUD','-volname',NAME,
            '-type','UDIF',raw)
        with mounted(raw, True) as volume:
            run('/usr/bin/ditto','--norsrc','--noextattr','--noacl',app,volume / APP)
            (volume / 'Applications').symlink_to('/Applications',target_is_directory=True)
            (volume / ART).parent.mkdir()
            run('swift',ROOT / 'InstallerArt.swift',volume / ART,ROOT / 'Web/Connection.jpg')
            alias = Alias.for_file(str(volume / ART))
            alias.volume.posix_path = ('/Volumes/' + NAME).encode()
            with DSStore.open(str(volume / '.DS_Store'), 'w+') as ds:
                ds['.']['vSrn'] = ('long', 1)
                ds['.']['icvl'] = ('type', b'icnv')
                ds['.']['bwsp'] = {
                    'WindowBounds': '{' + '{180, 140}, {660, 408}' + '}',
                    'ShowStatusBar': False, 'ShowToolbar': False, 'ShowPathbar': False,
                    'ShowSidebar': False, 'ShowTabView': False, 'ContainerShowSidebar': False,
                    'SidebarWidth': 0,
                }
                ds['.']['icvp'] = {
                    'viewOptionsVersion': 1, 'backgroundType': 2, 'backgroundImageAlias': alias.to_bytes(),
                    'arrangeBy': 'none', 'gridSpacing': 100.0, 'gridOffsetX': 0.0, 'gridOffsetY': 0.0,
                    'scrollPositionX': 0.0, 'scrollPositionY': 0.0, 'iconSize': 112.0,
                    'textSize': 13.0, 'labelOnBottom': True, 'showItemInfo': False,
                    'showIconPreview': True, 'showLabelOnBottom': True,
                }
                for name, position in LOCATIONS.items():
                    ds[name]['Iloc'] = position
            finder_window(volume, write=True)
        run('/usr/bin/hdiutil','convert',raw,'-format','UDZO','-imagekey','zlib-level=9','-o',final)
        verify(app, final)
        os.link(final, disk)


if __name__ == '__main__':
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('app',type=Path)
    cli.add_argument('disk',type=Path)
    cli.add_argument('--verify',action='store_true')
    args = cli.parse_args()
    (verify if args.verify else create)(args.app.absolute(), args.disk.absolute())
