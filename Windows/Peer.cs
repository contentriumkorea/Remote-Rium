using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;
using System.Threading;
using System.Threading.Channels;
using System.Threading.Tasks;

namespace RemoteRium;

internal sealed class InputReceiver(Action<JsonElement> apply, bool browser = false)
{
    private readonly Input state = new();
    internal bool Active => state.Active;
    internal void Reset()
    {
        foreach (var item in state.End()) apply(JsonSerializer.SerializeToElement(item));
    }
    private static double Need(JsonElement e, string key, double min, double max)
    {
        if (e.Item(key) is not { ValueKind: JsonValueKind.Number } n || !n.TryGetDouble(out double value) ||
            !double.IsFinite(value) || value < min || value > max) throw new InvalidDataException();
        return value;
    }
    internal void Accept(byte[] data)
    {
        using var doc = JsonDocument.Parse(data, new JsonDocumentOptions { MaxDepth = 8 });
        var a = doc.RootElement;
        if (a.ValueKind != JsonValueKind.Array || a.GetArrayLength() is < 1 or > 512) throw new InvalidDataException();
        foreach (var e in a.EnumerateArray())
        {
            string kind = e.Text("kind");
            if (kind == "end") { Reset(); continue; }
            if (kind == "begin") { Reset(); state.Begin(e.Flag("caps"), false); continue; }
            if (!state.Active && kind is "keyup" or "mouseup") continue;
            if (!state.Active) throw new InvalidDataException();
            if (kind == "text")
            {
                var text = e.Text("text");
                if (!browser || a.GetArrayLength() != 1 || text.Length is < 1 or > 128 || text.Any(char.IsControl))
                    throw new InvalidDataException();
                apply(JsonSerializer.SerializeToElement(new { kind, text }));
                continue;
            }
            if (kind is "keydown" or "keyup")
            {
                if (browser && e.Text("code") is not ("Backspace" or "Enter" or "Tab" or "Escape" or "Delete"
                    or "ArrowLeft" or "ArrowUp" or "ArrowRight" or "ArrowDown" or "Home" or "End" or "PageUp" or "PageDown"))
                    throw new InvalidDataException();
                if (!Core.Ids.ContainsKey(e.Text("code"))) throw new InvalidDataException();
                if (e.Text("code") == "Lang1" && e.Flag("korean") && (state.Mods & 15) == 0)
                {
                    if (kind == "keydown" && !e.Flag("repeat")) apply(JsonSerializer.SerializeToElement(new { kind = "language" }));
                    continue;
                }
            }
            else
            {
                Need(e, "x", 0, 1); Need(e, "y", 0, 1);
                if (kind is "mousedown" or "mouseup")
                {
                    if (Need(e, "button", 0, 4) % 1 != 0) throw new InvalidDataException();
                }
                else if (kind == "wheel") { Need(e, "dx", -16384, 16384); Need(e, "dy", -16384, 16384); }
                else if (kind == "gesturechange")
                {
                    double amount = Need(e, "amount", -10, 10);
                    apply(JsonSerializer.SerializeToElement(new { kind, amount, x = e.Number("x"), y = e.Number("y"), mods = state.Mods }));
                    continue;
                }
                else if (kind is "gesturestart" or "gestureend")
                {
                    apply(JsonSerializer.SerializeToElement(new { kind }));
                    continue;
                }
                else if (kind != "mousemove") throw new InvalidDataException();
            }
            if (state.Apply(e, false, false) is object valid) apply(JsonSerializer.SerializeToElement(valid));
        }
    }
}

