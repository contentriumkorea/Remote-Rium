#!/usr/bin/env python3
"""Recreate build-only tools in a disposable directory. No global installation or credentials."""
from contextlib import contextmanager
from pathlib import Path
import argparse
import hashlib
import json
import os
import platform
import shutil
import subprocess as sp
import sys
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parent
RUST = '1.101.0'
SDK = '10.0.405'
JAR = '61045bff112a523422fc0a8aa90b45c3606666608ad07b180809adc25dea4db1'
RUSTUP = {
    'arm64': ('aarch64-apple-darwin','217d1f3386b158fa54c14e234bf59b060abfb955d511e2603e94ace0467796f8'),
    'x86_64': ('x86_64-apple-darwin','f97e49b1b02ec47930267463c8f1167971e1cef8b664ef98eabb891cdd420d40'),
}
DOTNET = {
    'arm64': ('arm64','4930fde3d05c805ea811953d18fdad639dc5b06d865a24a5cbfa19552ec136b5cd30795d73c9cac5df4ec7e3f8c9236df154d2edb3ee3adbee0156f674cf4543'),
    'x86_64': ('x64','7bfabbb3225bf94932bbc22e2bd736b4198c4411845de25e0f20c890acc018d3748932e243110a378d328e4fef46869e484d74078b180fbf596f5ded22db77e5'),
}
WHEELS = [
    ('ds_store', '1.3.4', '6d8ae662921846c96b03c244a92aab19a5b4fb3d9cada118fc83cace9250f049'),
    ('mac_alias', '2.2.4', 'c20f95f75d7f966dd8ea2f84c317d4ff4abee0db9cc8a13b454891c15aa04226'),
] if sys.version_info >= (3,11) else [
    ('ds_store', '1.3.1', 'fbacbb0bd5193ab3e66e5a47fff63619f15e374ffbec8ae29744251a6c8f05b5'),
    ('mac_alias', '2.2.2', '504ab8ac546f35bbd75ad014d6ad977c426660aa721f2cd3acf3dc2f664141bd'),
]


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def sha(path, algorithm='sha256'):
    digest = hashlib.new(algorithm)
    with path.open('rb') as stream:
        for block in iter(lambda: stream.read(1024*1024), b''):
            digest.update(block)
    return digest.hexdigest()


def run(*args, cwd=ROOT, **kwargs):
    print('  +', Path(args[0]).name, str(args[1]) if len(args)>1 else '', flush=True)
    return sp.run(args, check=True, cwd=cwd, **kwargs)


def fetch(url, out, expected=None):
    require(url.startswith('https://') and not out.exists(), 'Invalid download location')
    run('/usr/bin/curl','--proto','=https','--proto-redir','=https','--fail','--location',
        '--silent','--show-error','--retry','2','--max-time','600',url,'-o',out)
    if expected:
        require(sha(out,'sha512' if len(expected)==128 else 'sha256')==expected, 'Tool digest mismatch')


def layout_tools(work):
    dest = work / 'finder'
    dest.mkdir()
    for name, version, signature in WHEELS:
        metadata = work / (name + '.json')
        fetch(f'https://pypi.org/pypi/{name}/{version}/json',metadata)
        record = next(v for v in json.loads(metadata.read_bytes())['urls']
                      if v['digests']['sha256']==signature and v['filename'].endswith('-py3-none-any.whl'))
        require(record['url'].startswith('https://files.pythonhosted.org/'), 'Unexpected wheel provider')
        wheel = work / (name + '.whl')
        fetch(record['url'],wheel,signature)
        with zipfile.ZipFile(wheel) as package:
            require(all(not p.startswith('/') and '..' not in p.split('/') for p in package.namelist()), 'Bad wheel')
            package.extractall(dest)
    os.environ.update(PYTHONPATH=str(dest),DMGPY=sys.executable)
    run(sys.executable,'-B','-c','from ds_store import DSStore; from mac_alias import Alias, osx')


def resolve_dotnet():
    preferred = os.environ.get('DOTNET_ROOT')
    paths = [Path(preferred)/'dotnet' if preferred else None,
             Path(shutil.which('dotnet')) if shutil.which('dotnet') else None,
             Path.home()/'.local/share/craft-tools/dotnet/dotnet', Path.home()/'.dotnet/dotnet',
             Path('/usr/local/share/dotnet/dotnet')]
    for path in paths:
        if path and path.is_file() and os.access(path,os.X_OK):
            result = sp.run([path,'--version'],text=True,capture_output=True,cwd=ROOT)
            if result.returncode == 0 and result.stdout.strip() == SDK:
                return path.resolve().parent
    return None


