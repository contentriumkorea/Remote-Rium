using System;
using System.IO;
using System.Linq;
using System.Text.Json;
using RemoteRium;

if (args[0] == "--check-release") { UpdateChecks.Run(args[1]); return; }
if (args[0] == "--verify-update") { UpdateChecks.VerifyReal(args[1],args[2]); return; }
if (args[0] == "--key-map")
{
    // Measure unique physical key identities, not aliases or a keyboard's actual capabilities.
    var observed = new System.Collections.Generic.HashSet<string>();
    var router = new CommandKeys();
    for (uint vk=0; vk<256; ++vk)
    foreach (var extended in new[] { false, true })
    foreach (uint scan in new uint[] { 0, 0x36 })
    {
        router.Reset(false);
        if (!router.Route(vk, scan, extended, true, out var first)) continue;
        if (!first.Down || first.Repeat || first.Exit) throw new InvalidDataException();
        var client = new Input();
        client.Begin(false,false);
        if (client.ApplyKey(first) == null) throw new InvalidDataException(first.Code);
        if (!router.Route(vk, scan, extended, false, out var last)) throw new InvalidDataException(first.Code);
        if (first.Code is "Lang1" or "Lang2") last = first with { Down=false };
        if (last.Down || last.Code != first.Code || client.ApplyKey(last) == null || client.Mods != (first.Code == "CapsLock" ? 16u : 0u))
            throw new InvalidDataException(first.Code);
        observed.Add(first.Code);
    }
    foreach (var (id, name) in Core.Codes.OrderBy(kv=>kv.Key))
    {
        var received = new System.Collections.Generic.List<NativeInput>();
        var host = new WindowsPointer(received.Add, k=>k, 0,0,1,1,1,1);
        var testReceiver = new InputReceiver(host.Perform);
        testReceiver.Accept(JsonSerializer.SerializeToUtf8Bytes(new object[] {
            new { kind="begin" }, new { kind="keydown", code=name }, new { kind="keyup", code=name }, new { kind="end" }
        }));
        ushort key = WindowsPointer.KeyCode(name);
        if (testReceiver.Active || received.Count != (key==0 ? 0 : 2) ||
            received.Any(e=>e.Type!=1 || e.Key!=key) ||
            (key!=0 && ((received[0].KeyFlags&2)!=0 || received[1].KeyFlags!=(received[0].KeyFlags|2))))
            throw new InvalidDataException(name);
        Console.WriteLine($"{id}\t{name}\t{(observed.Contains(name)?1:0)}\t{received.Count/2}");
    }
    return;
}
if (args[0] == "--interop") { await Interop.Run(args); return; }
if (args[0] == "--events")
{
    var live = new Input();
    bool command = false;
    int generation = 0;
    string? line;
    while ((line = Console.ReadLine()) != null)
    {
        using var parsed = JsonDocument.Parse(line);
        var e = parsed.RootElement;
        object[] frames = [];
        switch (e.Text("op"))
        {
            case "toggle":
                uint flags = (uint)e.Number("mods");
                if (Core.rr_hotkey(34, flags) == 1)
                {
                    if (command) frames = live.End().ToArray();
                    else
                    {
                        if (live.Active) live.End();
                        frames = [live.Begin((flags & 16) != 0, false, 3, ++generation)];
                    }
                    command = !command;
                }
                break;
            case "input":
                if (command == e.Flag("basic")) break;
                if (!live.Active && e.Flag("basic") && e.Text("kind") is "mousemove" or "mousedown" or "wheel" or "keydown")
                    frames = [live.Begin(false, false, 3, ++generation, basic:true)];
                if (live.Apply(e, true, false) is object value) frames = [.. frames, value];
                break;
            case "state":
                if (e.Flag("detached") || e.Item("ready").ValueKind == JsonValueKind.False)
                { frames = live.End().ToArray(); command = false; }
                break;
        }
        Console.WriteLine(JsonSerializer.Serialize(new { frames }));
    }
    return;
}
int count = 0;
void Assert(bool ok, string name)
{
    if (!ok) throw new Exception(name);
    count++; Console.WriteLine("PASS " + name);
}
Assert(Core.rr_capture_size(3840,2160) == (2560u << 16 | 1440u) &&
       Core.rr_capture_size(1280,720) == (1280u << 16 | 720u), "Legacy viewer retains the QHD bound without upscaling");
Assert(Core.rr_detail_size(3840,2160) == (3840u<<16|2160u) &&
       Core.rr_detail_size(2880,5120) == (2304u<<16|4096u), "Native 4K and bounded portrait sizes through .NET ABI");
