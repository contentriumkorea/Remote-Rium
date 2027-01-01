using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Net;
using System.Net.Sockets;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using RemoteRium;

internal sealed class Fixture(byte[] jpeg) : ISharedDesktop
{
    private int sent;
    public VideoChannel Video { get; } = new();
    internal byte[][] Pictures = [];
    internal readonly List<string> History = new();
    internal readonly StringBuilder SyntheticText = new();
    internal readonly List<string> TestMouse = new();
    internal readonly List<(double,double,bool)> TestWheels = new();
    internal bool Stopped;
    internal bool StreamSound;
    private long nextAudio;
    private bool sound = true;
    public byte[]? Audio()
    {
        if (!sound && (!StreamSound || Environment.TickCount64 < nextAudio)) return null;
        nextAudio = Environment.TickCount64 + 80;
        sound = false;
        return Enumerable.Repeat((byte)0x42, 3840).ToArray();
    }
    public void Start() { }
    public byte[]? Latest()
    {
        if (sent<3) {sent++;return jpeg;}
        int i=sent-3;
        if (i>=Pictures.Length || !Video.Detail) return null;
        if (i==Pictures.Length-1 && Video.Codec!=1) return null;
        if (i>=2 && i<Pictures.Length-1 && Video.Codec<3) return null;
        sent++;
        return Pictures[i];
    }
    public void Perform(JsonElement e)
    {
        var label = e.Text("kind");
        if (e.Text("code") != "") label += " " + e.Text("code");
        if (e.Item("button").ValueKind == JsonValueKind.Number)
        {
            TestMouse.Add((label=="mousedown"?"+":"-")+e.Number("button")+"x"+e.Number("clicks"));
            label += " " + e.Number("button");
        }
        if (label == "text") SyntheticText.Append(e.Text("text"));
        if (label=="wheel") TestWheels.Add((e.Number("dx"),e.Number("dy"),e.Flag("lines")));
        History.Add(label);
    }
    public void Dispose() => Stopped = true;
}