def environment(work, signing):
    require(platform.system()=='Darwin' and platform.machine() in RUSTUP, 'A Mac is required')
    require(sys.version_info >= (3,9) and __debug__, 'Python 3.9+ without -O is required')
    for name in ['swift','swiftc','lipo','iconutil','codesign','hdiutil','curl','ditto']:
        require(shutil.which(name),f'{name} missing')
    run('/usr/bin/xcrun','--find','swiftc')
    work = work.resolve()
    tmp = work/'tmp'
    tmp.mkdir()
    tools = work/'bin'
    tools.mkdir()
    os.environ.pop('RUSTUP_TOOLCHAIN',None)
    os.environ.update(TMPDIR=str(tmp)+'/', PYTHONDONTWRITEBYTECODE='1', RUSTUP_HOME=str(work/'rustup'),
        CARGO_HOME=str(work/'cargo'),CARGO_TARGET_DIR=str(work/'cargo-target'),
        DOTNET_CLI_HOME=str(work/'dotnet-home'),DOTNET_CLI_TELEMETRY_OPTOUT='1',
        DOTNET_CLI_WORKLOAD_UPDATE_NOTIFY_DISABLE='1',DOTNET_NOLOGO='1',
        NUGET_PACKAGES=str(work/'nuget'),NUGET_HTTP_CACHE_PATH=str(work/'http'),
        NUGET_PLUGINS_CACHE_PATH=str(work/'plugins'),NUGET_SCRATCH=str(work/'scratch'),
        SWIFT_MODULECACHE_PATH=str(work/'swift'),CLANG_MODULE_CACHE_PATH=str(work/'clang'))
    dotnet = resolve_dotnet()
    if not dotnet:
        suffix, signature = DOTNET[platform.machine()]
        url = f'https://builds.dotnet.microsoft.com/dotnet/Sdk/{SDK}/dotnet-sdk-{SDK}-osx-{suffix}.tar.gz'
        archive = work/'dotnet.tar.gz'
        fetch(url,archive,signature)
        dotnet = work/'dotnet'
        dotnet.mkdir()
        run('/usr/bin/tar','-xzf',archive,'-C',dotnet)
    os.environ['DOTNET_ROOT'] = str(dotnet)
    os.environ['PATH'] = os.pathsep.join(map(str,[tools,work/'cargo/bin',dotnet,os.environ['PATH']]))
    for tool, paths in {
        'chromium':['/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
                    '/Applications/Chromium.app/Contents/MacOS/Chromium'],
        'node':['/Applications/ChatGPT.app/Contents/Resources/node'],
    }.items():
        if not shutil.which(tool):
            target = next((f for f in paths if os.access(f,os.X_OK)),None)
            if target:
                link = tools/tool
                link.write_text('#!/bin/sh\nexec "' + target + '" "$@"\n')
                link.chmod(0o700)
    rust_arch, signature = RUSTUP[platform.machine()]
    rustup = work/'rustup-init'
    fetch(f'https://static.rust-lang.org/rustup/archive/1.29.4/{rust_arch}/rustup-init',rustup,signature)
    rustup.chmod(0o700)
    run(rustup,'--no-modify-path','--default-toolchain',RUST,'--profile','minimal','-y')
    run('rustup','target','add','aarch64-apple-darwin','x86_64-apple-darwin','x86_64-pc-windows-msvc')
    require(sp.check_output(['rustc','--version'],text=True).split()[1]==RUST, 'Unexpected Rust version')
    require(sp.check_output(['dotnet','--version'],text=True).strip()==SDK,'Unexpected .NET SDK')
    layout_tools(work)
    if signing:
        jar = work/'jsign-7.7.jar'
        fetch('https://github.com/ebourg/jsign/releases/download/7.7/jsign-7.7.jar',jar,JAR)
        os.environ['JSIGN'] = str(jar)


@contextmanager
def isolated(signing=False):
    saved = dict(os.environ)
    with tempfile.TemporaryDirectory(prefix='rr-tools-') as temp:
        try:
            environment(Path(temp),signing)
            yield Path(temp)
        finally:
            os.environ.clear()
            os.environ.update(saved)


def build(work, full=True, strict=False):
    app = work/'Remote Rium.app'
    exe = work/'Remote Rium.exe'
    qa = work/'qa'
    qa.mkdir(parents=True)
    if full:
        with (work/'tests.log').open('w') as log:
            for script, args in [('Tests/run-core.sh',[]),('Tests/run-app.sh',[qa])]:
                result = sp.run(['bash',script,*args],cwd=ROOT,stdout=log,stderr=sp.STDOUT)
                if result.returncode:
                    log.flush()
                    print('\n'.join((work/'tests.log').read_text(errors='replace').splitlines()[-25:]))
                    raise SystemExit('Validation failed')
        lines = (work/'tests.log').read_text().splitlines()
        for line in lines:
            if line.startswith(('OK ', 'SKIP ', 'test result:')):
                print(line)
        require(not any(s.startswith('FAIL') or strict and s.startswith('SKIP') for s in lines), 'Check the failed or skipped tests')
    run('bash','build-mac.sh',app)
    run('bash','build-windows.sh',exe)
    return app, exe


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('action',choices=['test','build'])
    cli.add_argument('destination',nargs='?',type=Path)
    args = cli.parse_args()
    if args.action == 'build':
        require(args.destination is not None and args.destination.is_dir(), 'Supply an existing output folder')
        outputs = [args.destination.resolve()/f'Remote Rium.{ext}' for ext in ['dmg','exe']]
        require(not any(p.exists() or p.is_symlink() for p in outputs), 'Choose an empty output folder')
    with isolated() as work:
        app, exe = build(work/'test')
        if args.action == 'build':
            disk = work/'Remote Rium.dmg'
            run(sys.executable,'-B','macOS/DiskImage.py',app,disk)
            for src,dst in zip([disk,exe],outputs):
                with src.open('rb') as inp, dst.open('xb') as out:
                    shutil.copyfileobj(inp,out)
                require(sha(src)==sha(dst),'Copy failure')
                print(sha(dst),dst.name)
            print('Local test installers only. No Apple or Windows distribution signing.')


if __name__=='__main__':
    main()
