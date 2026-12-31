using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.Win32.SafeHandles;

namespace RemoteRium;

internal sealed class ServeConfig
{
    private readonly List<JsonElement> rows=new();
    internal ServeConfig(string json)
    {
        using var doc=JsonDocument.Parse(json);
        var root=doc.RootElement.Clone();
        if (root.ValueKind!=JsonValueKind.Object) throw new InvalidDataException();
        rows.Add(root);
        var groups=root.Item("Foreground");
        if (groups.ValueKind!=JsonValueKind.Undefined)
            foreach (var entry in groups.EnumerateObject()) rows.Add(entry.Value);
    }
    private bool Safe(string port) => rows.All(row =>
        row.Item("AllowFunnel").ValueKind==JsonValueKind.Undefined ||
        !row.Item("AllowFunnel").EnumerateObject().Any(k => k.Name.EndsWith(":"+port,StringComparison.Ordinal) &&
            k.Value.ValueKind!=JsonValueKind.False));
    internal bool Free(string port) => Safe(port) && rows.All(row =>
        (row.Item("TCP").ValueKind==JsonValueKind.Undefined ||
            (row.Item("TCP").ValueKind==JsonValueKind.Object && row.Item("TCP").Item(port).ValueKind==JsonValueKind.Undefined)) &&
        (row.Item("Web").ValueKind==JsonValueKind.Undefined ||
            !row.Item("Web").EnumerateObject().Any(k=>k.Name.EndsWith(":"+port,StringComparison.Ordinal))));
    internal bool Owns(string port,string name,string target)
    {
        if (!Safe(port) || rows[0].Item("TCP").Item(port).ValueKind!=JsonValueKind.Undefined) return false;
        var found=rows.Skip(1).Where(r=>r.Item("TCP").Item(port).ValueKind==JsonValueKind.Object).ToList();
        if (found.Count!=1) return false;
        var tcp=found[0].Item("TCP").Item(port);
        if (port=="80") return tcp.Text("TCPForward")==target;
        return tcp.Flag("HTTPS") && found[0].Item("Web").Item(name+":443").Item("Handlers").Item("/").Text("Proxy")==target;
    }
}

// Job membership ensures that a foreground CLI cannot outlive a crashed host.
internal static class ServeJob
{
    [StructLayout(LayoutKind.Sequential)]
    private struct Limits
    {
        public long PerProcess,PerJob;
        public uint Flags;
        public UIntPtr MinSet,MaxSet;
        public uint Count;
        public UIntPtr Affinity;
        public uint Priority,Scheduling;
        public ulong Read,Write,Other,ReadBytes,WriteBytes,OtherBytes;
        public UIntPtr ProcessLimit,JobLimit,PeakProcess,PeakJob;
    }
    [DllImport("kernel32.dll",EntryPoint="CreateJobObjectW")]
    private static extern SafeFileHandle CreateJobObject(IntPtr attributes,IntPtr name);
    [DllImport("kernel32.dll")]
    private static extern bool SetInformationJobObject(SafeFileHandle job,int type,ref Limits data,uint size);
    [DllImport("kernel32.dll")]
    internal static extern bool AssignProcessToJobObject(SafeFileHandle job,IntPtr process);
    internal static SafeFileHandle Create()
    {
        var handle=CreateJobObject(IntPtr.Zero,IntPtr.Zero);
        var config=new Limits { Flags=0x2000 }; // JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
        if (!handle.IsInvalid && SetInformationJobObject(handle,9,ref config,(uint)Marshal.SizeOf<Limits>())) return handle;
        handle.Dispose();
        throw new IOException();
    }
}

