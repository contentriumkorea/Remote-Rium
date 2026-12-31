"""Verify the project's own .NET single-file payload, including the exact Rust DLL."""
from pathlib import Path
import struct,sys,zlib,re
exe,dll=map(Path,sys.argv[1:])
data=exe.read_bytes()
def pe(image,library):
    assert image[:2]==b'MZ'
    h=struct.unpack_from('<I',image,60)[0]
    assert image[h:h+4]==b'PE\0\0'
    assert struct.unpack_from('<H',image,h+4)[0]==0x8664
    assert bool(struct.unpack_from('<H',image,h+22)[0]&0x2000)==library
    assert struct.unpack_from('<H',image,h+24)[0]==0x20b
    if not library:assert struct.unpack_from('<H',image,h+24+68)[0]==2
pe(data,False)
# The installed updater relies on these native app-host version resources.
version=re.search(r'<Version>([0-9.]+)</Version>',Path("Windows/RemoteRium.csproj").read_text()).group(1)
for text in ("Remote Rium","Contentrium",version+".0"):
    assert (text+"\0").encode("utf-16le") in data, "Missing Windows file metadata: "+text
# Microsoft.NET.HostModel BundleManifest v6. Read only the output produced by this build.
signature=bytes.fromhex('8b1202b96a612038727b930214d7a03213f5b9e6efae3318ee3b2dce24b36aae')
ref=data.index(signature)
start=struct.unpack_from('<Q',data,ref-8)[0]
pos=start
def take(fmt):
    global pos
    result=struct.unpack_from(fmt,data,pos)
    pos+=struct.calcsize(fmt)
    return result
def dotnet_string():
    global pos
    length=0
    for i in range(5):
        value=take('<B')[0]
        length|=(value&127)<<(7*i)
        if value<128:break
    assert length<4096
    answer=data[pos:pos+length].decode('utf-8')
    pos+=length
    return answer
major,minor,count=take('<III')
assert major==6 and 0<count<4096
dotnet_string()
take('<QQQQQ')
entries={}
for _ in range(count):
    offset,size,compressed,kind=take('<QQQB')
    name=dotnet_string()
    assert name not in entries and 0<offset and offset+(compressed or size)<=start
    entries[name]=(offset,size,compressed,kind)
# Signing a .NET single-file app appends aligned WIN_CERTIFICATE records after its manifest.
pe_header=struct.unpack_from('<I',data,60)[0]
offset,size=struct.unpack_from('<II',data,pe_header+24+112+4*8)
if size:
    assert offset==(pos+7)&~7 and not any(data[pos:offset])
    assert offset+size==len(data) and offset%8==0
    length,revision,kind=struct.unpack_from('<IHH',data,offset)
    assert 8<length<=size and size-length<8 and revision==0x200 and kind==2
else:
    assert offset==0 and pos==len(data)
def read(name,expected):
    offset,size,compressed,kind=entries[name]
    assert kind==expected
    b=data[offset:offset+(compressed or size)]
    body=zlib.decompress(b,-15) if compressed else b
    assert len(body)==size
    return body
rust=read('rium.dll',2)
assert rust==dll.read_bytes()
pe(rust,True)
pe(read('WebView2Loader.dll',2),True)
for name in ('Core','WinForms'):
    read('Microsoft.Web.WebView2.'+name+'.dll',1)
assert 'Microsoft.Web.WebView2.Wpf.dll' not in entries
client=read('Remote Rium.dll',1)
assert b'Web.Connection.jpg' not in client
for resource in ['Home.html','Mobile.html','Lab.html','Viewer.html','Bridge.js','Display.js','Motion.js','WindowsInput.js']:
    src=Path(('Windows/' if resource=='WindowsInput.js' else 'Web/')+resource)
    assert src.read_bytes() in client,resource
for notice in [b'Notices.WebView2',b'Notices.DotNet',b'Notices.WindowsDesktop']:
    assert notice in client
for func in re.findall(rb'rr_[a-z_]+',Path('Windows/Engine.cs').read_bytes()):
    assert func+b'\0' in rust,func
print('OK Windows GUI x64, verified single-file manifest, Rust DLL, WebView2 loader, forms, notices and UI sources')