foreach (var wasLocked in new[]{false,true})
{
    var testInput = new Input();
    uint expectedMods=wasLocked ? 0u : 16u;
    var initialEvent=JsonSerializer.SerializeToElement(new {kind="keydown", code="CapsLock", caps=!wasLocked});
    Assert(Input.InitialCaps(initialEvent,!wasLocked)==wasLocked && Input.InitialCaps(initialEvent,wasLocked)==wasLocked &&
           Input.InitialCaps(JsonSerializer.SerializeToElement(new {kind="mousemove"}),wasLocked)==wasLocked,
           "First Caps Lock in ordinary mode starts with the previous lock");
    testInput.Begin(wasLocked,false);
    var toggleKey = new KeyEdge("CapsLock",true,false,!wasLocked);
    Assert(testInput.ApplyKey(toggleKey with {Repeat=true})==null && testInput.Mods==16-expectedMods &&
           testInput.ApplyKey(toggleKey)!=null && testInput.ApplyKey(toggleKey with {Caps=wasLocked})==null &&
           testInput.ApplyKey(toggleKey with {Repeat=true,Caps=wasLocked})==null && testInput.Mods==expectedMods,
           "Only the first accepted lock press updates Windows modifiers");
    Assert(testInput.ApplyKey(toggleKey with { Down=false,Caps=wasLocked })!=null &&
           testInput.ApplyKey(toggleKey with { Down=false,Caps=wasLocked })==null && testInput.Mods==expectedMods &&
           testInput.End().Count==1,"A stale Windows release never flips the lock back");
    var capSink = new System.Collections.Generic.List<NativeInput>();
    var capHost = new WindowsPointer(capSink.Add,k=>k,0,0,1,1,1,1);
    var capReceiver = new InputReceiver(capHost.Perform);
    capReceiver.Accept(JsonSerializer.SerializeToUtf8Bytes(new object[] {
        new {kind="begin",caps=wasLocked}, new {kind="keydown",code="CapsLock",mods=expectedMods},
        new {kind="keydown",code="CapsLock",repeat=true},new {kind="keydown",code="CapsLock"},
        new {kind="keydown",code="KeyA"},new {kind="keydown",code="KeyA",repeat=true}
    }));
    capReceiver.Reset();
    Assert(!capReceiver.Active && capSink.Select(i=>i.Key).SequenceEqual(new ushort[]{20,65,65,65,20}) &&
        capSink.Select(i=>i.KeyFlags&2).SequenceEqual(new uint[]{0,0,0,2,2}),
        "Windows host keeps letter repeats and releases a held Caps Lock once on disconnect");
}
var channel = new VideoChannel();
Assert(!channel.Negotiate(VideoChannel.Option("avc")!) && channel.ShowCursor, "No video codec before negotiation");
channel.Detail=true;
Assert(!channel.ShowCursor && channel.Negotiate("""[{"kind":"video","mode":"direct"}]"""u8) && channel.ShowCursor &&
       channel.Negotiate("""[{"kind":"video","mode":"local"}]"""u8) && !channel.ShowCursor, "One pointer for direct touch and local movement");
