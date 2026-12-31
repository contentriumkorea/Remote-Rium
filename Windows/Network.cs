using System;
using System.Threading;
using System.Threading.Tasks;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Text;
using System.Text.Json;

namespace RemoteRium;

internal enum Check { Pending, Ready, Denied, Busy, Missing, Unreachable }
// For display and scheduling only. A real connection always re-reads Tailscale status.
internal sealed class PeerChecks
{
    private readonly Dictionary<string, (Check Result, long At)> entries = new();
    internal void Record(string id, Check result, long? at = null) => entries[id] = (result, at ?? Environment.TickCount64);
    internal Check Status(string id, long? now = null)
    {
        if (!entries.TryGetValue(id, out var item)) return Check.Pending;
        long elapsed = (now ?? Environment.TickCount64) - item.At;
        return elapsed is >= 0 and < 30_000 ? item.Result : Check.Pending;
    }
    internal Machine[] Refresh(Inventory current, Inventory? previous)
    {
        if (!current.Running || current.Self is not Machine me || !me.Accessible) { entries.Clear(); return []; }
        var targets = current.Peers.Where(p => me.Route(p) != null).ToArray();
        if (previous is { Running: true } && me.Matches(previous.Self))
        {
            var prior = previous.Peers.ToDictionary(p => p.Id);
            var retain = targets.Where(p => prior.TryGetValue(p.Id, out var old) && p.Matches(old) &&
                p.Os == old.Os && old.CanOpen).Select(p => p.Id).ToHashSet();
            foreach (var id in entries.Keys.Where(id => !retain.Contains(id)).ToArray()) entries.Remove(id);
        }
        else entries.Clear();
        // The oldest check goes first even if its label has already expired.
        return targets.OrderBy(p => entries.TryGetValue(p.Id, out var item) ? item.At : -1L).ToArray();
    }
}
internal static class Network
{
    internal static async Task<Inventory> Status(CancellationToken token) =>
        Inventory.Parse(await Cli(token, "status", "--json").ConfigureAwait(false));
    internal static bool Identity(Machine p, string ip, string json)
    {
        if (!p.Accessible || !p.Addresses.Contains(ip) || Core.Address(ip) != ip) return false;
        using var doc = JsonDocument.Parse(json);
        var n = doc.RootElement.Item("Node");
        if (n.Text("StableID") != p.Id || n.IdNumber("User") != p.User || n.Flag("Expired") ||
            n.Item("Addresses") is not { ValueKind: JsonValueKind.Array } rows) return false;
        foreach (var row in rows.EnumerateArray())
        {
            if (row.ValueKind != JsonValueKind.String) continue;
            var parts = (row.GetString() ?? "").Split('/');
            if (parts.Length == 2 && parts[1] == (ip.Contains(':') ? "128" : "32") && Core.Address(parts[0]) == ip) return true;
        }
        return false;
    }
    internal static async Task<bool> Verify(Machine p, string address, CancellationToken token)
    {
        if (Core.Address(address) != address || address == "") return false;
        try { return Identity(p, address, await Cli(token, "whois", "--json", address).ConfigureAwait(false)); }
        catch { return false; }
    }
    internal static async Task<string> Cli(CancellationToken token, params string[] args)
    {
        string path = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "Tailscale", "tailscale.exe");
        if (!File.Exists(path)) throw new FileNotFoundException("Tailscale을 기본 경로에 설치해 주세요.");
        using var deadline = CancellationTokenSource.CreateLinkedTokenSource(token);
        deadline.CancelAfter(TimeSpan.FromSeconds(6));
        using var p = new Process
        {
            StartInfo = new ProcessStartInfo(path)
            {
                UseShellExecute = false,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                StandardOutputEncoding = Encoding.UTF8,
                CreateNoWindow = true
            }
        };
        foreach (var arg in args) p.StartInfo.ArgumentList.Add(arg);
        p.Start();
        try
        {
            var stderr = p.StandardError.BaseStream.CopyToAsync(Stream.Null, deadline.Token);
            using var body = new MemoryStream();
            byte[] block = new byte[65536];
            while (true)
            {
                int len = await p.StandardOutput.BaseStream.ReadAsync(block, deadline.Token).ConfigureAwait(false);
                if (len == 0) break;
                if (body.Length + len > 32 * 1024 * 1024) throw new InvalidDataException();
                body.Write(block, 0, len);
            }
            await p.WaitForExitAsync(deadline.Token).ConfigureAwait(false);
            await stderr.ConfigureAwait(false);
            if (p.ExitCode != 0) throw new InvalidOperationException();
            return Encoding.UTF8.GetString(body.GetBuffer(), 0, (int)body.Length).TrimStart('\uFEFF');
        }
        finally
        {
            if (!p.HasExited) { try { p.Kill(); } catch (InvalidOperationException) { } }
        }
    }

    internal static async Task<Check> Probe(Machine me, Machine peer, CancellationToken token)
    {
        try { return (await Wire.Dial(me, peer, true, token).ConfigureAwait(false)).result; }
        catch { return Check.Unreachable; }
    }
    internal static string Label(this Check result) => result switch
    {
        Check.Ready => "연결 가능",
        Check.Denied => "연결 확인",
        Check.Busy => "사용 중",
        Check.Missing => "준비 필요",
        Check.Unreachable => "응답 없음",
        _ => "온라인"
    };
    internal static string Reason(this Check result) => result switch
    {
        Check.Denied => "양쪽의 Tailscale 연결과 Remote Rium 버전을 확인하세요.",
        Check.Busy => "다른 연결이 진행 중입니다. 종료 후 다시 시도하세요.",
        Check.Missing => "상대 컴퓨터의 화면 및 입력 권한과 Remote Rium 버전을 확인하세요.",
        _ => "상대 컴퓨터에서 Remote Rium이 접속 대기 중인지 확인하세요. Tailscale과 방화벽에서 TCP 47831로 연결할 수 있어야 합니다."
    };
}
