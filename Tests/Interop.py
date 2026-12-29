"""All four combinations over dedicated loopback connections using synthetic data only."""
import subprocess,sys,time,tempfile
from pathlib import Path

swift,dotnet=sys.argv[1:]
engines={'Swift':[swift],'.NET':['dotnet',dotnet,'--interop']}
with tempfile.TemporaryDirectory() as tmp:
    port=Path(tmp)/'port'
    subprocess.run([swift,'fixture',tmp],check=True,timeout=12)
    subprocess.run([*engines[".NET"],"admission",tmp],check=True,timeout=15)
    for source,server in engines.items():
        for destination,client in engines.items():
            print(f'Host {source} / Viewer {destination}',flush=True)
            with subprocess.Popen([*server,'server',tmp]) as proc:
                try:
                    timeout=time.monotonic()+12
                    while not port.exists() and proc.poll() is None and time.monotonic()<timeout:
                        time.sleep(.03)
                    assert port.is_file()
                    n=int(port.read_text())
                    port.unlink()
                    assert 1024<=n<=65535
                    subprocess.run([*client,'viewer',tmp,str(n)],check=True,timeout=15)
                    assert proc.wait(timeout=6)==0
                finally:
                    if proc.poll() is None:
                        proc.terminate()
                        proc.wait(timeout=5)
print("OK Four reciprocal host and viewer protocol checks")