Assert(channel.Negotiate(VideoChannel.Option("both")!) && channel.Codec==4 &&
       channel.Negotiate(VideoChannel.Option("image")!) && channel.Codec==1 &&
       !channel.Negotiate(VideoChannel.Option("both")!), "Only one video upgrade and recovery per desktop");
{
    var pane = new VideoChannel();
    Assert(!pane.Negotiate(VideoChannel.ClipRequest) && !pane.Clips, "Clip mode requires the original detail greeting");
    pane.Detail=true;
    Assert(pane.Negotiate(VideoChannel.ClipRequest) && pane.Clips && pane.Negotiate(VideoChannel.Option("avc")!) &&
           !pane.Negotiate(VideoChannel.ClipRequest), "Only a new viewer asks for clipped motion before codec selection");
    var state=new Core.VideoState {Codec=0x103};
    const ulong box=(1280UL<<48)|(256UL<<32)|(960UL<<16)|544;
    Assert(Core.rr_video_step(ref state,3840,2160,0,0,0,out _)==1 &&
        Core.rr_video_step(ref state,3840,2160,box,40,0,out _)==1 &&
        Core.rr_video_step(ref state,3840,2160,box,60,0,out var p)==1 && p.Mode==5 &&
        p.X==1280 && p.Y==256 && p.Width==960 && p.Height==544 && state.Clip==box &&
        Core.rr_video_step(ref state,3840,2160,0,280,0,out p)==1 && p.Mode==1 && p.Width==960 && state.Clip==0,
        "Windows clip and idle recovery share host coordinates");
    var rows=Enumerable.Range(0,6*5*4).Select(i=>(byte)i).ToArray();
    byte[] crop=Array.Empty<byte>();
    var plan=new Core.VideoPlan{X=1,Y=2,Width=3,Height=2,Mode=5};
    var small=Core.VideoRows(rows,6,5,plan,ref crop);
    Assert(small.SequenceEqual(rows.Skip(52).Take(12).Concat(rows.Skip(76).Take(12))) &&
           ReferenceEquals(small,Core.VideoRows(rows,6,5,plan,ref crop)), "Windows cropped BGRA rows preserve pitch and storage");
    plan.X=5;
    bool invalid=false;
    try{Core.VideoRows(rows,6,5,plan,ref crop);}catch(ArgumentException){invalid=true;}
    Assert(invalid && ReferenceEquals(rows,Core.VideoRows(rows,6,5,new Core.VideoPlan{Width=6,Height=5},ref crop))
        && crop.Length==0,"Invalid clip rejected and full surface reused without copying");
}
var memory = System.Runtime.InteropServices.Marshal.AllocHGlobal(1600);
try
{
    Core.VideoState packedState=default;
    byte[] source=new byte[1600], shadow=new byte[17*17*4];
    source[16*88+67]=127;
    System.Runtime.InteropServices.Marshal.Copy(source,0,memory,source.Length);
    Assert(Core.rr_regions(memory,1600,88,17,17,shadow,(uint)shadow.Length,ref packedState)==0x0010001000010001UL &&
           shadow[^1]==127 && Core.rr_regions(memory,1600,88,17,17,shadow,(uint)shadow.Length,ref packedState)==0,
           "Padded Windows rows and final pixel update the packed shadow");
}
finally { System.Runtime.InteropServices.Marshal.FreeHGlobal(memory); }
{
    const int w=1025, h=513;
    byte[] change=new byte[w*h*4], last=new byte[w*h*4];
    var sparse=new Core.VideoState{Width=w,Height=h,Codec=3,NextRow=h};
    var sparseMemory=System.Runtime.InteropServices.Marshal.AllocHGlobal(change.Length);
    try
    {
        ulong Scan()
        {
            System.Runtime.InteropServices.Marshal.Copy(change,0,sparseMemory,change.Length);
            return Core.rr_regions(sparseMemory,(uint)change.Length,w*4,w,h,last,(uint)last.Length,ref sparse);
        }
        change[0]=1;change[^1]=8;
        ulong first=Scan();
        Assert(first==0x0000000000100010UL && sparse.Pending==0x0400020000010001UL &&
            Core.rr_video_step(ref sparse,w,h,first,20,0,out var p)==1 && p.Mode==2 && p.Width==16,
            "Windows sends one small PNG for two far changes and holds the other coordinates");
        change[0]=2;change[^1]=9;
        ulong second=Scan();
        Assert(second==0x0400020000010001UL && last[0]==2 && last[^1]==9 &&
            Core.rr_video_step(ref sparse,w,h,second,40,0,out p)==1 && p.Mode==2 && p.X==1024 && p.Y==512,
            "Windows uses new pixels for the waiting edge at an odd desktop size");
        ulong third=Scan();
        Assert(Core.rr_video_step(ref sparse,w,h,third,60,0,out p)==1 && p.Mode==2 && p.X==0 &&
               sparse.Pending==0 && Scan()==0,
            "Windows drains sparse changes after one unchanged capture");
        change[0]=7;change[4*(w-1)]=12;change[4*w*(h-1)]=14;change[^1]=23;
        ulong corner=Scan();
        Assert(corner==0x0000000000100010UL && sparse.Pending==0x0400000000010010UL &&
            sparse.Pending2==0x0000020000100001UL && sparse.Pending3==0x0400020000010001UL &&
            Core.rr_video_step(ref sparse,w,h,corner,80,0,out p)==1 && p.Mode==2 && p.X==0 && p.Y==0,
            "Windows retains three clipped coordinates after sending the first of four corners");
        change[4*(w-1)]=87;change[0]=45;
        corner=Scan();
        Assert(corner==0x0400000000010010UL && last[4*(w-1)]==87 &&
            Core.rr_video_step(ref sparse,w,h,corner,96,0,out p)==1 && p.Mode==2 && p.X==1024 && p.Y==0 &&
            Core.rr_video_followup(ref sparse,99,3)==0,
            "Windows recrops the waiting corner and never spends its slot on a background refresh");
        var boxes=new System.Collections.Generic.List<(uint,uint)>();
        for(uint i=0;i<3;i++)
        {
            if (Core.rr_video_step(ref sparse,w,h,0,100+i,0,out p)==1 && p.Mode==2) boxes.Add((p.X,p.Y));
        }
        Assert(boxes.SequenceEqual(new (uint,uint)[]{(0,512),(1024,512),(0,0)}) &&
            (sparse.Pending|sparse.Pending2|sparse.Pending3)==0 && Scan()==0,
            "Windows drains three remaining regions in order without an extra screen capture");
        change[0]=93;change[4*(w-1)]=61;change[4*w*(h-1)]=17;change[^1]=47;change[4*(w*212+400)]=114;
        Assert(Scan()==((ulong)w<<16|h) && (sparse.Pending|sparse.Pending2|sparse.Pending3)==0,
            "Windows uses a complete frame for five separated changes");
    }
    finally {System.Runtime.InteropServices.Marshal.FreeHGlobal(sparseMemory);}
}
{
    const int w=1024,h=640;
    byte[] current=new byte[w*h*4],previousPixels=new byte[w*h*4];
    const ulong area=(64UL<<48)|(64UL<<32)|(512UL<<16)|400;
    var s=new Core.VideoState{Width=w,Height=h,Preview=2,Clip=area,Codec=0x104,Burst=1,Movement=40};
    var addr=System.Runtime.InteropServices.Marshal.AllocHGlobal(current.Length);
    try
    {
        ulong Both(byte value)
        {
            current[(w*64+64)*4]=value;current[(w*463+575)*4]=value;
            current[(w*224+904)*4]=value;
            System.Runtime.InteropServices.Marshal.Copy(current,0,addr,current.Length);
            return Core.rr_regions(addr,(uint)current.Length,w*4,w,h,previousPixels,(uint)previousPixels.Length,ref s);
        }
        var delta=Both(1);
        Assert(Core.rr_video_step(ref s,w,h,delta,56,4,out var p)==1 && p.Mode==2 && p.X==896 && s.Pending==area,
            "Windows isolates a notification beside ongoing video");
        Assert(Core.rr_video_followup(ref s,59,3)==1 && Core.rr_video_followup(ref s,60,4)==0 &&
            Core.rr_video_step(ref s,w,h,0,59,3,out p)==1 && p.Mode==5 && p.Width==512 && s.Pending==0,
            "Windows uses exactly one more normal credit to refresh the movie");
        delta=Both(2);
        Assert(Core.rr_video_step(ref s,w,h,delta,80,93,out p)==1 && p.Mode==2 && Core.rr_video_followup(ref s,85,1)==0,
            "Windows backs off under slow acknowledgement");
        delta=Both(3);
        Assert(Core.rr_video_step(ref s,w,h,delta,110,99,out p)==1 && p.Mode==5 && previousPixels[(w*224+904)*4]==3 &&
            Core.rr_video_step(ref s,w,h,0,131,10,out p)==1 && p.Mode==2 && p.X==896 && s.Pending==0,
            "Windows retains the most recent pixels of a deferred mark");
        // The same Rust state crosses the Windows ABI with three pending slots.
        current[0]=7;current[4*(w*624+16)]=8;
        delta=Both(4);
        Assert(Core.rr_video_step(ref s,w,h,delta,143,97,out p)==1 && p.Mode==2 && p.X==0 && p.Y==0 &&
            s.Pending==area && s.Pending2!=0 && s.Pending3!=0 && Core.rr_video_followup(ref s,145,2)==0,
            "Windows keeps the movie and two remaining marks ordered behind the first one");
        current[0]=9;current[4*(w*624+16)]=10;
        delta=Both(5);
        Assert(Core.rr_video_step(ref s,w,h,delta,172,91,out p)==1 && p.Mode==5 && p.Width==512 &&
            previousPixels[0]==9 && previousPixels[4*(w*624+16)]==10 && previousPixels[4*(w*224+904)]==5,
            "Windows refreshes the clipped movie before a second change can starve it");
        var pending=new System.Collections.Generic.List<(uint,uint)>();
        for(uint i=0;i<3;i++) {
            if(Core.rr_video_step(ref s,w,h,0,178+i,3,out p)==1 && p.Mode==2) pending.Add((p.X,p.Y));
        }
        Assert(pending.SequenceEqual(new (uint,uint)[]{(896,224),(16,624),(0,0)}) &&
               (s.Pending|s.Pending2|s.Pending3)==0 && s.Clip==area,
            "Windows redraws all three waiting marks in order without resetting the running video");
        Array.Clear(current);Array.Clear(previousPixels);
        s=new Core.VideoState{Width=w,Height=h,Codec=0x103};
        for(int y=64;y<464;y++) Array.Fill(current,(byte)5,4*(y*w+64),4*512);
        current[4*(w*224+704)]=5;current[4*(w*592+24)]=5;
        delta=Both(5);
        Assert(delta==area && Core.rr_video_step(ref s,w,h,delta,300,3,out p)==1 && p.Mode==1 && p.Width==512 &&
               s.Clip==area && s.Pending!=0 && s.Pending2!=0 && s.Pending3!=0,
            "Windows starts with one still and keeps all three distant marks including those on the same row");
        pending.Clear();
        for(uint t=303;t<=309;t+=3) {
            if(Core.rr_video_followup(ref s,t,3)==1 && Core.rr_video_step(ref s,w,h,0,t,3,out p)==1 && p.Mode==2)
                pending.Add((p.X,p.Y));
        }
        Assert(pending.Count==3 && pending.Contains((704,224)) && pending.Contains((896,224)) &&
               pending.Contains((16,592)) && Core.rr_video_followup(ref s,312,3)==0,
            "Windows consumes one normal transmission per startup patch");
        Array.Clear(current);
        delta=Both(0);
        Assert(Core.rr_video_step(ref s,w,h,delta,317,2,out p)==1 && p.Mode==5 && p.X==64 && p.Width==512 &&
               s.Clip==area && s.Pending3!=0,
            "A single startup notice cannot enlarge the following Windows video");
        s=new Core.VideoState{Width=w,Height=h,Codec=0x103,Burst=1,Preview=2,Movement=380};
        for(uint j=0;j<=24;j++) {
            if(Core.rr_video_step(ref s,w,h,area,397+17*j,3,out p)!=1 || p.Mode!=5 ||
               p.Width!=(j<24 ? w:512)) throw new InvalidOperationException();
        }
        Assert(s.Clip==area && s.Tile==1 && s.LastReturn==805 &&
               Core.rr_video_followup(ref s,808,3)==1 && s.Granted==1,
            "Windows resumes the movie at the same coordinates after a stable 408 ms");
        Assert(Core.rr_video_step(ref s,w,h,0,808,3,out p)==1 && p.Mode==3 && p.Y+p.Height<=64 &&
               Core.rr_video_polish(ref s,in p,65536)==1 && Core.rr_video_polish(ref s,in p,65537)==0 &&
               Core.rr_video_followup(ref s,809,1)==0,
            "Windows receives one bounded lossless strip above the movie per spare credit");
        Assert(Core.rr_video_step(ref s,w,h,area,822,3,out p)==1 && Core.rr_video_followup(ref s,825,3)==1 &&
               Core.rr_video_step(ref s,h,w,0,826,1,out p)==1 && p.Width==h && p.Height==w &&
               s.Clip==0 && s.Probe==0 && s.Tile==0 && s.Granted==0,
            "Windows rotation clears both the restored clip and any pending background repair");
    }
    finally {System.Runtime.InteropServices.Marshal.FreeHGlobal(addr);}
}
var vs=new Core.VideoState { Codec=3 };
const ulong whole=0x000000000f000870UL;
Assert(Core.rr_video_step(ref vs,3840,2160,whole,10,0,out var vp)==1 && vp.Mode==1 &&
       Core.rr_video_step(ref vs,3840,2160,whole,40,0,out vp)==1 && vp.Mode==1 &&
       Core.rr_video_step(ref vs,3840,2160,whole,70,0,out vp)==1 && vp.Mode==5 &&
       Core.rr_video_step(ref vs,3840,2160,0,300,0,out vp)==1 && vp.Mode==1 && vp.Width==3840,
       "Windows uses video only during sustained motion and refreshes on idle");
