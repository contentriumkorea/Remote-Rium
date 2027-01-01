using System;
using System.Text;
using System.Net;
using System.Text.Json;
using System.Collections.Generic;
using System.Linq;
using System.Runtime.InteropServices;
using System.Globalization;

namespace RemoteRium;

internal static class Core
{
    private const string Lib = "rium";
    private const uint Local = 1, Sharee = 2, Connected = 4, Expired = 8, Running = 16, Alias = 32, NoSelf = 64, AddressFlag = 128;
    public const uint Show = 1, Computer = 2, Online = 4, Probe = 8, Open = 16, Mouse = 200, None = 255;
    public const uint Repeat = 2, Down = 4;
    [DllImport(Lib)] internal static extern uint rr_version();
    [StructLayout(LayoutKind.Sequential)]
    internal struct Pinch
    {
        public int Remaining;
        public uint Source, LastTime;
    }
    [DllImport(Lib)] internal static extern int rr_pinch_step(ref Pinch pinch, uint source, int delta, uint now);
    [DllImport(Lib)] internal static extern uint rr_update_delay(uint consecutiveFailures);
    [DllImport(Lib)] internal static extern uint rr_update_percent(uint received, uint expected);
    [DllImport(Lib)] private static extern IntPtr rr_update_channel();
    internal static string UpdateChannel => Marshal.PtrToStringUTF8(rr_update_channel()) ?? "";
    [DllImport(Lib)] internal static extern uint rr_update_decide(byte[] payload, uint size, byte[] current, uint length);
    [DllImport(Lib)] private static extern uint rr_address(byte[] b, uint count);
    [DllImport(Lib)] internal static extern uint rr_authorize(ulong owner, ulong other, uint flags);
    [DllImport(Lib)] internal static extern uint rr_web_request(byte[] request, uint length, byte[] host, uint hostLength, byte[] dns, uint dnsLength);
    [DllImport(Lib)] internal static extern uint rr_web_shortcut(byte[] request, uint length, byte[] ip, uint size, byte[] dns, uint dnsLength);
    [DllImport(Lib)] internal static extern uint rr_web_serve(byte[] request, uint length, byte[] dns, uint dnsLength, byte[] prefix, [Out] byte[] source);
    [DllImport(Lib)] internal static extern uint rr_web_frame(uint first, uint marker, uint length);
    [DllImport(Lib)] internal static extern uint rr_size_ok(uint kind, uint size);
    [DllImport(Lib)] internal static extern uint rr_capture_size(uint width, uint height);
    [DllImport(Lib)] internal static extern uint rr_jpeg(byte[] data, uint size);
    [DllImport(Lib)] internal static extern uint rr_picture(byte[] data, uint size);
    [DllImport(Lib)] internal static extern uint rr_detail_size(uint width, uint height);
    [DllImport(Lib)] internal static extern ulong rr_regions(IntPtr source, uint size, uint pitch, uint w, uint h,
        [In, Out] byte[] shadow, uint capacity, ref VideoState state);
    [StructLayout(LayoutKind.Sequential)]
    internal struct VideoState
    {
        public uint Width, Height, Movement, RefinedAt, NextRow, Preview, Throttled, SlowAt, Codec, Burst, Part, FollowupAt;
        public ulong Pending, Pending2, Pending3, Clip, Probe;
        public uint ProbeAt, Samples, LastReturn, Tile, Granted;
    }
    [StructLayout(LayoutKind.Sequential)]
    internal struct VideoPlan
    {
        public uint X, Y, Width, Height, Mode;
    }
    [DllImport(Lib)] internal static extern uint rr_video_followup(ref VideoState state, uint now, uint delay);
    [DllImport(Lib)] internal static extern uint rr_video_step(ref VideoState state, uint width, uint height,
        ulong dirty, uint now, uint delay, out VideoPlan plan);
    [DllImport(Lib)] internal static extern uint rr_video_polish(ref VideoState state, in VideoPlan plan, uint bytes);
    // Capture worker only. The WebView receives a read-only copy. Keep a
    // single tight array for a moving pane, without its desktop row padding.
    internal static byte[] VideoRows(byte[] source,uint width,uint height,VideoPlan part,ref byte[] storage)
    {
        if (width==0 || height==0 || width>4096 || height>4096 || source.Length!=width*height*4 ||
            part.X>=width || part.Y>=height || part.Width==0 || part.Height==0 ||
            part.Width>width-part.X || part.Height>height-part.Y) throw new ArgumentException();
        if (part.Width==width && part.Height==height) { storage=Array.Empty<byte>();return source; }
        int stride=checked((int)part.Width*4), size=checked(stride*(int)part.Height);
        if (storage.Length!=size) storage=new byte[size];
        for (int row=0; row<part.Height; row++)
            Buffer.BlockCopy(source,checked((int)(((part.Y+row)*width+part.X)*4)),storage,row*stride,stride);
        return storage;
    }
    internal static byte[]? VideoPacket(ReadOnlySpan<byte> encoded, uint width, uint height,
        VideoPlan part, byte codec, bool key = false)
    {
        if (encoded.Length < (codec>=3 ? 6 : 32) || encoded.Length>4_194_286) return null;
        byte[] frame = new byte[encoded.Length + 18];
        frame[0]=82; frame[1]=82; frame[2]=68; frame[3]=1;
        int at = 4;
        foreach (uint value in new uint[] {width, height, part.X, part.Y, part.Width, part.Height})
        {
            if (value > 65535) return null;
            System.Buffers.Binary.BinaryPrimitives.WriteUInt16BigEndian(frame.AsSpan(at), (ushort)value);
            at += 2;
        }
        frame[16]=codec;
        frame[17]=(part.Mode==4 || key) ? (byte)1 : (byte)0;
        if (codec>=3 && (part.Width!=width || part.Height!=height)) frame[17] |= 2;
        encoded.CopyTo(frame.AsSpan(18));
        return rr_picture(frame,(uint)frame.Length)==1 ? frame : null;
    }
    internal static string Address(string text)
    {
        if (text.Length is < 3 or > 45 || text.Contains('%') || text.Contains('\0') || !IPAddress.TryParse(text, out var ip)) return "";
        var bytes = ip.GetAddressBytes();
        if (bytes.Length == 4 && ip.ToString() != text) return "";
        return rr_address(bytes, (uint)bytes.Length) == 0 ? "" : ip.ToString();
    }
    [DllImport(Lib)] private static extern uint rr_hostname(byte[] data, uint size);
    [DllImport(Lib)] private static extern uint rr_device(byte[] os, uint size, uint flags);
    [DllImport(Lib)] internal static extern uint rr_win_key(uint vk, uint scan, uint extended);
    [DllImport(Lib)] internal static extern uint rr_hotkey(uint code, uint mods);
    [DllImport(Lib)] private static extern IntPtr rr_code(uint id);
    [DllImport(Lib)] internal static extern uint rr_words();
    [DllImport(Lib)] internal static extern uint rr_begin([In, Out] uint[] state, uint caps);
    [DllImport(Lib)] internal static extern uint rr_active(uint[] state);
    [DllImport(Lib)] internal static extern uint rr_caps([In, Out] uint[] state, uint caps);
    [DllImport(Lib)] internal static extern uint rr_mods(uint[] state);
    [DllImport(Lib)] internal static extern uint rr_mask(uint[] state);
    [DllImport(Lib)] internal static extern uint rr_event([In, Out] uint[] state, uint key, uint flags, uint source);
    [DllImport(Lib)] internal static extern uint rr_release([In, Out] uint[] state);

