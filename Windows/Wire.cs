using System;
using System.Buffers.Binary;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

namespace RemoteRium;

internal enum Packet : byte { Probe = 1, Connect, Ready, Denied, Busy, Unavailable, Accepted, Picture, Input, Ack, Idle, Close, Audio }

internal sealed partial class Wire : IDisposable
{
    internal const int Port = 47831;
    private readonly TcpClient client;
    private readonly NetworkStream stream;
    private readonly SemaphoreSlim writes = new(1, 1);
    private readonly CancellationTokenSource session = new();
    internal CancellationToken Token => session.Token;
    private int disposed;
    internal Wire(TcpClient client)
    {
        this.client = client;
        client.NoDelay = true;
        stream = client.GetStream();
    }
    internal static IPAddress Endpoint(string value, bool local)
    {
#if RIUM_TESTWIRE
        if (value is "127.0.0.1" or "::1") return IPAddress.Parse(value);
#endif
        if (string.IsNullOrEmpty(value) || Core.Address(value) != value) throw new InvalidDataException();
        var address = IPAddress.Parse(value);
        if (local && !NetworkInterface.GetAllNetworkInterfaces().Any(i => i.OperationalStatus == OperationalStatus.Up &&
            (i.Name.StartsWith("Tailscale", StringComparison.OrdinalIgnoreCase) || i.Description.Contains("Tailscale", StringComparison.OrdinalIgnoreCase)) &&
            i.GetIPProperties().UnicastAddresses.Any(a => a.Address.Equals(address))))
            throw new InvalidOperationException("Tailscale 어댑터를 확인하세요.");
        return address;
    }
    internal static TcpListener Listen(string ip, int port = Port)
    {
        var listener = new TcpListener(Endpoint(ip, true), port) { ExclusiveAddressUse = true };
        if (listener.Server.AddressFamily == AddressFamily.InterNetworkV6) listener.Server.DualMode = false;
        try { listener.Start(8); return listener; }
        catch { listener.Stop(); throw; }
    }
    internal static async Task<Wire> Connect(string source, string target, int port, CancellationToken token)
    {
        var local = Endpoint(source, true);
        var remote = Endpoint(target, false);
        var tcp = new TcpClient(local.AddressFamily);
        try
        {
            tcp.Client.Bind(new IPEndPoint(local, 0));
            await tcp.ConnectAsync(remote, port, token).ConfigureAwait(false);
            return new Wire(tcp);
        }
        catch { tcp.Dispose(); throw; }
    }
    internal static async Task<(Check result, Wire? wire)> Dial(Machine me, Machine peer, bool probe, CancellationToken token)
    {
        Wire? wire = null;
        foreach (var pair in me.Routes(peer))
        {
            token.ThrowIfCancellationRequested();
            if (!probe && !await Network.Verify(peer, pair.remote, token).ConfigureAwait(false)) return (Check.Denied, null);
            using var open = CancellationTokenSource.CreateLinkedTokenSource(token);
            open.CancelAfter(probe ? 1800 : 3500);
            try
            {
                wire = await Connect(pair.local, pair.remote, Port, open.Token).ConfigureAwait(false);
                break;
            }
            catch (Exception e) when (e is SocketException or OperationCanceledException or InvalidOperationException) { }
        }
        if (wire == null) return (Check.Unreachable, null);
        var keep = false;
        try
        {
            using var cancellation = token.Register(wire.Dispose);
            await wire.Send(probe ? Packet.Probe : Packet.Connect, Encoding.UTF8.GetBytes(peer.Id)).ConfigureAwait(false);
            var (kind, _) = await wire.Receive(probe ? 3 : 14, probe ? Packet.Ready : Packet.Accepted, Packet.Denied, Packet.Busy, Packet.Unavailable).ConfigureAwait(false);
            if (kind == Packet.Accepted)
            {
                await wire.Send(Packet.Input, VideoChannel.Request).ConfigureAwait(false);
                await wire.Send(Packet.Input, VideoChannel.ClipRequest).ConfigureAwait(false);
            }
            keep = kind == Packet.Accepted;
            return (kind switch
            {
                Packet.Ready or Packet.Accepted => Check.Ready,
                Packet.Denied => Check.Denied,
                Packet.Busy => Check.Busy,
                _ => Check.Missing
            }, keep ? wire : null);
        }
        finally { if (!keep) wire.Dispose(); }
    }
    internal async Task<(Packet kind, byte[] data)> Receive(int seconds, params Packet[] allowed)
    {
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(Token);
        timeout.CancelAfter(TimeSpan.FromSeconds(seconds));
        if (browserSocket is { } web) return await WebMessage(web,allowed,timeout.Token).ConfigureAwait(false);
        var h = new byte[8];
        await stream.ReadExactlyAsync(h, timeout.Token).ConfigureAwait(false);
        return await Native(h, timeout.Token, allowed).ConfigureAwait(false);
    }
    private async Task<(Packet kind, byte[] data)> Native(byte[] h, CancellationToken token, params Packet[] allowed)
    {
        uint size = BinaryPrimitives.ReadUInt32BigEndian(h.AsSpan(4));
        var kind = (Packet)h[3];
        if (h[0] != 82 || h[1] != 82 || h[2] != 2 || !allowed.Contains(kind) || Core.rr_size_ok(h[3], size) != 1)
            throw new InvalidDataException();
        byte[] body = new byte[size];
        if (size != 0) await stream.ReadExactlyAsync(body, token).ConfigureAwait(false);
        if (kind == Packet.Picture && Core.rr_picture(body, size) != 1) throw new InvalidDataException();
        return (kind, body);
    }
    internal async Task Send(Packet kind, byte[]? body = null)
    {
        var size = (uint)(body?.Length ?? 0);
        if (Core.rr_size_ok((uint)kind, size) != 1) throw new InvalidDataException();
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(Token);
        timeout.CancelAfter(5000);
        byte[] header = [82, 82, 2, (byte)kind, 0, 0, 0, 0];
        BinaryPrimitives.WriteUInt32BigEndian(header.AsSpan(4), size);
        await writes.WaitAsync(timeout.Token).ConfigureAwait(false);
        try
        {
            if (browserSocket is { } web)
            {
                const System.Net.WebSockets.WebSocketMessageType binary = System.Net.WebSockets.WebSocketMessageType.Binary;
                await web.SendAsync(new byte[]{(byte)kind}.AsMemory(), binary, size == 0, timeout.Token).ConfigureAwait(false);
                if (body?.Length > 0) await web.SendAsync(body.AsMemory(), binary, true, timeout.Token).ConfigureAwait(false);
                return;
            }
            await stream.WriteAsync(header, timeout.Token).ConfigureAwait(false);
            if (body?.Length > 0) await stream.WriteAsync(body, timeout.Token).ConfigureAwait(false);
        }
        finally { writes.Release(); }
    }
    public void Dispose()
    {
        if (Interlocked.Exchange(ref disposed, 1) != 0) return;
        session.Cancel();
        browserSocket?.Dispose();
        client.Dispose();
    }
}
