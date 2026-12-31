using System;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.WebSockets;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

namespace RemoteRium;

// Run on an existing Tailscale-bound socket. The HTTP page is read-only. A
// desktop is not created until the subsequent WebSocket connection is admitted.
internal sealed partial class Wire
{
    private string? browserAuthority, challenge;
    private WebSocket? browserSocket;
    internal bool BrowserRequest => browserAuthority != null;
    private static string Authority(string address) =>
        (address.Contains(':') ? "[" + address + "]" : address) + ":" + Port;
    internal static string MobileLink(string address) => "http://" + Authority(address) + "/";

    internal async Task<Packet> Opening(string local, string target)
    {
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(Token);
        timeout.CancelAfter(3000);
        var h = new byte[8];
        await stream.ReadExactlyAsync(h, timeout.Token).ConfigureAwait(false);
        if (!h.AsSpan().StartsWith("GET "u8))
        {
            var (kind, data) = await Native(h, timeout.Token, Packet.Probe, Packet.Connect).ConfigureAwait(false);
            if (!data.SequenceEqual(Encoding.UTF8.GetBytes(target))) throw new InvalidDataException();
            return kind;
        }
        var header = new byte[8192];
        h.CopyTo(header, 0);
        int size = h.Length;
        while (!header.AsSpan(0, size).EndsWith("\r\n\r\n"u8))
        {
            if (size == header.Length) throw new InvalidDataException();
            int n = await stream.ReadAsync(header.AsMemory(size), timeout.Token).ConfigureAwait(false);
            if (n == 0) throw new EndOfStreamException();
            size += n;
        }
#if RIUM_TESTWIRE
        var authority = "127.0.0.1:" + ((IPEndPoint)client.Client.LocalEndPoint!).Port;
#else
        var authority = Authority(local);
#endif
        var expected = Encoding.ASCII.GetBytes(authority);
        uint result = Core.rr_web_request(header, (uint)size, expected, (uint)expected.Length);
        if (result == 0) throw new InvalidDataException();
        browserAuthority = authority;
        if (result == 1) return Packet.Probe;
        challenge = Encoding.ASCII.GetString(header, checked((int)result-2), 24);
        return Packet.Connect;
    }
    private static string Page(string file)
    {
#if RIUM_TESTWIRE
        return File.ReadAllText("Web/"+file);
#else
        using var resource = typeof(Wire).Assembly.GetManifestResourceStream("Web."+file)
            ?? throw new FileNotFoundException();
        using var reader = new StreamReader(resource, Encoding.UTF8);
        return reader.ReadToEnd();
#endif
    }
    internal async Task<bool> RespondToBrowser(string name)
    {
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(Token);
        timeout.CancelAfter(5000);
        if (challenge != null)
        {
            // Sec-WebSocket-Accept as required by RFC 6455, after Tailscale authentication.
            const string protocol = "remote-rium.v1";
            byte[] input = Encoding.ASCII.GetBytes(challenge + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11");
            string accept = Convert.ToBase64String(SHA1.HashData(input));
            string handshake = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n" +
                $"Sec-WebSocket-Protocol: {protocol}\r\nSec-WebSocket-Accept: {accept}\r\n\r\n";
            await stream.WriteAsync(Encoding.ASCII.GetBytes(handshake), timeout.Token).ConfigureAwait(false);
            browserSocket = WebSocket.CreateFromStream(stream, true, protocol, Timeout.InfiniteTimeSpan);
            return true;
        }
        string nonce = Convert.ToHexString(RandomNumberGenerator.GetBytes(16));
        byte[] page = Encoding.UTF8.GetBytes(Page("Mobile.html").Replace("/* ##RIUM_DISPLAY## */",Page("Display.js")).Replace("##NONCE##", nonce).Replace("##DEVICE##", WebUtility.HtmlEncode(name)));
        string policy = $"default-src 'none'; script-src 'nonce-{nonce}'; style-src 'nonce-{nonce}'; " +
            $"connect-src ws://{browserAuthority}; img-src blob: data:; object-src 'none'; base-uri 'none'; " +
            "form-action 'none'; frame-ancestors 'none'";
        string header = $"HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: {page.Length}\r\n" +
            "Connection: close\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\n" +
            "X-Content-Type-Options: nosniff\r\nX-Frame-Options: DENY\r\nCross-Origin-Resource-Policy: same-origin\r\n" +
            $"Permissions-Policy: microphone=(), camera=(), geolocation=()\r\nContent-Security-Policy: {policy}\r\n\r\n";
        await stream.WriteAsync(Encoding.ASCII.GetBytes(header), timeout.Token).ConfigureAwait(false);
        await stream.WriteAsync(page, timeout.Token).ConfigureAwait(false);
        return false;
    }

    private byte[]? webBuffer;
    private async Task<(Packet, byte[])> WebMessage(WebSocket socket, Packet[] allowed, CancellationToken token)
    {
        var buffer = webBuffer ??= new byte[65535];
        int size = 0;
        for (int i = 0; i < 64 && size < buffer.Length; i++)
        {
            var part = await socket.ReceiveAsync(buffer.AsMemory(size), token).ConfigureAwait(false);
            if (part.MessageType == WebSocketMessageType.Close) return (Packet.Close, []);
            if (part.MessageType != WebSocketMessageType.Binary) throw new InvalidDataException();
            size += part.Count;
            if (!part.EndOfMessage) continue;
            if (size == 0) throw new InvalidDataException();
            var kind = (Packet)buffer[0];
            if (kind is not (Packet.Input or Packet.Ack or Packet.Close) || !allowed.Contains(kind)
                || Core.rr_size_ok(buffer[0], (uint)size - 1) != 1) throw new InvalidDataException();
            return (kind, buffer[1..size]);
        }
        throw new InvalidDataException();
    }
}
