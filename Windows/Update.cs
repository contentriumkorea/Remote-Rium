using System;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;

namespace RemoteRium;

internal sealed class EarlierReleaseException : IOException { }

internal sealed record WinRelease(string Version, int Size, string Hash)
{
    private static readonly string[] Channel = Core.UpdateChannel.Split('\n', StringSplitOptions.RemoveEmptyEntries);
    private static string Origin => $"https://github.com/{Channel[0]}/releases/";
    // Refresh only the shared manifest redirect. Keep binary downloads tied to a signed version.
    internal static string Manifest(long seconds) => Origin + "latest/download/RemoteRium-Update.json?check=" +
        seconds.ToString(System.Globalization.CultureInfo.InvariantCulture);
    internal static string Latest => Manifest(DateTimeOffset.UtcNow.ToUnixTimeSeconds());
    internal string Asset => Origin + $"download/v{Version}/RemoteRium-Windows-x64.exe";

    internal static WinRelease? Verify(byte[] data, string current) =>
        Verify(data, current, Convert.FromBase64String(Channel[1]));

    // Private test keys are ephemeral. Shipping callers always use the key compiled into Rust.
    internal static WinRelease? Verify(byte[] data, string current, byte[] der)
    {
        if (data.Length is 0 or > 4096) throw new InvalidDataException();
        using var json = JsonDocument.Parse(data);
        var payload = json.RootElement.GetProperty("payload").GetBytesFromBase64();
        var sig = json.RootElement.GetProperty("signature").GetBytesFromBase64();
        using var key = ECDsa.Create();
        key.ImportSubjectPublicKeyInfo(der, out int count);
        if (count != der.Length || !key.VerifyData(payload, sig, HashAlgorithmName.SHA256, DSASignatureFormat.Rfc3279DerSequence))
            throw new CryptographicException();
        byte[] version = Encoding.UTF8.GetBytes(current);
        uint result = Core.rr_update_decide(payload, (uint)payload.Length, version, (uint)version.Length);
        if (result == 1) return null;
        if (result == 3) throw new EarlierReleaseException();
        if (result != 2) throw new InvalidDataException();
        var lines = Encoding.ASCII.GetString(payload).Split('\n');
        return new(lines[2], int.Parse(lines[5], System.Globalization.CultureInfo.InvariantCulture), lines[6]);
    }
    internal void Authenticate(Stream file)
    {
        if (file.Position != 0 || file.Length != Size ||
            !string.Equals(Convert.ToHexStringLower(SHA256.HashData(file)), Hash, StringComparison.Ordinal))
            throw new InvalidDataException();
    }
    internal static bool Trusted(Uri uri)
    {
        if (!uri.IsAbsoluteUri || uri.Scheme != Uri.UriSchemeHttps || !uri.IsDefaultPort ||
            uri.UserInfo.Length != 0 || uri.Fragment.Length != 0) return false;
        return uri.Host switch
        {
            "github.com" => uri.AbsolutePath.StartsWith("/" + Channel[0] + "/releases/", StringComparison.Ordinal),
            "objects.githubusercontent.com" or "release-assets.githubusercontent.com" => true,
            _ => false
        };
    }
    internal static async Task<byte[]> Download(string address, int limit, CancellationToken token,
        IProgress<int>? progress = null)
    {
        token.ThrowIfCancellationRequested();
        if (limit is <= 0 or > 268435456) throw new InvalidDataException();
        using var lifetime = CancellationTokenSource.CreateLinkedTokenSource(token);
        lifetime.CancelAfter(TimeSpan.FromMinutes(3));
        using var http = new HttpClient(new HttpClientHandler
        {
            AllowAutoRedirect = false, UseCookies = false, UseDefaultCredentials = false
        }) { Timeout = TimeSpan.FromSeconds(30) };
        http.DefaultRequestHeaders.UserAgent.ParseAdd("RemoteRium-Update");
        http.DefaultRequestHeaders.Accept.ParseAdd("application/octet-stream");
        http.DefaultRequestHeaders.CacheControl = new System.Net.Http.Headers.CacheControlHeaderValue
            { NoCache = true, NoStore = true };
        var uri = new Uri(address);
        for (int i = 0; i < 6 && Trusted(uri); ++i)
        {
            using var response = await http.GetAsync(uri, HttpCompletionOption.ResponseHeadersRead, lifetime.Token).ConfigureAwait(false);
            if (response.StatusCode is HttpStatusCode.MovedPermanently or HttpStatusCode.Redirect or HttpStatusCode.SeeOther
                or HttpStatusCode.TemporaryRedirect or HttpStatusCode.PermanentRedirect)
            {
                var next = response.Headers.Location ?? throw new InvalidDataException();
                uri = new Uri(uri, next);
                continue;
            }
            if (response.StatusCode != HttpStatusCode.OK) throw new HttpRequestException();
            if (response.Content.Headers.ContentLength > limit) throw new InvalidDataException();
            using var stream = await response.Content.ReadAsStreamAsync(lifetime.Token).ConfigureAwait(false);
            using var data = new MemoryStream(Math.Min(limit, 1024 * 1024));
            var buffer = new byte[65536];
            uint shown = 0;
            for (;;)
            {
                int got = await stream.ReadAsync(buffer, lifetime.Token).ConfigureAwait(false);
                if (got == 0)
                {
                    token.ThrowIfCancellationRequested();
                    if (progress != null && data.Length != limit) throw new EndOfStreamException();
                    return data.ToArray();
                }
                if (data.Length + got > limit) throw new InvalidDataException();
                data.Write(buffer, 0, got);
                if (progress != null)
                {
                    uint step = Core.rr_update_percent((uint)data.Length, (uint)limit);
                    if (step > shown && step <= 100)
                    {
                        shown = step;
                        progress.Report((int)step);
                    }
                }
            }
        }
        throw new InvalidDataException();
    }
}

// File.Replace operates in one directory. The original remains recoverable until validation succeeds.
internal static class Replacement
{
    internal static void Commit(string candidate, string target, string backup, Action<string> validate)
    {
        if (File.Exists(backup) || File.GetAttributes(target).HasFlag(FileAttributes.ReparsePoint) ||
            File.GetAttributes(candidate).HasFlag(FileAttributes.ReparsePoint)) throw new IOException();
        validate(candidate);
        File.Replace(candidate, target, backup);
        try { validate(target); }
        catch { File.Replace(backup, target, null); throw; }
        File.Delete(backup);
    }
}