// The optional display capabilities arrive once, before the first input.
internal sealed class VideoChannel
{
    internal static readonly byte[] Request = Encoding.UTF8.GetBytes("""[{"kind":"end","video":"detail1"}]""");
    // Compatible with old receivers while the input ledger is still empty.
    internal static readonly byte[] ClipRequest = """[{"kind":"end","video":"clip1"}]"""u8.ToArray();
    internal volatile bool Clips;
    internal volatile bool Detail;
    internal volatile uint Codec;
    private volatile bool directTouch;
    internal bool ShowCursor => !Detail || directTouch;
    internal uint Delay;
    private static readonly byte[] avc = """[{"kind":"video","mode":"avc"}]"""u8.ToArray();
    private static readonly byte[] both = """[{"kind":"video","mode":"both"}]"""u8.ToArray();
    private static readonly byte[] image = """[{"kind":"video","mode":"image"}]"""u8.ToArray();
    internal static byte[]? Option(string mode) => mode switch
    {
        "avc" => avc, "both" => both, "image" => image, _ => null
    };
    internal bool Negotiate(ReadOnlySpan<byte> data)
    {
        if (!Detail) return false;
        if (!Clips && Codec==0 && data.SequenceEqual(ClipRequest)) { Clips=true;return true; }
        if (data.SequenceEqual("""[{"kind":"video","mode":"direct"}]"""u8)) directTouch = true;
        else if (data.SequenceEqual("""[{"kind":"video","mode":"local"}]"""u8)) directTouch = false;
        else if (Codec == 0 && data.SequenceEqual(avc)) Codec = 3;
        else if (Codec == 0 && data.SequenceEqual(both)) Codec = 4;
        else if (Codec >= 3 && data.SequenceEqual(image)) Codec = 1;
        else return false;
        return true;
    }
}

internal interface ISharedDesktop : IDisposable
{
    VideoChannel? Video => null;
    void Start();
    byte[]? Audio() => null;
    byte[]? Latest();
    void Perform(JsonElement e);
}

internal static class Exchange
{
    internal static async Task Serve(Wire wire, ISharedDesktop desktop)
    {
        var input = new InputReceiver(desktop.Perform, wire.BrowserRequest);
        var video = desktop.Video;
        using var slots = new SemaphoreSlim(2, 2);
        Task? output = null;
        try
        {
            try { desktop.Start(); }
            catch { await wire.Send(Packet.Unavailable); throw; }
            await wire.Send(Packet.Accepted).ConfigureAwait(false);
            output = Task.Run(async () =>
            {
                try
                {
                    long last = Environment.TickCount64, sendTime = 0;
                    bool first = true;
                    while (video != null && !video.Detail && Environment.TickCount64-last < 65)
                        await Task.Delay(3,wire.Token).ConfigureAwait(false);
                    while (!wire.Token.IsCancellationRequested)
                    {
                        long before = Environment.TickCount64;
                        if (!await slots.WaitAsync(5000, wire.Token).ConfigureAwait(false)) return;
                        long start = Environment.TickCount64;
                        if (video != null) video.Delay = (uint)Math.Clamp(start - before + sendTime, 0, 60000);
                        while (!wire.Token.IsCancellationRequested)
                        {
                            if (desktop.Audio() is byte[] audio) await wire.Send(Packet.Audio, audio).ConfigureAwait(false);
                            byte[]? frame = desktop.Latest();
                            if (frame != null)
                            {
                                long sentAt = Environment.TickCount64;
                                await wire.Send(Packet.Picture, frame).ConfigureAwait(false);
                                last = Environment.TickCount64;
                                sendTime = last - sentAt;
                                first = false;
                                break;
                            }
                            var waiting = Environment.TickCount64 - last;
                            if (first && waiting > 6000) return;
                            if (!first && waiting > 800) { sendTime = 0; await wire.Send(Packet.Idle); last = Environment.TickCount64; break; }
                            await Task.Delay(10, wire.Token).ConfigureAwait(false);
                        }
                        int wait = (int)((video?.Detail == true ? 16 : 33) - (Environment.TickCount64 - start));
                        if (wait > 0) await Task.Delay(wait, wire.Token).ConfigureAwait(false);
                    }
                }
                finally { wire.Dispose(); }
            });
            long lastAck = Environment.TickCount64;
            bool firstInput = true;
            while (!wire.Token.IsCancellationRequested)
            {
                var (kind, bytes) = await wire.Receive(6, Packet.Ack, Packet.Input, Packet.Close).ConfigureAwait(false);
                if (kind == Packet.Close || wire.Token.IsCancellationRequested) return;
                if (kind == Packet.Ack) { slots.Release(); lastAck = Environment.TickCount64; }
                else
                {
                    if (Environment.TickCount64 - lastAck >= 4000) throw new TimeoutException();
                    if (firstInput && bytes.AsSpan().SequenceEqual(VideoChannel.Request))
                    {
                        if (video != null) video.Detail = true;
                    }
                    else if (video?.Negotiate(bytes) != true) input.Accept(bytes);
                    firstInput = false;
                }
            }
        }
        finally
        {
            wire.Dispose();
            try { input.Reset(); }
            finally
            {
                if (output != null) { try { await output.ConfigureAwait(false); } catch { } }
                desktop.Dispose();
            }
        }
    }
}