Assert(Core.rr_video_step(ref vs,3840,2160,0,410,0,out vp)==1 && vp.Mode==3 &&
       Core.rr_video_polish(ref vs,in vp,262145)==0 && vs.Part==1 &&
       Core.rr_video_step(ref vs,3840,2160,0,455,0,out vp)==1 && vp.Mode==3 && vp.X==0 && vp.Width==960 &&
       Core.rr_video_polish(ref vs,in vp,65536)==1 &&
       Core.rr_video_step(ref vs,3840,2160,0,500,0,out vp)==1 && vp.X==960 &&
       Core.rr_video_polish(ref vs,in vp,65537)==0 &&
       Core.rr_video_step(ref vs,3840,2160,whole,520,0,out vp)==1 && vs.Part==0,
       "Windows shares the bounded split plan with Rust and drops queued tiles on motion");
{
    var activity=new Core.VideoState();
    const ulong marker=0x0060005000200020UL;
    int rows=0,bands=0,front=0;
    bool valid=Core.rr_video_step(ref activity,3840,2160,0,1000,0,out var plan)==1 && plan.Mode==1;
    for(uint n=1;n<=180;n++)
    {
        uint t=1000+17*n;
        if (Core.rr_video_step(ref activity,3840,2160,marker,t,0,out plan)==1 &&
            plan.Mode==2 && plan.X==96 && plan.Y==80 && plan.Width==32 && plan.Height==32) front++;
        if (Core.rr_video_followup(ref activity,t+3,3)==1)
        {
            valid &= Core.rr_video_step(ref activity,3840,2160,0,t+3,3,out plan)==1 &&
                plan.Mode==3 && plan.Width==3840 && plan.Y==rows &&
                Core.rr_video_polish(ref activity,in plan,32000)==1;
            bands++;rows+=(int)plan.Height;
        }
        valid &= Core.rr_video_followup(ref activity,t+4,1)==0;
    }
    Assert(front==180 && valid,"Windows sends all foreground changes first and never spends a spare credit twice");
    Assert(rows==2160 && bands==16 && activity.FollowupAt==0 && activity.Pending==0,
        "Windows background recovery finishes during continuous small changes");
    activity=default;
    Assert(Core.rr_video_step(ref activity,3840,2160,0,100,0,out plan)==1 &&
        Core.rr_video_step(ref activity,3840,2160,marker,420,0,out plan)==1 &&
        Core.rr_video_followup(ref activity,425,18)==0 &&
        Core.rr_video_step(ref activity,3840,2160,marker,480,0,out plan)==1 &&
        Core.rr_video_followup(ref activity,530,5)==0 && activity.NextRow==0,
        "Windows protects foreground frames on slow delivery and ignores stale credits");
}
var defaults = new InstallPreferences(true,true);
foreach (var receive in new[] { false, true })
foreach (var login in new[] { false, true })
{
    var selection = new InstallPreferences(receive,login);
    using var choice = JsonDocument.Parse(JsonSerializer.Serialize(new {receive,login}));
    var observed = InstallPreferences.Selection(selection.Arguments(true), true, false);
    Assert(InstallPreferences.Parse(choice.RootElement) == selection && observed == selection &&
        selection.InitialAccess.Pending == receive && selection.InitialAccess.Paused == !receive,
        $"Windows install choices receive={receive} login={login}");
}
Assert(InstallPreferences.Parse(JsonSerializer.SerializeToElement(new { receive=true })) == null &&
    InstallPreferences.Parse(JsonSerializer.SerializeToElement(new { receive="false", login=true })) == null,
    "Windows install request requires two booleans");
