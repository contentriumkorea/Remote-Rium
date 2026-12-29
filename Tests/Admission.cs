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
    internal static async Task Test(byte[] frame)
    {
        void Check(bool ok, string title)
        {
            if (!ok) throw new Exception(title);
            Console.WriteLine("PASS .NET " + title);
        }
        var inv = state = Inventory.Parse(File.ReadAllText("Tests/inventory.json"));
        var owner = new Access(inv.Self!.Account, []);
        var desktop = new Fixture(frame);
        var service = new HostService(_ => desktop);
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
            using var guest = await Request(Packet.Probe);
            _ = await guest.Receive(4, Packet.Denied);
            Check(service.Viewer == "", "unauthorized inbound-only peer denied");
            source = "100.80.32.11";
            identity = """{"Node":{"StableID":"target","User":10,"Addresses":["100.80.32.11/32"]}}""";
            using var probe = await Request(Packet.Probe);
            _ = await probe.Receive(5, Packet.Ready);
            Check(service.Viewer == "" && !desktop.Stopped, "status probe creates no desktop");
            using var session = await Request(Packet.Connect);
            _ = await session.Receive(5, Packet.Accepted);
            _ = await session.Receive(5, Packet.Audio);
            _ = await session.Receive(5, Packet.Picture);
            await session.Send(Packet.Ack);
            await session.Send(Packet.Input, File.ReadAllBytes("Tests/events.json"));
            using var busy = await Request(Packet.Connect);
            _ = await busy.Receive(5, Packet.Busy);
            Check(service.Viewer == "편집실", "blocks a second viewer and names the first");
            for (int i = 0; i < 2; i++) { _ = await session.Receive(4, Packet.Picture); await session.Send(Packet.Ack); }
            _ = await session.Receive(4, Packet.Idle);
            service.Reconcile(inv, Access.Disabled, true);
            while (service.Viewer != "") await Task.Delay(15, timeout.Token);
            Check(!service.Running && desktop.Stopped && desktop.History[^1] == "end", "revocation closes the active socket and releases held keys");
        }
        finally { service.Stop(); }
    }
}
