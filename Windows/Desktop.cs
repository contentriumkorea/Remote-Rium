using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Windows.Forms;

namespace RemoteRium;

internal sealed class WindowsDesktop(bool withSound) : ISharedDesktop
{
    [StructLayout(LayoutKind.Sequential)]
    private struct CursorInfo
    {
        internal int Size;
        internal int Flags;
        internal IntPtr Cursor;
        internal Point Position;
    }
    [StructLayout(LayoutKind.Sequential)]
    private struct IconInfo
    {
        internal int Icon, X, Y;
        internal IntPtr Mask, Color;
    }

    [DllImport("user32.dll", SetLastError = true)]
    private static extern uint SendInput(uint count, ref NativeInput input, int size);
    [DllImport("user32.dll")]
    private static extern uint MapVirtualKeyW(uint code, uint kind);
    [DllImport("user32.dll")]
    private static extern bool GetCursorInfo(ref CursorInfo info);
    [DllImport("user32.dll")]
    private static extern bool GetIconInfo(IntPtr icon, out IconInfo info);
    [DllImport("gdi32.dll")]
    private static extern bool DeleteObject(IntPtr handle);
    [DllImport("user32.dll")]
    private static extern bool DrawIconEx(IntPtr dc, int x, int y, IntPtr cursor, int w, int h, uint frame, IntPtr brush, uint flags);

    private SystemAudio? sound;
    public byte[]? Audio() => sound?.Take();
    private Rectangle bounds;
    private Bitmap? full, scaled;
    private Graphics? capture, resize;
    private WindowsPointer? pointer;
    private readonly ImageCodecInfo codec = ImageCodecInfo.GetImageEncoders().Single(i => i.FormatID == ImageFormat.Jpeg.Guid);
    private readonly EncoderParameters parameters = new(1);
    private readonly MemoryStream jpg = new();
    private byte[]? previous;
    private long previousUpdate;
    private bool inputBlocked;
    private long lastCheck;

    public void Start()
    {
        if (!Environment.UserInteractive || Screen.PrimaryScreen is not Screen screen) throw new InvalidOperationException();
        bounds = screen.Bounds;
        if (withSound) sound = new SystemAudio();
        var all = SystemInformation.VirtualScreen;
        pointer = new WindowsPointer(Post, key => (ushort)MapVirtualKeyW(key, 0),
            bounds.Left - all.Left, bounds.Top - all.Top, bounds.Width, bounds.Height, all.Width, all.Height, Korean.Prepare);
        double scale = Math.Min(1, Math.Min(1920d / Math.Max(bounds.Width, bounds.Height), 1080d / Math.Min(bounds.Width, bounds.Height)));
        full = new Bitmap(bounds.Width, bounds.Height, PixelFormat.Format32bppRgb);
        capture = Graphics.FromImage(full);
        if (scale < 1)
        {
            scaled = new Bitmap(Math.Max(2, (int)(bounds.Width * scale)), Math.Max(2, (int)(bounds.Height * scale)), PixelFormat.Format32bppRgb);
            resize = Graphics.FromImage(scaled);
            resize.InterpolationMode = InterpolationMode.Bilinear;
            resize.CompositingMode = CompositingMode.SourceCopy;
        }
        parameters.Param[0] = new EncoderParameter(System.Drawing.Imaging.Encoder.Quality, 78L);
    }
    private void DrawPointer(Graphics surface)
    {
        CursorInfo cursor = new() { Size = Marshal.SizeOf<CursorInfo>() };
        if (!GetCursorInfo(ref cursor) || cursor.Flags != 1 || !bounds.Contains(cursor.Position) || !GetIconInfo(cursor.Cursor, out var info)) return;
        try
        {
            var dc = surface.GetHdc();
            try
            {
                _ = DrawIconEx(dc, cursor.Position.X - bounds.Left - info.X, cursor.Position.Y - bounds.Top - info.Y, cursor.Cursor, 0, 0, 0, IntPtr.Zero, 3);
            }
            finally { surface.ReleaseHdc(dc); }
        }
        finally
        {
            if (info.Mask != IntPtr.Zero) DeleteObject(info.Mask);
            if (info.Color != IntPtr.Zero) DeleteObject(info.Color);
        }
    }
    public byte[]? Latest()
    {
        long now = Environment.TickCount64;
        if (now - lastCheck > 1000)
        {
            if (Screen.PrimaryScreen?.Bounds != bounds) throw new InvalidOperationException();
            lastCheck = now;
        }
        if (now - previousUpdate < 33) return null;
        previousUpdate = now;
        capture!.CopyFromScreen(bounds.Location, Point.Empty, bounds.Size, CopyPixelOperation.SourceCopy);
        DrawPointer(capture);
        if (scaled != null) resize!.DrawImage(full!, 0, 0, scaled.Width, scaled.Height);
        jpg.SetLength(0);
        (scaled ?? full!).Save(jpg, codec, parameters);
        if (previous != null && jpg.GetBuffer().AsSpan(0, (int)jpg.Length).SequenceEqual(previous)) return null;
        previous = jpg.ToArray();
        return previous;
    }
    private void Post(NativeInput e)
    {
        if (SendInput(1, ref e, Marshal.SizeOf<NativeInput>()) != 1) inputBlocked = true;
    }
    public void Perform(JsonElement e)
    {
        inputBlocked = false;
        pointer?.Perform(e);
        if (inputBlocked && e.Text("kind") is "keydown" or "mousedown" or "language") throw new InvalidOperationException();
    }
    public void Dispose()
    {
        sound?.Dispose();
        pointer = null;
        resize?.Dispose(); capture?.Dispose();
        scaled?.Dispose(); full?.Dispose();
        parameters.Dispose(); jpg.Dispose(); previous = null;
    }
}