    internal static readonly Dictionary<uint, string> Codes = new();
    internal static readonly Dictionary<string, uint> Ids = new(StringComparer.Ordinal);
    static Core()
    {
        if (rr_version() != 13 || rr_words() > 4096 || rr_words() < 2) throw new InvalidOperationException("Rust 구성 요소 버전을 확인하세요.");
        for (uint id = 0; id < Mouse; id++)
        {
            string? name = Marshal.PtrToStringUTF8(rr_code(id));
            if (name != null) { Codes.Add(id, name); Ids.Add(name, id); }
        }
    }
    internal static string Hostname(string raw)
    {
        if (raw.Length == 0 || raw.Length > 254) return "";
        byte[] b = Encoding.UTF8.GetBytes(raw);
        int length = (int)rr_hostname(b, (uint)b.Length);
        return length == 0 ? "" : raw[..length].ToLowerInvariant();
    }
    internal static uint Rules(string os, bool local, bool sharee, bool online, bool expired, bool running,
                               bool alias, bool noSelf, bool address)
    {
        var b = Encoding.UTF8.GetBytes(os + "\0");
        return rr_device(b, (uint)(b.Length - 1), (local ? Local : 0) | (sharee ? Sharee : 0) | (online ? Connected : 0) |
            (expired ? Expired : 0) | (running ? Running : 0) | (alias ? Alias : 0) | (noSelf ? NoSelf : 0) | (address ? AddressFlag : 0));
    }
}