Assert(defaults.Arguments(false).Length == 0 &&
    InstallPreferences.Selection(defaults.Arguments(true),true,true) == null &&
    InstallPreferences.Selection(defaults.Arguments(true),false,false) == null &&
    InstallPreferences.Selection(["--background"],true,false) == null,
    "Updater, prior settings and portable run never arm first-install options");
Assert(InstallPreferences.Background(true,["--background"]) &&
    !InstallPreferences.Background(false,["--background"]) &&
    !InstallPreferences.Background(true,defaults.Arguments(true)) && !InstallPreferences.Background(true,[]),
    "Windows login starts in tray, installer and manual launches show the list");
var previous = JsonSerializer.Deserialize<Access>("""{"Owner":"me@42","Paused":true,"Sound":false}""");
Assert(previous == new Access("me@42", Paused:true) && !JsonSerializer.Serialize(previous).Contains("Sound"),
    "Windows retains previous reception choice and drops obsolete audio setting");
var saved = new Access("me@42");
Assert(saved.WaitingForNetwork(null) && !saved.Enabled(null) &&
    !(saved with { Paused=true }).WaitingForNetwork(null) && !Access.Disabled.WaitingForNetwork(null),
    "Offline Windows reception stays visible, never authorizes, and can be paused");
var json = File.ReadAllText(args[0]);
var inv = Inventory.Parse(json);
Assert(inv.Dns && inv.Running && inv.Sharees == 1 && inv.Self?.CanOpen == false, "Inventory, own machine and sharing");
Assert(inv.Peers.Count == 7 && inv.Peers.Count(p => p.CanOpen) == 1 && inv.Peers[0].Host == "edit01.example.ts.net", "Only a unique online computer opens");
Assert(!inv.Peers.Single(p => p.Id == "phone").CanCheck && inv.Peers.Single(p => p.Id == "missing").Name == "title", "Phone remains visible without probing");
Assert(!inv.Peers.Single(p => p.Id == "expired").Online && inv.Peers.Single(p => p.Id == "bad").Host == "", "Expired or invalid targets");
Assert(Inventory.Parse(json.Replace("Running", "Stopped")).Peers.Count == 0, "No cached peers when stopped");
var me = inv.Self!;
var pc = inv.Peers[0];
Assert(inv.Candidate("100.80.32.12") is { Id:"phone", Computer:false, CanOpen:false, CanCheck:false },
    "Mobile peer can request the browser page but cannot be probed as a host");
var guest = inv.Candidate("100.82.42.102")!;
Assert(inv.Peers.Contains(guest) && !guest.CanCheck && !me.Routes(guest).Any(),
    "Share recipients appear without a reverse route or probe");
Assert(me.Routes(pc with { IPs = [.. pc.IPs, "fd7a:115c:a1e0::42"] }).Count() == 2, "Dual stack, no non-Tailscale route");
var history = new PeerChecks();
var more = pc with { Id = "more", IPs = ["100.80.32.44"] };
history.Record(pc.Id, Check.Ready, 100_000);
var pair = inv with { Peers = [pc, more] };
var next = history.Refresh(inv with { Peers = [pc, more, guest, inv.Candidate("100.80.32.12")!] }, inv);
Assert(next.SequenceEqual([more, pc]) && history.Status(pc.Id, 110_000) == Check.Ready,
    "Keep the list stable and check unseen computers first");
Assert(history.Status(pc.Id, 130_000) == Check.Pending, "Do not display stale readiness after 30 seconds");
history.Record(more.Id, Check.Busy, 125_000);
Assert(history.Refresh(pair, pair).SequenceEqual([pc, more]), "Oldest completed probe gets the first free slot");
_ = history.Refresh(inv with { Peers = [pc with { IPs = ["100.80.32.29"] }] }, inv);
Assert(history.Status(pc.Id, 111_000) == Check.Pending, "Address change drops old status");
history.Record(pc.Id, Check.Ready, 100_000);
_ = history.Refresh(inv with { Self = me with { User = me.User + 1 } }, inv);
Assert(history.Status(pc.Id, 110_000) == Check.Pending, "Local account change clears status");
history.Record(pc.Id, Check.Ready, 100_000);
Assert(history.Refresh(inv with { Peers = [pc with { InboundOnly = true }] }, inv).Length == 0 &&
    history.Status(pc.Id, 110_000) == Check.Pending, "One-way shares cannot retain an outbound state");
var grant = new Access(me.Account);
Assert(me.Route(pc) == ("100.80.32.10", "100.80.32.11") && !guest.CanOpen, "Numeric addresses and one-way shares");
Assert(!Access.Disabled.Allows(me, pc, true) && grant.Allows(me, pc, true) && grant.Allows(me, guest, true), "Direct access for verified Tailscale peers");
Assert(!grant.Allows(me, guest, false) && grant.Allows(me, guest with { Tagged = true }, true) &&
    !grant.Allows(me with { User = 500 }, guest, true), "Verify identity and stop on local account change");
