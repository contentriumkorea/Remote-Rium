using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text.Json;

namespace RemoteRium;

// Windows x64 INPUT. The test target routes the same records to an in-memory sink.
[StructLayout(LayoutKind.Explicit, Size = 40)]
internal struct NativeInput
{
    [FieldOffset(0)] internal uint Type;
    [FieldOffset(8)] internal int X;
    [FieldOffset(12)] internal int Y;
    [FieldOffset(16)] internal uint Data;
    [FieldOffset(20)] internal uint MouseFlags;
    [FieldOffset(8)] internal ushort Key;
    [FieldOffset(10)] internal ushort Scan;
    [FieldOffset(12)] internal uint KeyFlags;
}

internal sealed class WindowsPointer(Action<NativeInput> post, Func<ushort, ushort> scan,
    int left, int top, int width, int height, int virtualWidth, int virtualHeight,
    Func<bool>? prepareKorean = null)
{
    private double wheelX, wheelY;
    private Core.Pinch pinch;
    private bool function;
    // Fn has no VK of its own in Windows. Resolve standard Mac Fn navigation
    // on the initial press and use the same destination for repeat and release.
    private readonly Dictionary<string, string> heldKeys = new(StringComparer.Ordinal);
    internal static string FunctionKey(string key) => key switch
    {
        "ArrowLeft" => "Home", "ArrowRight" => "End", "ArrowUp" => "PageUp",
        "ArrowDown" => "PageDown", "Backspace" => "Delete", "Enter" => "NumpadEnter",
        _ => key
    };
    private static readonly Dictionary<string, int> names = new(StringComparer.Ordinal)
    {
        ["Backspace"] = 8,
        ["Tab"] = 9,
        ["Enter"] = 13,
        ["NumpadEnter"] = 13,
        ["Pause"] = 19,
        ["CapsLock"] = 20,
        ["Lang1"] = 21,
        ["Lang2"] = 25,
        ["KanaMode"] = 21,
        ["Convert"] = 28,
        ["NonConvert"] = 29,
        ["Escape"] = 27,
        ["Space"] = 32,
        ["PageUp"] = 33,
        ["PageDown"] = 34,
        ["End"] = 35,
        ["Home"] = 36,
        ["ArrowLeft"] = 37,
        ["ArrowUp"] = 38,
        ["ArrowRight"] = 39,
        ["ArrowDown"] = 40,
        ["PrintScreen"] = 44,
        ["Insert"] = 45,
        ["Delete"] = 46,
        ["Help"] = 47,
        ["MetaLeft"] = 91,
        ["MetaRight"] = 92,
        ["ContextMenu"] = 93,
        ["NumpadMultiply"] = 106,
        ["NumpadAdd"] = 107,
        ["NumpadComma"] = 108,
        ["NumpadSubtract"] = 109,
        ["NumpadDecimal"] = 110,
        ["NumpadDivide"] = 111,
        ["NumLock"] = 144,
        ["ScrollLock"] = 145,
        ["NumpadEqual"] = 146,
        ["NumpadClear"] = 12,
        ["ShiftLeft"] = 160,
        ["ShiftRight"] = 161,
        ["ControlLeft"] = 162,
        ["ControlRight"] = 163,
        ["AltLeft"] = 164,
        ["AltRight"] = 165,
        ["BrowserBack"] = 166,
        ["BrowserForward"] = 167,
        ["BrowserRefresh"] = 168,
        ["BrowserStop"] = 169,
        ["BrowserSearch"] = 170,
        ["BrowserFavorites"] = 171,
        ["BrowserHome"] = 172,
        ["AudioVolumeMute"] = 173,
        ["AudioVolumeDown"] = 174,
        ["AudioVolumeUp"] = 175,
        ["MediaTrackNext"] = 176,
        ["MediaTrackPrevious"] = 177,
        ["MediaStop"] = 178,
        ["MediaPlayPause"] = 179,
        ["LaunchMail"] = 180,
        ["MediaSelect"] = 181,
        ["LaunchApp1"] = 182,
        ["LaunchApp2"] = 183,
        ["Semicolon"] = 186,
        ["Equal"] = 187,
        ["Comma"] = 188,
        ["Minus"] = 189,
        ["Period"] = 190,
        ["Slash"] = 191,
        ["Backquote"] = 192,
        ["BracketLeft"] = 219,
        ["Backslash"] = 220,
        ["BracketRight"] = 221,
        ["Quote"] = 222,
        ["IntlBackslash"] = 226,
        ["IntlYen"] = 220,
        ["IntlRo"] = 226,
        ["Select"] = 41
    };
    internal static ushort KeyCode(string key)
    {
        if (key.Length == 4 && key.StartsWith("Key", StringComparison.Ordinal) && key[3] is >= 'A' and <= 'Z') return key[3];
        if (key.Length == 6 && key.StartsWith("Digit", StringComparison.Ordinal) && char.IsAsciiDigit(key[5])) return key[5];
        if (key.Length == 7 && key.StartsWith("Numpad", StringComparison.Ordinal) && char.IsAsciiDigit(key[6]))
            return (ushort)(96 + key[6] - '0');
        if (key.StartsWith('F') && int.TryParse(key.AsSpan(1), out int f) && f is >= 1 and <= 24)
            return (ushort)(111 + f);
        return (ushort)names.GetValueOrDefault(key);
    }
    private void Keyboard(string code, bool down)
    {
        ushort vk = KeyCode(code);
        if (vk == 0) return;
        bool extended = vk is >= 33 and <= 40 or 44 or 45 or 46 or 91 or 92 or 93 or 111 or 144 or 163 or 165 or >= 166 and <= 183 || code == "NumpadEnter";
        post(new NativeInput { Type = 1, Key = vk, Scan = scan(vk), KeyFlags = (extended ? 1u : 0u) | (down ? 0u : 2u) });
    }
    private void Mouse(uint flags, int data = 0, int x = 0, int y = 0)
    {
        post(new NativeInput { Type = 0, X = x, Y = y, Data = unchecked((uint)data), MouseFlags = flags });
    }
    internal void Perform(JsonElement e)
    {
        string kind = e.Text("kind");
        if (kind == "end") { function = false; heldKeys.Clear(); wheelX = wheelY = 0; pinch = default; return; }
        if (kind is "gesturestart" or "gestureend") { pinch = default; return; }
        if (kind == "text")
        {
            // KEYEVENTF_UNICODE takes one UTF-16 code unit per event, including surrogates.
            foreach (char unit in e.Text("text"))
            {
                post(new NativeInput { Type = 1, Scan = unit, KeyFlags = 4 });
                post(new NativeInput { Type = 1, Scan = unit, KeyFlags = 6 });
            }
            return;
        }
        if (kind == "language")
        {
            if (prepareKorean?.Invoke() == true) { Keyboard("Lang1", true); Keyboard("Lang1", false); }
            return;
        }
        if (kind is "keydown" or "keyup")
        {
            string key = e.Text("code");
            bool down = kind == "keydown";
            if (key == "Fn") { function = down; return; }
            if (!heldKeys.TryGetValue(key, out string? dest))
            {
                dest = function && down ? FunctionKey(key) : key;
                // Several physical sources use the same Win32 key. Press it once
                // and keep it depressed while any of those sources remains held.
                dest = dest switch
                {
                    "IntlYen" => "Backslash", "IntlRo" => "IntlBackslash", "KanaMode" => "Lang1",
                    _ => dest
                };
                if (!down) return;
                bool other = heldKeys.ContainsValue(dest);
                heldKeys[key] = dest;
                if (other) return;
            }
            if (!down) heldKeys.Remove(key);
            if (down || !heldKeys.ContainsValue(dest)) Keyboard(dest, down);
            return;
        }
        int steps = 0;
        if (kind == "gesturechange" || e.Flag("pinch"))
        {
            double delta = kind == "gesturechange" ? e.Number("amount") : -e.Number("dy") / 120.0;
            if (!double.IsFinite(delta) || Math.Abs(delta)>=140) return;
            steps = Core.rr_pinch_step(ref pinch,kind=="gesturechange"?1u:2u,
                (int)Math.Round(delta*1_000_000,MidpointRounding.AwayFromZero),unchecked((uint)Environment.TickCount64));
            if (steps==0) return;
        }
        int x = (int)Math.Round(65535.0 * (left + e.Number("x") * (width - 1)) / Math.Max(1, virtualWidth - 1));
        int y = (int)Math.Round(65535.0 * (top + e.Number("y") * (height - 1)) / Math.Max(1, virtualHeight - 1));
        Mouse(0xc001, 0, x, y); // absolute virtual desktop, including displays with negative origins
        if (kind is "mousedown" or "mouseup")
        {
            bool down = kind == "mousedown";
            int b = (int)e.Number("button");
            uint flags = b switch { 0 => down ? 2u : 4u, 1 => down ? 32u : 64u, 2 => down ? 8u : 16u, 3 or 4 => down ? 128u : 256u, _ => 0 };
            if (flags != 0) Mouse(flags, b >= 3 ? b - 2 : 0);
            return;
        }
        if (steps!=0)
        {
            bool ctrl = heldKeys.ContainsKey("ControlLeft") || heldKeys.ContainsKey("ControlRight");
            if (!ctrl) Keyboard("ControlLeft", true);
            for(int i=0;i<Math.Abs(steps);i++) Mouse(0x800,steps>0 ? 120 : -120);
            if (!ctrl) Keyboard("ControlLeft", false);
        }
        else if (kind == "wheel")
        {
            pinch = default;
            double scale = e.Flag("lines") ? 120d / 32d : 1.2;
            wheelX += e.Number("dx") * scale;
            wheelY -= e.Number("dy") * scale;
            int h = (int)wheelX, v = (int)wheelY;
            wheelX -= h; wheelY -= v;
            if (v != 0) Mouse(0x800, v);
            if (h != 0) Mouse(0x1000, h);
        }
    }
}
