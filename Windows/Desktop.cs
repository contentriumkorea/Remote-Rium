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

internal sealed class WindowsDesktop(Client owner) : ISharedDesktop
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
    public VideoChannel Video { get; } = new();
    private Core.VideoState state;
    private Client.Motion? motion;
    private bool videoFailed, fallback;
    private long lastMotion;
    private byte[] shadow = Array.Empty<byte>();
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
    private readonly EncoderParameters[] encoders = [Compression(96), Compression(93), Compression(88), Compression(80), Compression(70), Compression(58), Compression(45), Compression(32), Compression(22)];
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
        uint size = Core.rr_detail_size((uint)bounds.Width, (uint)bounds.Height);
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
    private static Bitmap Downsample(Bitmap source)
    {
        uint size = Core.rr_capture_size((uint)source.Width, (uint)source.Height);
        int width=(int)(size>>16), height=(int)(size&65535);
        if (size==0) throw new InvalidOperationException();
        var result=new Bitmap(width,height,PixelFormat.Format32bppRgb);
        try
        {
            using var resize=Graphics.FromImage(result);
            resize.InterpolationMode=InterpolationMode.HighQualityBicubic;
            resize.PixelOffsetMode=PixelOffsetMode.Half;
            resize.CompositingMode=CompositingMode.SourceCopy;
            resize.DrawImage(source, 0, 0, width, height);
            return result;
        }
        catch { result.Dispose(); throw; }
    }
    private ulong Difference(Bitmap source)
    {
        int w=source.Width, h=source.Height;
        if (shadow.Length != checked(w*h*4)) shadow=new byte[w*h*4];
        var pixels=source.LockBits(new Rectangle(0,0,w,h),ImageLockMode.ReadOnly,PixelFormat.Format32bppRgb);
        try
        {
            if (pixels.Stride<w*4) throw new InvalidDataException();
            return Core.rr_regions(pixels.Scan0,checked((uint)(pixels.Stride*h)),(uint)pixels.Stride,
                (uint)w,(uint)h,shadow,(uint)shadow.Length,ref state);
        }
        finally { source.UnlockBits(pixels); }
    }
    private byte[]? Encode(Bitmap source, bool detail, uint width, uint height, Core.VideoPlan plan)
    {
        if (detail && plan.Mode is 2 or 3)
        {
            jpg.SetLength(0);
            source.Save(jpg,ImageFormat.Png);
            bool send = plan.Mode==3 ? Core.rr_video_polish(ref state,in plan,checked((uint)jpg.Length))==1
                                     : jpg.Length<=512*1024;
            if (send)
            {
                var png=Core.VideoPacket(jpg.GetBuffer().AsSpan(0,(int)jpg.Length),width,height,plan,2);
                if (png!=null) return png;
            }
            if (plan.Mode==3) return null;
        }
        for (int i=plan.Mode==4 ? 1 : 0; i<encoders.Length; i++)
        {
            jpg.SetLength(0);
            source.Save(jpg,codec,encoders[i]);
            if (jpg.Length > 4_194_304 - (detail ? 18 : 0)) continue;
            var data=jpg.GetBuffer().AsSpan(0,(int)jpg.Length);
            if (detail) return Core.VideoPacket(data,width,height,plan,1) ?? throw new InvalidDataException();
            if (Core.rr_jpeg(jpg.GetBuffer(),(uint)jpg.Length)!=1) throw new InvalidDataException();
            if (previous!=null && data.SequenceEqual(previous)) return null;
            previous=jpg.ToArray();
            return previous;
        }
        throw new InvalidDataException();
    }
    public byte[]? Latest()
    {
        long now = Environment.TickCount64;
        if (now - lastCheck > 1000)
        {
            if (Screen.PrimaryScreen?.Bounds != bounds) throw new InvalidOperationException();
            lastCheck = now;
        }
        bool detail = Video.Detail;
        // The sender has already acquired its next regular picture credit.
        // Never recapture or advance the 16 ms sampling clock for a refinement.
        // While waiting for the next capture, finish pending small regions
        // from this surface. Once a new sample is due, scan that one instead.
        bool reuse = detail && (Video.Codec != 1 || fallback) &&
            ((state.Pending != 0 && now - previousUpdate < 16 && Video.Delay <= 12) ||
             (state.FollowupAt != 0 && Core.rr_video_followup(ref state,unchecked((uint)now),Video.Delay) == 1));
        if (!reuse)
        {
            if (now - previousUpdate < (detail ? 16 : 33)) return null;
            previousUpdate = now;
            capture!.CopyFromScreen(bounds.Location, Point.Empty, bounds.Size, CopyPixelOperation.SourceCopy);
            if (Video.ShowCursor) DrawPointer(capture);
            if (scaled != null) resize!.DrawImage(full!, 0, 0, scaled.Width, scaled.Height);
        }
        var source=scaled ?? full!;
        uint width=(uint)source.Width, height=(uint)source.Height;
        if (!detail)
        {
            uint target=Core.rr_capture_size(width,height);
            if (target==(width<<16 | height)) return Encode(source,false,width,height,default);
            using var compat=Downsample(source);
            return Encode(compat,false,width,height,default);
        }
        previous=null;
        uint choice=Video.Codec;
        if (choice==1 && !fallback)
        {
            state=default;
            fallback=true;
            motion?.Dispose(); motion=null;
        }
        if (motion!=null && now-lastMotion>3000) { motion.Dispose(); motion=null; }
        state.Codec=videoFailed ? 0 : choice | (Video.Clips ? 0x100u : 0u);
        ulong change=reuse ? 0 : Difference(source);
        uint delay=Video.Delay; Video.Delay=0;
        if (Core.rr_video_step(ref state,width,height,change,unchecked((uint)now),delay,out var plan)!=1)
            throw new InvalidDataException();
        if (plan.Mode==0) return null;
        if (plan.Mode==5)
        {
            motion ??= new Client.Motion(owner);
            // Difference has already copied the current BGRA rows without padding.
            var picture = motion.Encode(shadow,width,height,plan,state.Throttled!=0);
            lastMotion=now;
            if (picture!=null) return picture;
            videoFailed=true; motion.Dispose(); motion=null; state.Preview=0; state.Clip=0; plan.Mode=1;
        }
        if (plan.Mode==4)
        {
            using var preview=Downsample(source);
            return Encode(preview,true,width,height,plan);
        }
        if (plan.Width==width && plan.Height==height) return Encode(source,true,width,height,plan);
        var box=new Rectangle((int)plan.X,(int)plan.Y,(int)plan.Width,(int)plan.Height);
        using var patch=source.Clone(box,PixelFormat.Format32bppRgb);
        return Encode(patch,true,width,height,plan);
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
        motion?.Dispose(); motion=null;
        sound?.Dispose();
        pointer = null;
        resize?.Dispose(); capture?.Dispose();
        scaled?.Dispose(); full?.Dispose();
        foreach (var parameters in encoders) parameters.Dispose();
        jpg.Dispose(); previous = null; shadow = Array.Empty<byte>();
    }
}