var redacted = json.Replace("\"DNSName\": \"shared.example.ts.net.\"", "\"HostName\":\"device-of-shared-to-user\",\"DNSName\":\"\"")
    .Replace("\"Peer\": {", "\"User\":{\"90\":{\"DisplayName\":\"디자인팀\"}},\"Peer\":{");
Assert(Inventory.Parse(redacted).Candidate("100.82.42.102") is { Name: "디자인팀 · 42.102", HiddenName: true, CanOpen: false },
    "Redacted name uses display name and IP, preserves share direction");
Assert(Inventory.Parse(redacted.Replace("디자인팀", "test@example.com")).Candidate("100.82.42.102")?.Name == "공유 기기 · 42.102",
    "Hide login addresses in labels");
string identity = """{"Node":{"StableID":"target","User":10,"Addresses":["100.80.32.11/32"]}}""";
Assert(Network.Identity(pc, "100.80.32.11", identity) && !Network.Identity(pc, "100.80.32.11", identity.Replace("/32", "/24")), "Verify owner, address and stable ID");
Assert(Inventory.Parse(json.Replace("edit01.example.ts.net.", "", StringComparison.OrdinalIgnoreCase)).Peers[0].CanOpen, "No DNS requirement");
Assert(Core.Address("100.70.32.1") != "" && Core.Address("fd7a:115c:a1e0::abcd:e") != "" && Core.Address("127.0.0.1") == "" && Core.Address("100.100.100.100") == "" && Core.Address("0.0.0.0") == "", "No LAN, loopback or wildcard endpoint");
Assert(Core.rr_hotkey(Core.Ids["KeyI"], 3) == 1 && Core.rr_hotkey(Core.Ids["KeyI"], 7) == 0, "Exact toggle");
var input = new Input();
object? Apply(object o) => input.Apply(JsonSerializer.SerializeToElement(o), true, false);
Assert(Apply(new { kind = "keydown", code = "KeyA" }) == null, "Detached session blocks input");
input.Begin(false, false);
foreach (var code in new[] { "ControlLeft", "ControlRight", "AltLeft", "ShiftRight", "MetaRight", "Fn", "F24" })
    if (Apply(new { kind = "keydown", code }) == null) throw new Exception(code);
Assert(input.Mods == 15, "Both sides, Fn and F24");
Apply(new { kind = "keyup", code = "ControlRight" });
Assert(input.Mods == 15, "One of two Control keys released");
for (int i = 0; i < 5; i++) Apply(new { kind = "mousedown", button = i, x = .4, y = .8, clicks = 1 });
Assert(input.Buttons == 31, "All mouse buttons");
var wheel = Apply(new { kind = "wheel", dx = -12, dy = 48 });
Assert(JsonSerializer.SerializeToElement(wheel).Number("dx") == -12, "Horizontal scroll");
Apply(new { kind = "mousedown", button = 5 });
Assert(Apply(new { kind = "keydown", code = "F13" }) == null && Apply(new { kind = "mouseup", button = 5 }) == null, "Mouse 6 and F13 tracked separately");
var end = input.End();
Assert(end.Count == 13 && JsonSerializer.SerializeToElement(end[0]).Text("kind") == "mouseup" && !input.Active && input.Buttons == 0 && input.Mods == 0 && input.End().Count == 0, "Disconnect releases every input");
{
    var typed = new System.Collections.Generic.List<NativeInput>();
    var mobilePointer = new WindowsPointer(typed.Add,k=>k,0,0,1,1,1,1);
    var phone = new InputReceiver(mobilePointer.Perform,true);
    phone.Accept("""[{"kind":"begin"}]"""u8.ToArray());
    string sample = "한글🙂";
    phone.Accept(JsonSerializer.SerializeToUtf8Bytes(new[]{new { kind="text", text=sample }}));
    Assert(typed.Count == sample.Length*2 && typed.Select((e,i) => e.Type==1 && e.Key==0 &&
        e.Scan==sample[i/2] && e.KeyFlags==(i%2==0?4:6)).All(item=>item),
        "Windows mobile text preserves Korean and supplementary Unicode without clipboard events");
    foreach (var item in new object[]{ new { kind="keydown", code="MetaLeft" }, new { kind="text", text="A\nB" },
        new { kind="text", text=new string('A',129) } })
    {
        try { phone.Accept(JsonSerializer.SerializeToUtf8Bytes(new[]{item})); throw new Exception("Unexpected browser input"); }
        catch (InvalidDataException) {}
    }
    Assert(typed.Count == sample.Length*2, "Windows browser input rejects desktop modifiers, control characters and oversized text");
    typed.Clear();
    string[] parts = [new string('가',127), "👩‍💻"+new string('나',123),
        ..Enumerable.Repeat(new string('나',128),5),new string('나',126)+"🙂","끝"];
    foreach (var part in parts)
        phone.Accept(JsonSerializer.SerializeToUtf8Bytes(new[]{new { kind="text",text=part }}));
    string longText=string.Concat(parts);
    Assert(longText.Length==1024 && typed.Count==2048 && typed.Select((eventData,i) =>
        eventData.Type==1 && eventData.Key==0 && eventData.Scan==longText[i/2] && eventData.KeyFlags==(i%2==0?4:6)).All(valid=>valid),
        "Windows 1024-unit mobile draft reaches the event boundary once in order");
    phone.Reset();
}
var native = new System.Collections.Generic.List<NativeInput>();
var pointer = new WindowsPointer(native.Add, k => k, 1920, 0, 1920, 1080, 3840, 1080);
var receiver = new InputReceiver(pointer.Perform);
receiver.Accept(File.ReadAllBytes("Tests/events.json"));
Assert(native.Count == 9 && native[0].Key == 91 && native[0].KeyFlags == 1 && native[1].Key == 'C', "Windows virtual-key translation and extended bit");
Assert(native[2].MouseFlags == 0xc001 && native[2].X > 32768 && native[3].MouseFlags == 2 &&
    native[5].MouseFlags == 128 && native[5].Data == 2, "Windows multi-display coordinates and XBUTTON2");
