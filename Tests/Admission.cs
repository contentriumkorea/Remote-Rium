using System;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using RemoteRium;

namespace RemoteRium;

internal static class HostEnvironment
{
    private static int port;
    private static string source = "100.80.32.11";
    private static Inventory? state;
    private static string identity = "{}";

    internal static TcpListener Listen(string address)
    {
        if (address != "100.80.32.10") throw new InvalidOperationException();
        var server = Wire.Listen("127.0.0.1", 0);
        port = ((IPEndPoint)server.LocalEndpoint).Port;
        return server;
    }
    internal static string Source(IPAddress address) => address.Equals(IPAddress.Loopback) ? source : "";
    internal static Task<Inventory> Status(CancellationToken token) => Task.FromResult(state!);
    internal static Task<bool> Verify(Machine peer, string ip, CancellationToken token) => Task.FromResult(Network.Identity(peer, ip, identity));
    internal static async Task Mobile(string directory, byte[] frame)
    {
        var inv = state = Inventory.Parse(File.ReadAllText("Tests/inventory.json"));
        source = "100.80.32.12";
        identity = """{"Node":{"StableID":"phone","User":10,"Addresses":["100.80.32.12/32"]}}""";
        var plan = new Core.VideoPlan { Width=320, Height=180, Mode=1 };
        var desktop = new Fixture(Core.VideoPacket(frame,320,180,plan,1) ?? throw new InvalidDataException()) { StreamSound = true };
        var host = new HostService(() => desktop);
        using var stop = new CancellationTokenSource(TimeSpan.FromSeconds(23));
        try
        {
            host.Reconcile(inv, new Access(inv.Self!.Account), true);
            if (!host.Running) throw new IOException();
            File.WriteAllText(Path.Combine(directory,"mobile-next"),port.ToString());
            File.Move(Path.Combine(directory,"mobile-next"),Path.Combine(directory,"mobile-port"));
            while (host.Viewer == "") await Task.Delay(10,stop.Token);
            while (host.Viewer != "") await Task.Delay(10,stop.Token);
            if (!desktop.Stopped || !desktop.Video.Detail || desktop.Video.ShowCursor || !desktop.History.Contains("mousedown 0") || !desktop.History.Contains("mousedown 2")
                || !desktop.History.Contains("wheel") || !desktop.History.Contains("text")
                || !desktop.History.Contains("keydown Enter") || desktop.History[^1] != "end") throw new IOException();
            Console.WriteLine("PASS Mobile .NET fixture receives touch, scroll, text and final release");
            if (!string.Join(' ',desktop.TestMouse).Contains("+0x1 +2x1 -0x1 -2x1 +0x1 -0x1 +0x2 -0x2"))
                throw new IOException("Unexpected synthetic mouse sequence");
            Console.WriteLine("PASS Mobile .NET host receives both button transitions and double-click counts");
            if (string.Join('|',desktop.History.GetRange(desktop.History.Count-5,5)) !=
                "mousedown 0|mousedown 4|mouseup 4|mouseup 0|end") throw new IOException("Mouse release missing");
            Console.WriteLine("PASS Mobile .NET host releases the side and main buttons when the browser closes");
            string whole = "안녕 Remote Rium" + new string('가',127) + "👩‍💻" + new string('나',889) + "🙂끝";
            string[] editKeys = ["Backspace","Delete","ArrowLeft","ArrowRight","ArrowUp","ArrowDown","Home","End","PageUp","PageDown","Enter","Enter","ArrowDown","ArrowDown",
                        "Enter","Backspace","Delete","ArrowLeft","ArrowRight","ArrowUp","ArrowDown",
                                 "Home","End","PageUp","PageDown","ArrowRight","ArrowRight"];
            var expected = new System.Collections.Generic.List<string>();
            foreach (var key in editKeys) { expected.Add("keydown "+key); expected.Add("keyup "+key); }
            if (!desktop.TestWheels.Contains((-.25,.5,false)) || !desktop.TestWheels.Contains((-32,64,true)) ||
                !(desktop.TestWheels.Contains((-390,219,false)) || desktop.TestWheels.Contains((-693,390,false))))
                throw new IOException("Unexpected wheel travel");
            Console.WriteLine("PASS .NET host receives pixel, line and page wheel travel without losing either axis");
            var edits = desktop.History.FindAll(item=>item.StartsWith("keydown ")||item.StartsWith("keyup "));
            if (!System.Linq.Enumerable.SequenceEqual(expected,edits)) throw new IOException("Unexpected editing keys");
            Console.WriteLine("PASS .NET host receives only the intended editing pulses from the focused screen and composer");
            if (desktop.SyntheticText.ToString()!=whole || desktop.History.FindAll(item=>item=="keydown Enter").Count!=3)
                throw new InvalidDataException("Mobile input incomplete");
            Console.WriteLine("PASS .NET host receives the complete mobile IME sequence and three separate Return presses");
        }
        finally { host.StopAndDrain(); }
    }
    internal static async Task Test(byte[] frame)
    {
        void Check(bool ok, string title)
        {
            if (!ok) throw new Exception(title);
            Console.WriteLine("PASS .NET " + title);
        }
        var inv = state = Inventory.Parse(File.ReadAllText("Tests/inventory.json"));
        var owner = new Access(inv.Self!.Account);
        var desktop = new Fixture(frame);
        var service = new HostService(() => desktop);
        using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(10));
        async Task<Wire> Request(Packet kind, string id = "me")
        {
            var w = await Wire.Connect("127.0.0.1", "127.0.0.1", port, timeout.Token);
            await w.Send(kind, Encoding.UTF8.GetBytes(id));
            return w;
        }
        try
        {
            service.Reconcile(inv, Access.Disabled, true);
            Check(!service.Running, "no listener while disabled");
            service.Reconcile(inv, owner, false);
            Check(!service.Running, "closed while locked");
            service.Reconcile(inv, owner, true);
            Check(service.Running, "test host opens only its loopback socket");
            using var denied = await Request(Packet.Connect);
            _ = await denied.Receive(5, Packet.Denied);
            Check(service.Viewer == "" && !desktop.Stopped, "missing whois denied before capture");
            using var wrong = await Request(Packet.Connect, "not-this-host");
            bool closed = false;
            try { _ = await wrong.Receive(3, Packet.Accepted, Packet.Ready, Packet.Denied); }
            catch (IOException) { closed = true; }
            Check(closed, "rejects mismatched destination");
            source = "100.82.42.102";
            using var guest = await Request(Packet.Connect);
            _ = await guest.Receive(4, Packet.Denied);
            Check(service.Viewer == "", "shared source without whois denied");
            identity = """{"Node":{"StableID":"share","User":90,"Addresses":["100.82.42.102/32"]}}""";
            using var probe = await Request(Packet.Probe);
            _ = await probe.Receive(5, Packet.Ready);
            Check(service.Viewer == "" && !desktop.Stopped, "status probe creates no desktop");
            using var session = await Request(Packet.Connect);
            _ = await session.Receive(5, Packet.Accepted);
            var (_, playback) = await session.Receive(5, Packet.Audio);
            Check(playback.Length == 3840 && playback[0] == 0x42, "host sends playback at acceptance without an audio setting");
            _ = await session.Receive(5, Packet.Picture);
            await session.Send(Packet.Ack);
            await session.Send(Packet.Input, File.ReadAllBytes("Tests/events.json"));
            using var busy = await Request(Packet.Connect);
            _ = await busy.Receive(5, Packet.Busy);
            Check(service.Viewer == "shared", "accepts a verified different account directly and blocks a second viewer");
            for (int i = 0; i < 2; i++) { _ = await session.Receive(4, Packet.Picture); await session.Send(Packet.Ack); }
            _ = await session.Receive(4, Packet.Idle);
            service.Reconcile(inv, Access.Disabled, true);
            while (service.Viewer != "") await Task.Delay(15, timeout.Token);
            Check(!service.Running && desktop.Stopped && desktop.History[^1] == "end", "revocation closes the active socket and releases held keys");
        }
        finally { service.Stop(); }

        var fixture = new Fixture(frame);
        var separate = new HostService(() => fixture);
        try
        {
            separate.Reconcile(inv, owner, true);
            using var reverse = await Request(Packet.Connect);
            _ = await reverse.Receive(4, Packet.Accepted);
            var (_, sample) = await reverse.Receive(4, Packet.Audio);
            _ = await reverse.Receive(4, Packet.Picture);
            await reverse.Send(Packet.Audio, sample);
            long cutoff = Environment.TickCount64 + 2000;
            while (separate.Viewer != "" && Environment.TickCount64 < cutoff) await Task.Delay(15, timeout.Token);
            Check(separate.Viewer == "" && fixture.Stopped && fixture.History.Count == 0,
                  "host refuses viewer-to-host audio and stops the test session");
        }
        finally { separate.Stop(); }
    }
}
