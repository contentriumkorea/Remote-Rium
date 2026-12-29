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

internal sealed class WindowsDesktop : ISharedDesktop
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
    private static EncoderParameters Compression(long quality)
    {
        var parameters = new EncoderParameters(1);
        parameters.Param[0] = new EncoderParameter(System.Drawing.Imaging.Encoder.Quality, quality);
        return parameters;
    }
    private readonly EncoderParameters[] encoders = [Compression(93), Compression(85), Compression(74), Compression(60), Compression(45)];
    private readonly MemoryStream jpg = new();
    private byte[]? previous;
    private long previousUpdate;
    private bool inputBlocked;
    private long lastCheck;

    public void Start()
    {
        if (!Environment.UserInteractive || Screen.PrimaryScreen is not Screen screen) throw new InvalidOperationException();
        bounds = screen.Bounds;
        sound = new SystemAudio();
        var all = SystemInformation.VirtualScreen;
        pointer = new WindowsPointer(Post, key => (ushort)MapVirtualKeyW(key, 0),
            bounds.Left - all.Left, bounds.Top - all.Top, bounds.Width, bounds.Height, all.Width, all.Height, Korean.Prepare);
        uint size = Core.rr_capture_size((uint)bounds.Width, (uint)bounds.Height);
        if (size == 0) throw new InvalidOperationException();
        int width = (int)(size >> 16), height = (int)(size & 0xffff);
        full = new Bitmap(bounds.Width, bounds.Height, PixelFormat.Format32bppRgb);
        capture = Graphics.FromImage(full);
        if (width != bounds.Width || height != bounds.Height)
        {
            scaled = new Bitmap(width, height, PixelFormat.Format32bppRgb);
            resize = Graphics.FromImage(scaled);
            resize.InterpolationMode = InterpolationMode.HighQualityBicubic;
            resize.PixelOffsetMode = PixelOffsetMode.Half;
            resize.CompositingMode = CompositingMode.SourceCopy;
        }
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
        foreach (var parameters in encoders)
        {
            jpg.SetLength(0);
            (scaled ?? full!).Save(jpg, codec, parameters);
            if (Core.rr_size_ok(8, (uint)jpg.Length) == 1) break;
        }
        if (Core.rr_size_ok(8, (uint)jpg.Length) != 1) throw new InvalidOperationException();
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
        foreach (var parameters in encoders) parameters.Dispose();
        jpg.Dispose(); previous = null;
    }
}
