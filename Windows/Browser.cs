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
    internal bool BrowserRedirect { get; private set; }
    private bool manual, secure;
    private async Task<(byte[] Data,int Size)> ReadHead(byte[] h,CancellationToken token)
    {
        if (!h.AsSpan().StartsWith("GET "u8)) throw new InvalidDataException();
        var header = new byte[8192];
        h.CopyTo(header, 0);
        int size = h.Length;
        while (!header.AsSpan(0, size).EndsWith("\r\n\r\n"u8))
        {
            if (size == header.Length) throw new InvalidDataException();
            int n = await stream.ReadAsync(header.AsMemory(size), token).ConfigureAwait(false);
            if (n == 0) throw new EndOfStreamException();
            size += n;
        }
        return (header,size);
    }
    internal async Task<string?> ServeOpening(string dns, string? prefix, string[] addresses)
    {
        using var timeout=CancellationTokenSource.CreateLinkedTokenSource(Token);
        timeout.CancelAfter(3000);
        var h=new byte[8];
        await stream.ReadExactlyAsync(h,timeout.Token).ConfigureAwait(false);
        var (data,size)=await ReadHead(h,timeout.Token).ConfigureAwait(false);
        var name=Encoding.ASCII.GetBytes(dns);
        if (dns=="" || Core.Hostname(dns)!=dns) throw new InvalidDataException();
        if (prefix==null)
        {
            foreach (var address in addresses)
            {
                if (Core.Address(address)!=address) continue;
                var ip=Encoding.ASCII.GetBytes(address.Contains(':') ? "["+address+"]" : address);
                var page=Core.rr_web_shortcut(data,(uint)size,ip,(uint)ip.Length,name,(uint)name.Length);
                if (page is not (2 or 4)) continue;
                await Redirect("https://"+dns+"/",page==4,timeout.Token).ConfigureAwait(false);
                return null;
            }
            throw new InvalidDataException();
        }
        var route=Encoding.ASCII.GetBytes(prefix);
        if (route.Length!=32) throw new InvalidDataException();
        var peer=new byte[46];
        uint result=Core.rr_web_serve(data,(uint)size,name,(uint)name.Length,route,peer);
        if (result is 0 or 2 or 4) throw new InvalidDataException();
        var source=Encoding.ASCII.GetString(peer,0,Array.IndexOf(peer,(byte)0));
        if (source=="" || Core.Address(source)!=source) throw new InvalidDataException();
        secure=true;
        PrepareBrowser(data,dns,result);
        return source;
    }
    private async Task Redirect(string destination, bool wait, CancellationToken token)
    {
        if (wait) destination+="#confirm";
        string response=$"HTTP/1.1 302 Found\r\nLocation: {destination}\r\nCache-Control: no-store\r\n" +
            "Referrer-Policy: no-referrer\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
        await stream.WriteAsync(Encoding.ASCII.GetBytes(response),token).ConfigureAwait(false);
    }
    private static string Authority(string address) =>
        (address.Contains(':') ? "[" + address + "]" : address) + ":" + Port;
    internal static string MobileLink(string address) => "http://" + Authority(address) + "/";

    internal async Task<Packet> Opening(string local, string target, string dns)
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
        var (header,size) = await ReadHead(h,timeout.Token).ConfigureAwait(false);
#if RIUM_TESTWIRE
        var authority = "127.0.0.1:" + ((IPEndPoint)client.Client.LocalEndPoint!).Port;
#else
        var authority = Authority(local);
#endif
        var expected = Encoding.ASCII.GetBytes(authority);
        var name = Encoding.UTF8.GetBytes(dns);
        uint result = Core.rr_web_request(header, (uint)size, expected, (uint)expected.Length, name, (uint)name.Length);
        if (result == 0) throw new InvalidDataException();
        return PrepareBrowser(header,authority,result);
    }
    private Packet PrepareBrowser(byte[] header,string authority,uint result)
    {
        browserAuthority = authority;
        BrowserRedirect = result is 2 or 4;
        manual = result is 3 or 4;
        if (result <= 4) return Packet.Probe;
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
        if (BrowserRedirect)
        {
            // The destination is the numeric local endpoint, never the HTTP Host header.
            await Redirect($"http://{browserAuthority}/",manual,timeout.Token).ConfigureAwait(false);
            return false;
        }
        string nonce = Convert.ToHexString(RandomNumberGenerator.GetBytes(16));
        byte[] page = Encoding.UTF8.GetBytes(Page("Mobile.html").Replace("/* ##RIUM_DISPLAY## */",Page("Display.js")).Replace("##ENTRY##", manual ? "manual" : "direct")
            .Replace("##NONCE##", nonce).Replace("##DEVICE##", WebUtility.HtmlEncode(name)));
        string scheme=secure ? "wss" : "ws";
        string policy = $"default-src 'none'; script-src 'nonce-{nonce}'; style-src 'nonce-{nonce}'; " +
            $"connect-src {scheme}://{browserAuthority}; img-src blob: data:; object-src 'none'; base-uri 'none'; " +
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
