using System;
using System.Runtime.InteropServices;
using System.Threading;

namespace RemoteRium;

// Use only layouts that the owner has already installed. The receiver runs on
// the input worker, so the next physical keystroke follows the layout request.
internal static class Korean
{
    internal static bool IsKorean(nint layout) => (layout.ToInt64() & 0x3ff) == 0x12;
    internal static nint Choose(nint current, ReadOnlySpan<nint> installed)
    {
        if (IsKorean(current)) return current;
        foreach (var layout in installed) if (IsKorean(layout)) return layout;
        return 0;
    }
    internal static bool NeedsKey(bool sameWindow, bool wasKorean, bool nowKorean, bool native)
        => sameWindow && nowKorean && (wasKorean || !native);

    [DllImport("user32.dll")] private static extern nint GetForegroundWindow();
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(nint window, nint process);
    [DllImport("user32.dll")] private static extern nint GetKeyboardLayout(uint thread);
    [DllImport("user32.dll")] private static extern int GetKeyboardLayoutList(int count, [Out] nint[]? list);
    [DllImport("imm32.dll")] private static extern nint ImmGetDefaultIMEWnd(nint window);
    [DllImport("user32.dll", ExactSpelling = true)]
    private static extern nint SendMessageTimeoutW(nint window, uint message, nuint wp, nint lp,
        uint flags, uint milliseconds, out nuint response);

    internal static bool Configured()
    {
        int count = GetKeyboardLayoutList(0, null);
        if (count < 1 || count > 256) return false;
        var installed = new nint[count];
        return GetKeyboardLayoutList(count, installed) > 0 && Choose(0, installed) != 0;
    }

    internal static bool Prepare()
    {
        nint window = GetForegroundWindow();
        if (window == 0) return false;
        uint thread = GetWindowThreadProcessId(window, 0);
        if (thread == 0) return false;
        nint current = GetKeyboardLayout(thread);
        bool wasKorean = IsKorean(current);
        bool native = false;
        if (!wasKorean)
        {
            int count = GetKeyboardLayoutList(0, null);
            if (count < 1 || count > 256) return false;
            var installed = new nint[count];
            int returned = GetKeyboardLayoutList(count, installed);
            if (returned <= 0) return false;
            nint target = Choose(current, installed.AsSpan(0, Math.Min(count, returned)));
            // WM_INPUTLANGCHANGEREQUEST. Do not attach to a different input queue,
            // install a language, elevate, or change a system-wide default.
            if (target == 0 || window != GetForegroundWindow() ||
                SendMessageTimeoutW(window, 0x50, 0, target, 0x22, 180, out _) == 0) return false;
            for (int i = 0; i < 8 && !IsKorean(GetKeyboardLayout(thread)); ++i)
            {
                if (window != GetForegroundWindow()) return false;
                Thread.Sleep(5);
            }
            // If the newly selected IME is already in Hangul mode, an extra
            // VK_HANGUL would immediately switch it back to Latin.
            nint ime = ImmGetDefaultIMEWnd(window);
            native = ime != 0 && SendMessageTimeoutW(ime, 0x283, 1, 0, 0x22, 70, out var mode) != 0 &&
                (mode & 1) != 0;
        }
        return NeedsKey(GetForegroundWindow() == window, wasKorean, IsKorean(GetKeyboardLayout(thread)), native);
    }
}