Assert(native[7].MouseFlags == 0x800 && native[8].MouseFlags == 0x1000, "Windows vertical and horizontal wheel packets");
receiver.Reset();
Assert(!receiver.Active && native[^1].Key == 91 && native[^1].KeyFlags == 3 && native[^2].Key == 'C' && native[^2].KeyFlags == 2, "Windows simulated disconnect key releases");
Assert(Enumerable.Range(1, 24).All(n => WindowsPointer.KeyCode("F" + n) == 111 + n) &&
    WindowsPointer.KeyCode("AltRight") == 165 && WindowsPointer.KeyCode("Lang1") == 21 &&
    WindowsPointer.KeyCode("ControlRight") == 163, "Windows F1 to F24, Korean IME and right-side modifiers");
{
    var trace = new System.Collections.Generic.List<NativeInput>();
    var sink = new WindowsPointer(trace.Add,k=>k,0,0,161,100,161,100);
    var instance = new InputReceiver(sink.Perform);
    void Emit(params object[] items) => instance.Accept(JsonSerializer.SerializeToUtf8Bytes(items));
    void Pinch(params double[] values) {
        Emit(new {kind="gesturestart",x=.3,y=.7});
        foreach(double amount in values) Emit(new {kind="gesturechange",x=.3,y=.7,amount});
        Emit(new {kind="gestureend",x=.3,y=.7});
    }
    Emit(new {kind="begin"});
    Pinch(.05); Pinch(.05);
    Assert(trace.Count==0,"Windows separate sub-threshold pinches produce no cursor or keyboard events");
    Pinch(.05,.03,.17,-.08);
    Assert(trace.Where(e=>e.MouseFlags==0x800).Select(e=>unchecked((int)e.Data)).SequenceEqual(new[]{120,120,120,-120}) &&
        trace.Count(e=>e.Key==162 && e.KeyFlags==0)==3 && trace.Count(e=>e.Key==162 && e.KeyFlags==2)==3,
        "Windows pinch steps preserve the remainder with one Ctrl pair per change");
    trace.Clear();
    Emit(new {kind="keydown",code="ControlRight"},new{kind="mousedown",x=.3,y=.7,button=4});
    Pinch(.23);
    Assert(trace.Count(e=>e.Type==1)==1 && trace[0].Key==163 && trace.Count(e=>e.MouseFlags==0x800)==2,
        "Windows held right Ctrl is not reissued or released by pinch");
    instance.Reset();
    Assert(trace.Count(e=>e.Key==163&&e.KeyFlags==3)==1 && trace.Count(e=>e.MouseFlags==256&&e.Data==2)==1,
        "Windows mixed input releases right Ctrl and XBUTTON2 exactly once");
    trace.Clear();
    var small=new {kind="wheel",x=.4,y=.5,dx=0,dy=-6,pinch=true};
    Emit(new {kind="begin"},small,new {kind="wheel",x=.4,y=.5,dx=15,dy=4},small);
    Assert(trace.Count(e=>e.Type==1)==0 && trace.Count(e=>e.MouseFlags==0x800)==1 && trace.Count(e=>e.MouseFlags==0x1000)==1,
        "Windows wheel and side scroll keep their own units between zoom packets");
    instance.Reset();
    trace.Clear();
    Emit(new {kind="begin"},new {kind="wheel",x=.5,y=.5,lines=true,dx=-32,dy=64});
    bool Wheel(int v,int h) => trace.Count==3 && trace[1].MouseFlags==0x800 && trace[2].MouseFlags==0x1000 &&
        unchecked((int)trace[1].Data)==v && unchecked((int)trace[2].Data)==h;
    Assert(Wheel(-240,-120),"Windows line wheel preserves one horizontal and two vertical notches");
    trace.Clear();
    Emit(new {kind="wheel",x=.5,y=.5,lines=false,dx=-693,dy=390});
    Assert(Wheel(-468,-831),"Windows page travel preserves width and height independently");
    instance.Reset();
    trace.Clear();
    var micro=new {kind="wheel",x=.5,y=.5,lines=false,dx=-.25,dy=.5};
    Emit(new {kind="begin"},micro,micro,micro,micro);
    Assert(trace.Where(e=>e.MouseFlags==0x800).Select(e=>unchecked((int)e.Data)).Sum()==-2 &&
           trace.Where(e=>e.MouseFlags==0x1000).Select(e=>unchecked((int)e.Data)).Sum()==-1,
           "Windows accumulates fractional touchpad motion on both axes");
    instance.Reset();
}
var keys = new CommandKeys();
bool Route(uint vk, bool down, out KeyEdge edge, bool extended = false, uint sc = 0) =>
    keys.Route(vk, sc, extended, down, out edge);
keys.Reset(false);
Assert(!Route(0x11, false, out _) && !Route(0x10, false, out _) && !Route(0x49, false, out _),
    "Initial toggle releases do not strand local modifiers");
keys.Reset(false, toggleHeld:true, entryModifiers:3);
Assert(!Route(0x49,false,out _) && Route(0x49,true,out var secondTap) && secondTap.Exit,
    "Hold Ctrl Shift and tap I twice to return to local control");
keys.Reset(false, toggleHeld:true, entryModifiers:3);
Assert(!Route(0x49,false,out _) && !Route(0x10,false,out _) && !Route(0x11,false,out _) &&
       Route(0x49,true,out var normalI) && normalI.Code=="KeyI" && !normalI.Exit,
    "Released entry prefix cannot swallow a normal letter I");
keys.Reset(false, toggleHeld:true);
Assert(!Route(0x49,true,out _) && !Route(0x49,true,out _) && !Route(0x49,false,out _) &&
    Route(0x49,true,out var nextLetter) && !nextLetter.Repeat && nextLetter.Code == "KeyI" &&
    Route(0x49,false,out _), "Held entry toggle stays local until released, next letter reaches the host");
Assert(Route(0x12, true, out var alt) && alt.Code == "AltLeft" &&
    Route(0x09, true, out var tab) && tab.Code == "Tab" && !tab.Repeat &&
    Route(0x09, true, out tab) && tab.Repeat && Route(0x09, false, out tab) && !tab.Down &&
    Route(0x12, false, out alt) && !alt.Down, "Windows Alt Tab and auto-repeat routed as physical edges");
