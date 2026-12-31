using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

namespace RemoteRium;

// Transient physical state for the active command window. Never transcribe or store text.
internal readonly record struct KeyEdge(string Code, bool Down, bool Repeat, bool Caps, bool Exit = false);
internal sealed class CommandKeys
{
    private readonly HashSet<uint> down = [];
    private bool caps, exiting, entryHeld;
    private uint localPrefix;
    internal void Reset(bool capsLock, bool toggleHeld = false, uint entryModifiers = 0)
    {
        localPrefix = entryModifiers & 3;
        entryHeld = toggleHeld;
        caps = capsLock;
        exiting = false;
        down.Clear();
    }
    private uint Modifiers =>
        (down.Contains(56) || down.Contains(60) ? 1u : 0) |
        (down.Contains(59) || down.Contains(62) ? 2u : 0) |
        (down.Contains(58) || down.Contains(61) ? 4u : 0) |
        (down.Contains(54) || down.Contains(55) ? 8u : 0);

    internal bool Route(uint vk, uint scan, bool extended, bool pressed, out KeyEdge edge)
    {
        edge = default;
        uint id = Core.rr_win_key(vk, scan, extended ? 1u : 0);
        if (!Core.Codes.TryGetValue(id, out var code)) return false;
        // WebView2 received the original toggle. It must see the release as well.
        if (code == "KeyI" && entryHeld)
        {
            if (!pressed) entryHeld = false;
            return false;
        }
        if (code is "Lang1" or "Lang2")
        {
            // Korean hardware may emit a make code only. Generate a complete pulse.
            if (pressed && !exiting) edge = new(code, true, false, caps);
            return true;
        }
        // Holding Ctrl and Shift while tapping I twice must also exit. The
        // pre-entry modifiers belong to Windows, so never emit their releases.
        if (!pressed)
        {
            if (id is 59 or 62) localPrefix &= ~2u;
            if (id is 56 or 60) localPrefix &= ~1u;
        }
        // Pass releases for keys already down before entry (including Ctrl+Shift+I)
        // to their original recipient, rather than stranding a local modifier.
        if (!pressed && !down.Remove(id)) return false;
        bool repeat = pressed && !down.Add(id);
        if (exiting) return true;
        if (pressed && !repeat && Core.rr_hotkey(id, Modifiers | localPrefix) == 1)
        {
            exiting = true;
            edge = new(code, true, false, caps, true);
            return true;
        }
        if (code == "CapsLock" && pressed && !repeat) caps = !caps;
        edge = new(code, pressed, repeat, caps);
        return true;
    }
}

#if !RIUM_TESTWIRE
// Windows only allows these system chords to be handled before OS dispatch.
// Installed only during an explicitly enabled foreground session. No background
// listener, file output, text conversion, or work on another application's keys.
internal sealed class ActiveKeyboard
{
    private delegate nint Callback(int status, nuint message, nint data);
    [StructLayout(LayoutKind.Sequential)]
    private struct KeyData
    {
        public uint VirtualKey, ScanCode, Flags, Time;
        public nuint ExtraInfo;
    }
    [DllImport("user32.dll")] private static extern nint GetForegroundWindow();
    [DllImport("user32.dll")] private static extern short GetAsyncKeyState(int key);
    [DllImport("user32.dll")] private static extern nint CallNextHookEx(nint hook, int code, nuint message, nint data);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
    private static extern nint GetModuleHandleW(string? module);
    [DllImport("user32.dll", ExactSpelling = true)]
    private static extern nint SetWindowsHookExW(int type, Callback callback, nint module, uint thread);
    [DllImport("user32.dll")] private static extern bool UnhookWindowsHookEx(nint hook);
    private readonly Callback callback;
    private readonly CommandKeys keys = new();
    private nint hook, owner;
    private Func<bool>? ready;
    private Action<KeyEdge>? deliver;
    internal ActiveKeyboard() => callback = Filter;
    internal bool Active => hook != 0 && owner != 0;
    internal bool Start(nint window, bool caps, bool fromShortcut, Func<bool> allowed, Action<KeyEdge> enqueue)
    {
        Stop();
        if (window == 0 || GetForegroundWindow() != window || !allowed()) return false;
        // Warm up interop before any OS callback.
        _ = Core.rr_win_key(0, 0, 0);
        // Inspect only the three toggle keys once, on a foreground shortcut.
        static bool Held(int key) => (GetAsyncKeyState(key) & 0x8000) != 0;
        uint entry = fromShortcut ? (Held(0x10) ? 1u : 0) | (Held(0x11) ? 2u : 0) : 0;
        keys.Reset(caps, fromShortcut && Held(0x49), entry);
        owner = window;
        ready = allowed;
        deliver = enqueue;
        hook = SetWindowsHookExW(13, callback, GetModuleHandleW(null), 0);
        if (hook == 0) Stop();
        return Active;
    }
    internal void Stop()
    {
        owner = 0;
        deliver = null;
        ready = null;
        if (hook != 0) UnhookWindowsHookEx(hook);
        hook = 0;
        keys.Reset(false);
        GC.KeepAlive(callback);
    }
    private nint Filter(int status, nuint message, nint data)
    {
        if (status == 0 && Active && GetForegroundWindow() == owner &&
            message is 0x100 or 0x101 or 0x104 or 0x105)
        {
            try
            {
                if (ready?.Invoke() == true && deliver is { } send)
                {
                    var key = Marshal.PtrToStructure<KeyData>(data);
                    if (keys.Route(key.VirtualKey, key.ScanCode, (key.Flags & 1) != 0,
                            message is 0x100 or 0x104, out var edge))
                    {
                        if (edge.Code != null) send(edge);
                        return 1;
                    }
                }
            }
            catch { /* Leave the original event to Windows if the window is closing. */ }
        }
        return CallNextHookEx(0, status, message, data);
    }
}
#endif