#if !RIUM_TESTWIRE
internal static class HostEnvironment
{
    internal static TcpListener Listen(string address) => Wire.Listen(address);
    internal static string Source(IPAddress address) => address.ToString();
    internal static Task<Inventory> Status(CancellationToken token) => Network.Status(token);
    internal static Task<bool> Verify(Machine peer, string ip, CancellationToken token) => Network.Verify(peer, ip, token);
}
#endif
internal sealed class HostService(Func<ISharedDesktop> create)
{
    private readonly object sync = new();
    private readonly ManualResetEventSlim drained = new(true);
    private readonly SemaphoreSlim gate = new(6, 6);
    private readonly Dictionary<string, TcpListener> listeners = new();
    private Inventory? current;
    private MobileServe? mobile;
    internal string WebStatus { get { lock (sync) return mobile?.Status ?? "off"; } }
    internal string WebLink(Machine? me)
    {
        lock (sync)
            return mobile is { Ready:true } && me?.Host==mobile.Name ? "https://"+mobile.Name+"/" : "";
    }
    private bool Matches(TcpListener? listener, string local, MobileServe? route) =>
        route!=null ? route==mobile && route.Ready && listeners.Count>0 :
        listener!=null && listeners.GetValueOrDefault(local)==listener;
    private Access access = Access.Disabled;
    private Machine? guest;
    private string source = "";
    private Wire? active;
    internal Action? Changed { get; set; }
    internal bool Running { get { lock (sync) return listeners.Count > 0; } }
    internal string Viewer { get { lock (sync) return guest?.Name ?? ""; } }
    internal string MobileAddress(Machine? me)
    {
        if (me == null) return "";
        lock (sync)
        {
            var bound = me.Addresses.Where(listeners.ContainsKey).ToArray();
            return bound.FirstOrDefault(ip => !ip.Contains(':')) ?? bound.FirstOrDefault() ?? me.Address;
        }
    }
    internal void StopAndDrain() { Stop(); drained.Wait(1200); }
    internal void Stop() => Reconcile(null, Access.Disabled, false);
    internal void Reconcile(Inventory? inv, Access grants, bool allowed)
    {
        lock (sync)
        {
            var me = inv?.Self;
            bool enabled = allowed && inv?.Running == true && me?.Accessible == true && grants.Enabled(me);
            bool keep = enabled && current?.Self?.Matches(me) == true;
            if (!keep || !grants.MobileHTTPS || mobile?.Name!=inv?.HttpsName || mobile?.Retry==true)
            {
                mobile?.Stop(); mobile=null;
            }
            if (!keep)
            {
                foreach (var server in listeners.Values) server.Stop();
                listeners.Clear();
                active?.Dispose();
            }
            else if (guest != null && (!guest.Matches(inv?.Candidate(source)) || !grants.Allows(me!, guest, true)))
                active?.Dispose();
            current = inv; access = grants;
            if (!enabled || me == null) return;
            foreach (var address in me.Addresses)
            {
                if (listeners.ContainsKey(address)) continue;
                try
                {
                    var listener = HostEnvironment.Listen(address);
                    listeners[address] = listener;
                    _ = Task.Run(() => Accept(listener, address));
                }
                catch (Exception e) when (e is SocketException or InvalidOperationException or System.Net.NetworkInformation.NetworkInformationException) { }
            }
            if (mobile==null && listeners.Count>0 && grants.MobileHTTPS && inv?.HttpsName is { Length:>0 } dns)
            {
                var service=mobile=new MobileServe(dns,me.Addresses);
                service.Start(()=>Changed?.Invoke(), (wire,ip)=>Handle(wire,ip,null,"",service));
            }
        }
    }
    private async Task Accept(TcpListener listener, string local)
    {
        try
        {
            while (true)
            {
                var client = await listener.AcceptTcpClientAsync().ConfigureAwait(false);
                if (!gate.Wait(0)) { client.Dispose(); continue; }
                _ = Task.Run(async () =>
                {
                    try
                    {
                        using var wire = new Wire(client);
                        if (client.Client.RemoteEndPoint is IPEndPoint endpoint)
                            await Handle(wire, HostEnvironment.Source(endpoint.Address), listener, local).ConfigureAwait(false);
                    }
                    catch { client.Dispose(); }
                    finally { gate.Release(); }
                });
            }
        }
        catch (Exception e) when (e is SocketException or InvalidOperationException or OperationCanceledException) { }
        finally
        {
            listener.Stop();
            lock (sync)
            {
                if (listeners.GetValueOrDefault(local) == listener) listeners.Remove(local);
                if (listeners.Count==0) {mobile?.Stop();mobile=null;}
            }
            Changed?.Invoke();
        }
    }
    private async Task Handle(Wire wire, string ip, TcpListener? listener, string local, MobileServe? route=null)
    {
        Machine me, peer;
        string dns;
        lock (sync)
        {
            if (!Matches(listener,local,route) || current?.Self == null || current.Candidate(ip) is not Machine other) return;
            me = current.Self; peer = other;
            dns = current.Dns ? me.Host : "";
        }
        var kind = route==null ? await wire.Opening(local,me.Id,dns).ConfigureAwait(false) : Packet.Probe;
        if (!peer.Computer && !wire.BrowserRequest) return;
        Packet reply;
        lock (sync)
            reply = !Matches(listener,local,route) || !access.Allows(me, peer, true)
                ? Packet.Denied : active != null ? Packet.Busy : Packet.Ready;
        if (reply == Packet.Denied || (!wire.BrowserRequest && (reply != Packet.Ready || kind == Packet.Probe)))
        {
            if (!wire.BrowserRequest) await wire.Send(reply);
            return;
        }
        var fresh = await HostEnvironment.Status(wire.Token).ConfigureAwait(false);
        if (!me.Matches(fresh.Self) || !peer.Matches(fresh.Candidate(ip)) || !await HostEnvironment.Verify(peer, ip, wire.Token).ConfigureAwait(false))
        { if (!wire.BrowserRequest) await wire.Send(Packet.Denied); return; }
        if (wire.BrowserRequest)
        {
            if (route!=null && fresh.HttpsName!=route.Name) return;
            if (wire.BrowserRedirect && (!fresh.Dns || dns.Length == 0 || fresh.Self?.Host != dns)) return;
            lock (sync)
                if (!Matches(listener,local,route) || !access.Allows(me,peer,true)
                    || !peer.Matches(current?.Candidate(ip))) return;
            if (!await wire.RespondToBrowser(me.Name).ConfigureAwait(false)) return;
        }
        lock (sync)
        {
            if (!Matches(listener,local,route) || !access.Allows(me, peer, true) || !peer.Matches(current?.Candidate(ip)))
                reply = Packet.Denied;
            else if (active != null) reply = Packet.Busy;
            else { drained.Reset(); active = wire; guest = peer; source = ip; reply = Packet.Accepted; }
        }
        if (reply != Packet.Accepted) { await wire.Send(reply); return; }
        try
        {
            Changed?.Invoke();
            await Exchange.Serve(wire, create()).ConfigureAwait(false);
        }
        finally
        {
            lock (sync) { active = null; guest = null; source = ""; drained.Set(); }
            Changed?.Invoke();
        }
    }
}

