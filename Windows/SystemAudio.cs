using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Threading;

namespace RemoteRium;

// WASAPI on the default render endpoint. Only an accepted viewing session creates this worker.
// The audio COM objects are acquired, used and released by the same MTA thread.
internal sealed class SystemAudio : IDisposable
{
    private readonly Thread worker;
    private readonly object sync = new();
    private readonly List<byte> queued = new(49152);
    private volatile bool stopping;
    internal SystemAudio()
    {
        worker = new Thread(Capture) { IsBackground = true, Name = "Remote Rium playback audio" };
        worker.SetApartmentState(ApartmentState.MTA);
        worker.Start();
    }
    internal byte[]? Take()
    {
        lock (sync)
        {
            if (queued.Count < 3840 || stopping) return null;
            var data = queued.ToArray();
            queued.Clear();
            return data;
        }
    }
    public void Dispose()
    {
        stopping = true;
        worker.Join(500);
        lock (sync) queued.Clear();
    }
    [StructLayout(LayoutKind.Sequential, Pack = 2)]
    private struct WaveFormat
    {
        internal ushort Tag, Channels;
        internal uint Rate, BytesPerSecond;
        internal ushort Alignment, Bits, Size;
    }
    [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IDevices
    {
        void EnumAudioEndpoints();
        void GetDefaultAudioEndpoint(int flow, int role, out IDevice device);
    }
    [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IDevice
    {
        void Activate(ref Guid id, uint context, IntPtr activation, [MarshalAs(UnmanagedType.IUnknown)] out object client);
    }
    [ComImport, Guid("1CB9AD4C-DBFA-4c32-B178-C2F568A703B2"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IClient
    {
        void Initialize(int mode, uint flags, long duration, long period, ref WaveFormat format, IntPtr session);
        void GetBufferSize();
        void GetStreamLatency();
        void GetCurrentPadding();
        void IsFormatSupported();
        void GetMixFormat();
        void GetDevicePeriod();
        void Start();
        void Stop();
        void Reset();
        void SetEventHandle();
        void GetService(ref Guid id, [MarshalAs(UnmanagedType.IUnknown)] out object service);
    }
    [ComImport, Guid("C8ADBD64-E71E-48a0-A4DE-185C395CD317"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface ICapture
    {
        void GetBuffer(out IntPtr data, out uint frames, out uint flags, IntPtr device, IntPtr clock);
        void ReleaseBuffer(uint frames);
        void GetNextPacketSize(out uint frames);
    }
    private void Capture()
    {
        // A display may come online before its speakers, or the output device
        // can be unplugged while connected. Retry off the UI and capture paths.
        while (!stopping)
        {
            CaptureDefaultOutput();
            lock (sync) queued.Clear();
            for (int i = 0; i < 20 && !stopping; ++i) Thread.Sleep(50);
        }
    }
    private void CaptureDefaultOutput()
    {
        IDevices? devices = null;
        IDevice? device = null;
        IClient? client = null;
        ICapture? reader = null;
        try
        {
            var type = Type.GetTypeFromCLSID(new Guid("BCDE0395-E52F-467C-8E3D-C4579291692E"), true)!;
            devices = (IDevices)Activator.CreateInstance(type)!;
            devices.GetDefaultAudioEndpoint(0, 1, out device); // eRender, eMultimedia
            var clientId = typeof(IClient).GUID;
            device.Activate(ref clientId, 23, IntPtr.Zero, out var raw);
            client = (IClient)raw;
            var format = new WaveFormat { Tag = 1, Channels = 2, Rate = 48000, BytesPerSecond = 192000, Alignment = 4, Bits = 16, Size = 0 };
            const uint loopback = 0x20000, convert = 0x80000000, src = 0x08000000;
            client.Initialize(0, loopback | convert | src, 1_000_000, 0, ref format, IntPtr.Zero);
            var captureId = typeof(ICapture).GUID;
            client.GetService(ref captureId, out var service);
            reader = (ICapture)service;
            client.Start();
            while (!stopping)
            {
                reader.GetNextPacketSize(out var available);
                if (available == 0) { Thread.Sleep(6); continue; }
                reader.GetBuffer(out var data, out var frames, out var flags, IntPtr.Zero, IntPtr.Zero);
                try
                {
                    if (frames is 0 or > 12288 || (flags & 2) != 0 || data == IntPtr.Zero) continue;
                    var packet = new byte[(int)frames * 4];
                    Marshal.Copy(data, packet, 0, packet.Length);
                    lock (sync)
                    {
                        if (queued.Count + packet.Length > 49152) queued.RemoveRange(0, queued.Count + packet.Length - 49152);
                        if (!stopping) queued.AddRange(packet);
                    }
                }
                finally { reader.ReleaseBuffer(frames); }
            }
        }
        catch (Exception ex) when (ex is COMException or InvalidCastException or InvalidOperationException or UnauthorizedAccessException or ArgumentException or NotSupportedException)
        {
            // Output may be absent, in exclusive use or unplugged. Keep the picture available.
        }
        finally
        {
            try { client?.Stop(); } catch (COMException) { }
            foreach (var item in new object?[] { reader, client, device, devices })
                if (item != null && Marshal.IsComObject(item)) Marshal.ReleaseComObject(item);
        }
    }
}