internal static class Interop
{
    private const string Loop = "127.0.0.1";
    private static void Check(bool ok, string title)
    {
        if (!ok) throw new Exception(title);
        Console.WriteLine("PASS " + title);
    }
    internal static async Task Run(string[] args)
    {
        string path = args[2];
        byte[] frame = File.ReadAllBytes(Path.Combine(path, "fixture.jpg"));
        if (args[1] == "mobile") { await HostEnvironment.Mobile(path,frame); return; }
        if (args[1] == "admission")
        {
            const string name="local.example.ts.net";
            var routes=new ServeConfig("""{"TCP":{"7443":{"HTTPS":true}},"Foreground":{"a":{"TCP":{"443":{"HTTPS":true}},"Web":{"local.example.ts.net:443":{"Handlers":{"/":{"Proxy":"http://127.0.0.1:52500/test"}}}}},"b":{"TCP":{"80":{"TCPForward":"127.0.0.1:52501"}}}}}""");
            Check(!routes.Free("7443") && !routes.Free("443") && !routes.Free("80") && routes.Free("8443"),
                  ".NET Serve preserves foreground and background ports");
            Check(routes.Owns("443",name,"http://127.0.0.1:52500/test") && routes.Owns("80",name,"127.0.0.1:52501")
                && !routes.Owns("443",name,"http://127.0.0.1:52500/other"),".NET Serve requires both the current name and private route");
            var exposed=new ServeConfig("""{"AllowFunnel":{"local.example.ts.net:443":true}}""");
            Check(!exposed.Free("443") && exposed.Free("80"),".NET Serve fails closed on a public port");
            await HostEnvironment.Test(frame);
            return;
        }
        bool moving=File.Exists(Path.Combine(path,"avc-0.rrd"));
        bool clipped=File.Exists(Path.Combine(path,"pane-avc-0.rrd"));
        string[] names=["native","pointer",.. (moving ? new[]{"avc-0","avc-1","avc-2"} : Array.Empty<string>()),
            .. (clipped ? new[]{"pane-avc-0","pane-avc-1","pane-avc-stop"} : Array.Empty<string>()),"native"];
        byte[][] frames=names.Select(n=>File.ReadAllBytes(Path.Combine(path,n+".rrd"))).ToArray();
        using var stop = new CancellationTokenSource(TimeSpan.FromSeconds(14));
        if (args[1] == "server")
        {
            using var listener = Wire.Listen(Loop, 0);
            File.WriteAllText(Path.Combine(path, "next"), ((IPEndPoint)listener.LocalEndpoint).Port.ToString());
            File.Move(Path.Combine(path, "next"), Path.Combine(path, "port"));
            using var wire = new Wire(await listener.AcceptTcpClientAsync(stop.Token));
            var (_, target) = await wire.Receive(5, Packet.Connect);
            Check(Encoding.UTF8.GetString(target) == "test-host", ".NET sees the selected target");
            var desktop = new Fixture(frame) { Pictures=frames };
            try { await Exchange.Serve(wire, desktop); }
            catch (Exception e) when (e is IOException or SocketException or OperationCanceledException) { }
            string[] requested = [
                "language", "keydown MetaLeft", "keydown Tab", "keyup Tab",
                "keyup MetaLeft", "keydown AltLeft", "keydown Tab", "keyup Tab",
                "keyup AltLeft", "keydown MetaLeft", "keydown Space", "keyup Space",
                "keyup MetaLeft", "keydown ControlLeft", "keydown Space", "keyup Space",
                "keyup ControlLeft", "keydown MetaRight", "keydown KeyD", "keyup KeyD",
                "keyup MetaRight", "keydown AltRight", "keydown KeyE", "keyup KeyE",
                "keyup AltRight", "keydown ControlRight", "keydown ShiftLeft", "keydown Escape",
                "keyup Escape", "keyup ShiftLeft", "keyup ControlRight", "keydown Fn",
                "keydown ArrowUp", "keyup ArrowUp", "keyup Fn", "keydown MetaLeft",
                "keydown ShiftRight", "keydown Digit4", "keyup Digit4", "keyup ShiftRight",
                "keyup MetaLeft", "end"
            ];
            Check(desktop.Video.Codec==1 && desktop.Video.Clips && !desktop.Video.ShowCursor,
                ".NET keeps one cursor and negotiated fallback alongside held inputs");
            Check(desktop.History.Take(requested.Length).SequenceEqual(requested),
                ".NET host receives one Korean switch and all nine system chords");
            Check(desktop.Stopped && desktop.History.Skip(requested.Length).SequenceEqual(["keydown MetaLeft", "keydown KeyC", "mousedown 0", "mousedown 4", "wheel", "mouseup 4", "mouseup 0", "keyup KeyC", "keyup MetaLeft", "end"]),
                ".NET host reverse-order cleanup after abrupt disconnect");
        }
        else
        {
            var desktop = new Fixture(frame);
            var receiver = new InputReceiver(desktop.Perform);
            foreach (string bad in new[] { "[]", """[{"kind":"keydown","code":"KeyA"}]""",
                """[{"kind":"begin"},{"kind":"mousedown","button":1,"x":1.2,"y":0}]""",
                """[{"kind":"begin"},{"kind":"mousemove","x":true,"y":0}]""",
                """[{"kind":"begin"},{"kind":"keydown","code":"UnknownKey"}]""" })
            {
                bool rejected = false;
                try { receiver.Accept(Encoding.UTF8.GetBytes(bad)); }
                catch (InvalidDataException) { rejected = true; }
                Check(rejected, ".NET rejects invalid or disarmed input");
                receiver.Reset();
            }
            using var wire = await Wire.Connect(Loop, Loop, int.Parse(args[3]), stop.Token);
            await wire.Send(Packet.Connect, Encoding.UTF8.GetBytes("test-host"));
            _ = await wire.Receive(6, Packet.Accepted);
            await wire.Send(Packet.Input,VideoChannel.Request);
            await wire.Send(Packet.Input,VideoChannel.ClipRequest);
            var (_, audio) = await wire.Receive(6, Packet.Audio);
            Check(audio.Length == 3840 && audio.All(b => b == 0x42), ".NET receives exact stereo PCM packet");
            for (int i = 1; i <= 3; i++)
            {
                var (_, pixels) = await wire.Receive(6, Packet.Picture);
                Check(pixels.SequenceEqual(frame), ".NET viewer receives exact JPEG " + i);
                await wire.Send(Packet.Ack);
            }
            await wire.Send(Packet.Input, File.ReadAllBytes("Tests/keyboard-events.json"));
            await wire.Send(Packet.Input, File.ReadAllBytes("Tests/events.json"));
            for (int i=0;i<frames.Length;i++)
            {
                if (i==2) await wire.Send(Packet.Input,VideoChannel.Option("avc")!);
                if (i==frames.Length-1) await wire.Send(Packet.Input,VideoChannel.Option("image")!);
                var (_,pixels) = await wire.Receive(6,Packet.Picture);
                Check(pixels.SequenceEqual(frames[i]),".NET full-resolution packet "+names[i]+" during held keys and mouse");
                await wire.Send(Packet.Ack);
            }
            _ = await wire.Receive(6, Packet.Idle);
            Console.WriteLine("PASS .NET sends held inputs and closes while connected");
        }
    }
}