internal static class JsonValue
{
    internal static JsonElement Item(this JsonElement e, string key) =>
        e.ValueKind == JsonValueKind.Object && e.TryGetProperty(key, out var v) ? v : default;
    internal static ulong IdNumber(this JsonElement e, string key) => e.Item(key) is { ValueKind: JsonValueKind.Number } v && v.TryGetUInt64(out ulong n) ? n : 0;
    internal static bool Flag(this JsonElement e, string key) => e.Item(key).ValueKind == JsonValueKind.True;
    internal static string Text(this JsonElement e, string key) => e.Item(key) is { ValueKind: JsonValueKind.String } v ? v.GetString() ?? "" : "";
    internal static double Number(this JsonElement e, string key) => e.Item(key) is { ValueKind: JsonValueKind.Number } v && v.TryGetDouble(out double n) && double.IsFinite(n) ? n : 0;
}

internal sealed record Machine(string Id, string Name, string Os, string Host, string[] IPs, uint Flags, ulong User, bool Local, bool InboundOnly, bool Tagged)
{
    internal bool HiddenName { get; init; }
    internal bool CanOpen => !InboundOnly && Accessible && (Flags & Core.Open) != 0;
    internal bool CanCheck => !InboundOnly && Accessible && (Flags & Core.Probe) != 0;
    internal bool Computer => (Flags & Core.Computer) != 0;
    internal bool Online => (Flags & Core.Online) != 0;
    internal string Account => Id + "@" + User.ToString(CultureInfo.InvariantCulture);
    internal string[] Addresses => IPs.Select(Core.Address).Where(s => s.Length != 0).Distinct().ToArray();
    internal string Address => Addresses.FirstOrDefault(s => !s.Contains(':')) ?? Addresses.FirstOrDefault() ?? "";
    internal bool Accessible => Online && User != 0 && Address != "";
    internal bool Matches(Machine? other) => other != null && Account == other.Account && Tagged == other.Tagged &&
        InboundOnly == other.InboundOnly && Accessible && other.Accessible && Addresses.ToHashSet().SetEquals(other.Addresses);
    internal (string local, string remote)? Route(Machine peer)
    {
        foreach (var pair in Routes(peer)) return pair;
        return null;
    }
    internal IEnumerable<(string local, string remote)> Routes(Machine peer)
    {
        if (!Local || !Accessible || !peer.CanOpen || Id == peer.Id) yield break;
        foreach (bool v6 in new[] { false, true })
        {
            var a = Addresses.FirstOrDefault(x => x.Contains(':') == v6);
            var b = peer.Addresses.FirstOrDefault(x => x.Contains(':') == v6);
            if (a != null && b != null && a != b) yield return (a, b);
        }
    }
}

internal sealed record Access(string Owner, bool Paused = false, bool Pending = false, bool MobileHTTPS = false)
{
    internal static Access Disabled => new("");
    internal bool Enabled(Machine? me) => !Paused && !Pending && me is { Local: true, User: > 0 } && me.Account == Owner;
    // The tray can pause an offline preference without treating it as authorization.
    internal bool WaitingForNetwork(Machine? me) => !Paused && (Pending || (me == null && !string.IsNullOrEmpty(Owner)));
    internal bool Allows(Machine me, Machine peer, bool verified)
    {
        if (!me.Accessible || !peer.Accessible || peer.Local || me.Id == peer.Id) return false;
        uint bits = (Enabled(me) ? 1u : 0) | (verified ? 8u : 0);
        return Core.rr_authorize(me.User, peer.User, bits) != 0;
    }
}

