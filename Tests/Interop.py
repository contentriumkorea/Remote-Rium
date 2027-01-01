"""All four combinations over dedicated loopback connections using synthetic data only."""
import subprocess,sys,time,tempfile
from pathlib import Path

swift,dotnet,*optional=sys.argv[1:]
engines={'Swift':[swift],'.NET':['dotnet',dotnet,'--interop']}
with tempfile.TemporaryDirectory() as tmp:
    port=Path(tmp)/'port'
    subprocess.run([swift,'fixture',tmp],check=True,timeout=42)
    if optional:
        with Path(optional[0]).open("xb") as target:
            target.write((Path(tmp)/"fixture.jpg").read_bytes())
        for frame in [*Path(tmp).glob('*.rrd'), Path(tmp)/'settled.png', Path(tmp)/'text-source.rgba']:
            with (Path(optional[0]).parent/frame.name).open("xb") as target:
                target.write(frame.read_bytes())
    subprocess.run([*engines[".NET"],"admission",tmp],check=True,timeout=15)
    if len(optional)>1:
        marker=Path(tmp)/"mobile-port"
        total=0
        for label,server in engines.items():
            print(f'Host {label} / Viewer WebKit',flush=True)
            with subprocess.Popen([*server,'mobile',tmp]) as proc:
                try:
                    timeout=time.monotonic()+8
                    while not marker.exists() and proc.poll() is None and time.monotonic()<timeout:
                        time.sleep(.03)
                    n=int(marker.read_text())
                    marker.unlink()
                    if not 1024<=n<=65535: raise ValueError("mobile port")
                    result=subprocess.run([optional[1],str(n)],stdout=subprocess.PIPE,text=True,timeout=19)
                    print(result.stdout,end="",flush=True)
                    result.check_returncode()
                    total+=sum(line.startswith("PASS WebKit mobile ") for line in result.stdout.splitlines())
                    if proc.wait(timeout=5)!=0: raise RuntimeError("mobile host checks failed")
                finally:
                    if proc.poll() is None:
                        proc.terminate()
                        proc.wait(timeout=5)
        print(f"OK {total} mobile WebKit checks with Swift and .NET hosts",flush=True)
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
