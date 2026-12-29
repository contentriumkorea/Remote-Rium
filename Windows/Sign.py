"""Local internal Authenticode identity. The encrypted PFX stays outside the project.
Use only for internal builds. Does not install a certificate as a trusted root.
"""
import hashlib
import os
from pathlib import Path
import secrets
import subprocess
import sys
import tempfile

def run(*args,**kw):
    return subprocess.run(args,check=True,**kw)

def main():
    os.umask(0o077)
    src, destination=map(lambda a:Path(a).resolve(),sys.argv[1:3])
    assert src.is_file() and not destination.exists() and src.suffix==destination.suffix=='.exe'
    java=Path(os.environ['JAVA_HOME'])/'bin'
    jar=Path(os.environ['JSIGN'])
    assert hashlib.sha256(jar.read_bytes()).hexdigest()=='61045bff112a523422fc0a8aa90b45c3606666608ad07b180809adc25dea4db1'
    vault=Path.home()/'Library/Application Support/Remote Rium/Signing'
    assert not vault.is_symlink() and not vault.parent.is_symlink()
    vault.mkdir(mode=0o700,parents=True,exist_ok=True)
    assert vault.stat().st_uid==os.getuid() and vault.stat().st_mode&0o077==0
    pfx=vault/'Internal Windows.p12'
    account='com.contentrium.remoterium'
    service='Remote Rium Windows signing'
    lookup=['/usr/bin/security','find-generic-password','-a',account,'-s',service]
    found=subprocess.run(lookup,capture_output=True)
    # Never silently create a replacement identity when moving the project to another Mac.
    if not pfx.exists() and sys.argv[3:] != ['--initialize-test-identity']:
        raise SystemExit("Original Windows signing identity missing. Test identities require explicit initialization.")
    if found.returncode==44 and not pfx.exists():
        # The password is passed by a private pipe, never as a command-line argument.
        password=secrets.token_hex(36)
        req=f'add-generic-password -a "{account}" -s "{service}" -w "{password}"\n'
        run('/usr/bin/security','-i',input=req.encode(),capture_output=True)
    else:
        assert found.returncode==0, 'Missing Keychain entry for existing local identity'
    password=run(*lookup,'-w',capture_output=True).stdout.decode().strip()
    assert len(password)>=48
    env=dict(os.environ,RR_WINDOWS_LOCAL_SECRET=password)
    alias='remote-rium-internal'
    if not pfx.exists():
        run(java/'keytool','-genkeypair','-alias',alias,'-keystore',pfx,'-storetype','PKCS12',
            '-storepass:env','RR_WINDOWS_LOCAL_SECRET','-keyalg','RSA','-keysize','3072',
            '-sigalg','SHA256withRSA','-validity','730','-dname','CN=Remote Rium Internal Test, O=Contentrium',
            '-ext','bc:critical=ca:false','-ext','ku:critical=digitalSignature','-ext','eku=codeSigning',env=env)
    assert pfx.is_file() and not pfx.is_symlink() and pfx.stat().st_mode&0o077==0
    with tempfile.TemporaryDirectory() as d:
        file=Path(d)/src.name
        file.write_bytes(src.read_bytes())
        run(java/'java','-jar',jar,'sign','--keystore',pfx,'--storepass','env:RR_WINDOWS_LOCAL_SECRET',
           '--alias',alias,'--alg','SHA-256','--name','Remote Rium',file,env=env)
        cert=run(java/'keytool','-exportcert','-alias',alias,'-keystore',pfx,'-storetype','PKCS12',
                 '-storepass:env','RR_WINDOWS_LOCAL_SECRET',capture_output=True,env=env).stdout
        assert len(cert)>500 and cert in file.read_bytes()
        with destination.open('xb') as out:
            out.write(file.read_bytes())
        destination.chmod(0o755)
        print('Certificate SHA-256',hashlib.sha256(cert).hexdigest())
if __name__=='__main__':
    main()