internal sealed record Inventory(string State, bool Dns, Machine? Self, List<Machine> Peers, int Sharees, List<Machine> Incoming)
{
    internal string HttpsName { get; init; } = "";
    internal bool Running => State == "Running";
    internal Machine? Candidate(string address)
    {
        if (!Running || Self?.Accessible != true || Self.Addresses.Contains(address)) return null;
        var hits = Incoming.Where(x => x.Accessible && x.Addresses.Contains(address)).Take(2).ToList();
        return hits.Count == 1 ? hits[0] : null;
    }
    internal static string Clean(string text)
    {
        return string.Concat(text.EnumerateRunes().Where(c => !Rune.IsControl(c) &&
            Rune.GetUnicodeCategory(c) != UnicodeCategory.Format).Take(96)).Trim();
    }
    internal static Inventory Parse(string json)
    {
        using var doc = JsonDocument.Parse(json);
        var root = doc.RootElement;
        string state = root.Text("BackendState");
        if (state == "") throw new JsonException();
        Machine? Resolve(JsonElement n, bool local, Machine? current = null)
        {
            string id = n.Text("ID");
            if (id.Length == 0 || id.Length > 256) return null;
            string os = Clean(n.Text("OS")), host = Core.Hostname(n.Text("DNSName"));
            string label = Clean(n.Text("HostName"));
            const string placeholder = "device-of-shared-to-user";
            if (label.Length == 0 || label.Equals(placeholder, StringComparison.OrdinalIgnoreCase))
                label = host.Split('.')[0];
            bool hidden = label.Length == 0 || label.Equals(placeholder, StringComparison.OrdinalIgnoreCase);
            var ips = n.Item("TailscaleIPs");
            string[] addresses = ips.ValueKind == JsonValueKind.Array ?
                ips.EnumerateArray().Where(a => a.ValueKind == JsonValueKind.String).Select(a => a.GetString() ?? "").ToArray() : [];
            if (hidden)
            {
                string display = Clean(root.Item("User").Item(n.IdNumber("UserID").ToString(CultureInfo.InvariantCulture)).Text("DisplayName"));
                if (display.Length == 0 || display.Contains('@')) display = n.Flag("ShareeNode") ? "공유 기기" : "기기";
                var valid = addresses.Select(Core.Address).Where(a => a.Length > 0).ToArray();
                var ip = valid.FirstOrDefault(a => !a.Contains(':')) ?? valid.FirstOrDefault();
                string suffix = ip == null ? string.Concat(id.TakeLast(6)) : ip.Contains(':') ? string.Concat(ip.TakeLast(9)) :
                    string.Join(".", ip.Split('.').TakeLast(2));
                label = display + " · " + suffix;
            }
            uint f = Core.Rules(os, local, false, n.Flag("Online"), n.Flag("Expired"),
                state == "Running", id == current?.Id || host != "" && host == current?.Host, current == null, addresses.Any(a => Core.Address(a) != ""));
            if ((f & Core.Show) == 0 || current != null && addresses.Intersect(current.IPs).Any()) return null;
            string platform = os.ToLowerInvariant() switch
            {
                "mac" or "macos" or "darwin" => "macOS",
                "windows" => "Windows",
                "linux" => "Linux",
                "ios" => "iOS",
                "android" => "Android",
                "tvos" => "tvOS",
                "" => "기기",
                _ => os
            };
            return new Machine(id, label, platform, host, addresses, f, n.IdNumber("UserID"), local,
                n.Flag("ShareeNode"), n.Item("Tags") is { ValueKind: JsonValueKind.Array } tags && tags.GetArrayLength() > 0) { HiddenName = hidden };
        }
        Machine? me = Resolve(root.Item("Self"), true);
        var candidates = new List<Machine>();
        var ids = new HashSet<string>();
        var peers = root.Item("Peer");
        int sharees = 0;
        if (peers.ValueKind == JsonValueKind.Object)
        {
            foreach (var item in peers.EnumerateObject())
            {
                if (item.Value.Flag("ShareeNode")) sharees++;
                var p = Resolve(item.Value, false, me);
                if (p != null && ids.Add(p.Id)) candidates.Add(p);
            }
        }
        var sorted = candidates.OrderByDescending(p => p.CanOpen).ThenByDescending(p => p.Online)
            .ThenByDescending(p => p.Computer).ThenBy(p => p.Name, StringComparer.CurrentCultureIgnoreCase).ThenBy(p => p.Id).ToList();
        bool dns=root.Item("CurrentTailnet").Flag("MagicDNSEnabled");
        var domains=root.Item("CertDomains");
        bool https=dns && me?.Host is { Length: >0 } && domains.ValueKind==JsonValueKind.Array &&
            domains.EnumerateArray().Any(d => d.ValueKind==JsonValueKind.String && Core.Hostname(d.GetString()!)==me.Host);
        return new Inventory(state, dns, me, sorted, sharees, sorted.Where(p => p.User > 0 && p.Address != "").ToList())
            { HttpsName=https ? me!.Host : "" };
    }
}