internal sealed class MobileServe(string name,string[] addresses)
{
    internal string Name=>name;
    private readonly object sync=new();
    private readonly CancellationTokenSource stop=new();
    private readonly SemaphoreSlim gate=new(6,6);
    private readonly string prefix=Guid.NewGuid().ToString("N");
    private readonly List<TcpListener> listeners=new();
    private readonly List<Process> children=new();
    private SafeFileHandle? job;
    private bool https,shortUrl;
    private long? failedAt;
    internal bool Ready {get {lock(sync) return !stop.IsCancellationRequested && https;}}
    internal bool Retry {get {lock(sync) return failedAt is long time && Environment.TickCount64-time>60000;}}
    internal string Status {get {lock(sync) return stop.IsCancellationRequested ? "unavailable" :
        !https ? "starting" : shortUrl ? "both" : "https";}}
    internal void Stop()
    {
        lock(sync)
        {
            if (stop.IsCancellationRequested) return;
            stop.Cancel();
            foreach (var listener in listeners) listener.Stop();
            job?.Dispose();
            foreach (var child in children) child.Dispose();
        }
    }
    private async Task<ServeConfig> Config() =>
        new(await Network.Cli(stop.Token,"serve","status","--json").ConfigureAwait(false));
    private async Task<(TcpListener Server,string Target)> Launch(string port)
    {
        var path=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),"Tailscale","tailscale.exe");
        if (!File.Exists(path) || !(await Config().ConfigureAwait(false)).Free(port)) throw new IOException();
        var server=new TcpListener(IPAddress.Loopback,0) { ExclusiveAddressUse=true };
        var process=new Process { StartInfo=new ProcessStartInfo(path)
        {
            CreateNoWindow=true,UseShellExecute=false,RedirectStandardInput=true,
            RedirectStandardOutput=true,RedirectStandardError=true
        }};
        try
        {
            string target;
            lock(sync)
            {
                stop.Token.ThrowIfCancellationRequested();
                job??=ServeJob.Create();
                server.Start(8);
                string local="127.0.0.1:"+((IPEndPoint)server.LocalEndpoint).Port;
                target=port=="443" ? "http://"+local+"/"+prefix : local;
                foreach (var arg in new[]{"serve",port=="443"?"--https=443":"--tcp=80",port=="443"?target:"tcp://"+target})
                    process.StartInfo.ArgumentList.Add(arg);
                process.Start();
                if (!ServeJob.AssignProcessToJobObject(job,process.Handle)) throw new IOException();
                process.StandardInput.Close();
                process.BeginOutputReadLine();
                process.BeginErrorReadLine();
                listeners.Add(server);children.Add(process);
            }
            for (int i=0;i<20;i++)
            {
                await Task.Delay(150,stop.Token).ConfigureAwait(false);
                if (process.HasExited) throw new IOException();
                if ((await Config().ConfigureAwait(false)).Owns(port,name,target)) return (server,target);
            }
            throw new TimeoutException();
        }
        catch
        {
            server.Stop();
            try {if (!process.HasExited) process.Kill();} catch { }
            process.Dispose();
            throw;
        }
    }
    private async Task Accept(TcpListener server,bool redirect,Func<Wire,string,Task> receive)
    {
        try
        {
            while (Ready)
            {
                var client=await server.AcceptTcpClientAsync(stop.Token).ConfigureAwait(false);
                if (client.Client.RemoteEndPoint is not IPEndPoint ep || !ep.Address.Equals(IPAddress.Loopback) ||
                    !gate.Wait(0)) {client.Dispose();continue;}
                _=Task.Run(async () =>
                {
                    try
                    {
                        using var wire=new Wire(client);
                        if (!Ready) return;
                        var ip=await wire.ServeOpening(name,redirect?null:prefix,addresses).ConfigureAwait(false);
                        if (!redirect && ip!=null && Ready) await receive(wire,ip).ConfigureAwait(false);
                    }
                    catch {client.Dispose();}
                    finally {gate.Release();}
                });
            }
        }
        catch {Stop();}
    }
    internal void Start(Action changed,Func<Wire,string,Task> receive)
    {
        _=Task.Run(async ()=>
        {
            try
            {
                var entry=await Launch("443").ConfigureAwait(false);
                lock(sync) https=true;
                _=Accept(entry.Server,false,receive);
                changed();
                string? shortTarget=null;
                try
                {
                    var link=await Launch("80").ConfigureAwait(false);
                    shortTarget=link.Target;
                    lock(sync) shortUrl=true;
                    _=Accept(link.Server,true,receive);
                    changed();
                }
                catch when (!stop.IsCancellationRequested) { }
                while (Ready)
                {
                    await Task.Delay(12000,stop.Token).ConfigureAwait(false);
                    var state=await Config().ConfigureAwait(false);
                    if (!state.Owns("443",name,entry.Target) ||
                        (shortTarget!=null && !state.Owns("80",name,shortTarget))) return;
                }
            }
            catch { }
            finally
            {
                Stop();
                lock(sync) failedAt=Environment.TickCount64;
                changed();
            }
        });
    }
}