internal sealed class ViewerLink(Wire connection) : IDisposable
{
    private readonly Channel<byte[]> inputs = Channel.CreateBounded<byte[]>(new BoundedChannelOptions(128)
    { SingleWriter = true, SingleReader = true, FullMode = BoundedChannelFullMode.Wait });
    internal void Send(byte[] data)
    {
        if (!inputs.Writer.TryWrite(data)) Dispose();
    }
    private async Task WriteInput()
    {
        try
        {
            await foreach (var data in inputs.Reader.ReadAllAsync(connection.Token).ConfigureAwait(false))
                await connection.Send(Packet.Input, data).ConfigureAwait(false);
        }
        finally { connection.Dispose(); }
    }
    internal async Task Run(Func<byte[], Task<bool>> present, Action<byte[]> audio)
    {
        var output = WriteInput();
        try
        {
            while (true)
            {
                var (kind, body) = await connection.Receive(9, Packet.Picture, Packet.Idle, Packet.Close, Packet.Audio);
                if (kind == Packet.Close) return;
                if (kind == Packet.Audio) { audio(body); continue; }
                if (kind == Packet.Picture && !await present(body).WaitAsync(TimeSpan.FromSeconds(5), connection.Token)) return;
                await connection.Send(Packet.Ack);
            }
        }
        finally
        {
            Dispose();
            try { await output; } catch { }
        }
    }
    public void Dispose() { inputs.Writer.TryComplete(); connection.Dispose(); }
}