Assert(Route(0x5b, true, out var logo) && logo.Code=="MetaLeft" && Route(0x44,true,out var desk) &&
    desk.Code=="KeyD" && Route(0x44,false,out _) && Route(0x5b,false,out _),"Windows desktop command mapped");
Assert(Route(0x11,true,out _,true) && Route(0x10,true,out _,false,54) && Route(0x49,true,out var off) && off.Exit &&
    Route(0x49,true,out var repeatedOff) && !repeatedOff.Exit, "Native Ctrl Shift I detaches once and suppresses repeat");
keys.Reset(true);
Assert(Route(0xA3,true,out _) && Route(0xA1,true,out _) && Route(0x12,true,out _,true) &&
    Route(0x49,true,out var chord) && !chord.Exit && chord.Code=="KeyI","Extra modifiers preserve Ctrl Shift Alt I");
keys.Reset(true);
Assert(Route(0x14,true,out var changed) && !changed.Caps && Route(0x14,true,out changed) && !changed.Caps &&
    Route(0x14,false,out changed) && !changed.Caps, "Caps Lock changes once per down edge");
Assert(!Route(0xE7,true,out _) && !Route(0xEE,true,out _), "Unknown and character injection codes are ignored");
Assert(Route(0x15,true,out var korean) && korean.Code=="Lang1" &&
       Route(0x15,true,out korean) && !korean.Repeat && Route(0x19,true,out var hanja) && hanja.Code=="Lang2",
       "Korean keys work without a hardware release event");
Assert(Enumerable.Range(0,256).All(vk => {
    uint id=Core.rr_win_key((uint)vk,0,0);
    if (id==Core.None || vk is 16 or 17 or 18) return true;
    return WindowsPointer.KeyCode(Core.Codes[id]) == vk;
}), "Every mapped Windows key has a return path");
Assert(Korean.Choose(0x409, [0x409,0x412]) == 0x412 && Korean.Choose(0x409,[0x409,0x411])==0 &&
    Korean.Choose(unchecked((nint)0xE0010412u), [0x412]) == unchecked((nint)0xE0010412u),
    "Choose installed Korean IME and preserve current Korean layout");
Assert(Korean.NeedsKey(true,true,true,true) && Korean.NeedsKey(true,false,true,false) &&
    !Korean.NeedsKey(true,false,true,true) && !Korean.NeedsKey(false,true,true,false) &&
    !Korean.NeedsKey(true,false,false,false),"Korean IME selection avoids double switches or wrong window");
native.Clear();
int requests = 0;
var targetKeys = new WindowsPointer(native.Add,k=>k,0,0,1920,1080,1920,1080,()=>{requests++;return true;});
var nativeReceiver = new InputReceiver(targetKeys.Perform);
void Feed(string data) => nativeReceiver.Accept(System.Text.Encoding.UTF8.GetBytes(data));
Feed("""[{"kind":"begin"},{"kind":"keydown","code":"Lang1","korean":true},{"kind":"keydown","code":"Lang1","korean":true,"repeat":true},{"kind":"keyup","code":"Lang1","korean":true}]""");
Assert(requests == 1 && native.Count == 2 && native[0].Key == 21 && native[1].Key == 21 &&
    native[0].KeyFlags == 0 && native[1].KeyFlags == 2,"Exactly one VK_HANGUL pulse for the remote language command");
native.Clear();
Feed("""[{"kind":"keydown","code":"Fn"},{"kind":"keydown","code":"ArrowLeft"},{"kind":"keyup","code":"Fn"},{"kind":"keyup","code":"ArrowLeft"}]""");
Assert(native.Count==2 && native[0].Key==36 && native[1].Key==36 && native[1].KeyFlags==3,
    "Fn navigation uses matching release after Fn is up");
native.Clear();
Feed("""[{"kind":"keydown","code":"Fn"},{"kind":"keydown","code":"Backspace"},{"kind":"keyup","code":"Backspace"},{"kind":"keydown","code":"ArrowDown"},{"kind":"end"}]""");
Assert(native.Select(e=>e.Key).SequenceEqual(new ushort[]{46,46,34,34}) && native[^1].KeyFlags==3,
    "Fn Delete, Page Down and disconnect cleanup");
native.Clear();
Feed("""[{"kind":"begin"},{"kind":"keydown","code":"AltLeft"},{"kind":"keydown","code":"Tab"},{"kind":"keyup","code":"Tab"},{"kind":"keyup","code":"AltLeft"},{"kind":"keydown","code":"MetaLeft"},{"kind":"keydown","code":"KeyD"},{"kind":"end"}]""");
Assert(native.Select(e=>e.Key).SequenceEqual(new ushort[]{164,9,9,164,91,68,68,91}),"Windows system chords reach the OS boundary in order");
native.Clear();
Feed("""[{"kind":"begin"},{"kind":"keydown","code":"Home"},{"kind":"keydown","code":"Fn"},{"kind":"keydown","code":"ArrowLeft"},{"kind":"keyup","code":"Home"},{"kind":"keyup","code":"Fn"}]""");
Assert(native.Count == 1 && native[0].Key == 36 && native[0].KeyFlags == 1, "Home and Fn Left share exactly one Windows press");
Feed("""[{"kind":"end"}]""");
Assert(native.Count == 2 && native[1].Key == 36 && native[1].KeyFlags == 3, "Disconnect releases the last Windows Home source");
native.Clear();
Feed("""[{"kind":"begin"},{"kind":"keydown","code":"IntlYen"},{"kind":"keydown","code":"Backslash"},{"kind":"keyup","code":"IntlYen"},{"kind":"keydown","code":"Backslash","repeat":true},{"kind":"end"}]""");
Assert(native.Select(e=>e.KeyFlags).SequenceEqual(new uint[]{0,0,2}) && native.All(e=>e.Key==220),
       "Overlapping Windows aliases retain auto-repeat without an early release");
Console.WriteLine($"OK {count} .NET engine checks");