internal sealed class Input
{
    private readonly uint[] state = new uint[Core.rr_words()];
    private double x = .5, y = .5;
    internal bool Active => Core.rr_active(state) != 0;
    internal uint Mods => Core.rr_mods(state);
    internal uint Buttons => Core.rr_mask(state);
    internal object Begin(bool caps, bool locked, int languageKeys = 0, int commandID = 0, bool basic = false)
    {
        x = y = .5;
        Core.rr_begin(state, caps ? 1u : 0u);
        return new { kind = "begin", @lock = locked, caps, languageKeys, commandID, basic };
    }
    private object Key(string kind, uint id, bool repeat = false) => new { kind, code = Core.Codes[id], mods = Mods, repeat };
    private object Button(string kind, uint id, int clicks = 1) => new { kind, button = id - Core.Mouse, buttons = Buttons, mods = Mods, x, y, clicks };
    // The ordinary viewer starts a session on the first input. The OS may
    // already reflect the *new* lock by then. Begin with the preceding value.
    internal static bool InitialCaps(JsonElement e, bool current) =>
        e.Text("kind") == "keydown" && e.Text("code") == "CapsLock" && !e.Flag("repeat")
            ? !(e.Item("caps").ValueKind is JsonValueKind.True or JsonValueKind.False ? e.Flag("caps") : current)
            : current;
    internal object? ApplyKey(KeyEdge key)
    {
        if (!Active || key.Exit || !Core.Ids.TryGetValue(key.Code, out uint id)) return null;
        uint edge = Core.rr_event(state, id, (key.Down ? Core.Down : 0) | (key.Repeat ? Core.Repeat : 0), 0);
        if (edge == 0) return null;
        if (id == 57 && key.Down) Core.rr_caps(state, key.Caps ? 1u : 0u);
        return Key(key.Down ? "keydown" : "keyup", id, (edge & Core.Repeat) != 0);
    }
    internal object? Apply(JsonElement e, bool extra, bool locked)
    {
        if (!Active) return null;
        string kind = e.Text("kind");
        if (kind == "keydown" || kind == "keyup")
        {
            bool caps = e.Item("caps").ValueKind is JsonValueKind.True or JsonValueKind.False ?
                e.Flag("caps") : ((int)e.Number("mods") & 16) != 0;
            return ApplyKey(new(e.Text("code"), kind == "keydown", e.Flag("repeat"), caps));
        }
        if (locked)
        {
            if (kind == "mousemove")
            {
                x = Math.Clamp(x + e.Number("rx"), 0, 1);
                y = Math.Clamp(y + e.Number("ry"), 0, 1);
            }
        }
        else
        {
            x = Math.Clamp(e.Number("x"), 0, 1);
            y = Math.Clamp(e.Number("y"), 0, 1);
        }
        if (kind == "mousedown" || kind == "mouseup")
        {
            double b = e.Number("button");
            if (b < 0 || b > 9 || b % 1 != 0) return null;
            uint flags = kind == "mousedown" ? Core.Down : 0;
            if (b > 4)
            {
                if (!extra || !Core.Ids.TryGetValue("F" + ((int)b + 8), out uint f)) return null;
                return Core.rr_event(state, f, flags, (uint)b) == 0 ? null : Key(flags == 0 ? "keyup" : "keydown", f);
            }
            uint id = Core.Mouse + (uint)b;
            return Core.rr_event(state, id, flags, 0) == 0 ? null : Button(kind, id, Math.Clamp((int)e.Number("clicks"), 1, 8));
        }
        if (kind == "mousemove") return new { kind, x, y, buttons = Buttons, mods = Mods };
        if (kind == "wheel") return new { kind, x, y, mods = Mods | (e.Flag("pinch") ? 2u : 0u), pinch = e.Flag("pinch") && (Mods & 2) == 0, lines = e.Flag("lines"), buttons = Buttons, dx = e.Number("dx"), dy = e.Number("dy") };
        return null;
    }
    internal List<object> End()
    {
        var frames = new List<object>();
        if (!Active) return frames;
        for (uint id = Core.rr_release(state); id != Core.None; id = Core.rr_release(state))
            frames.Add(id >= Core.Mouse ? Button("mouseup", id) : Key("keyup", id));
        frames.Add(new { kind = "end" });
        return frames;
    }
}
