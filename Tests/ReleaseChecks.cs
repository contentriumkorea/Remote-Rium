using System;
using System.IO;
using System.Security.Cryptography;

namespace RemoteRium;

internal static class UpdateChecks
{
    private static void Expect(bool test)
    {
        if (!test) throw new InvalidDataException("Wrong update state");
    }
    private static void Reject(string label, Action block)
    {
        try { block(); }
        catch (Exception e) when (e is CryptographicException or InvalidDataException)
        { Console.WriteLine("PASS Windows rejected " + label); return; }
        throw new InvalidDataException("Accepted " + label);
    }
    internal static void Run(string folder)
    {
        byte[] Read(string name) => File.ReadAllBytes(Path.Combine(folder, name));
        var der = Read("test.der");
        var feed = Read("signed.json");
        var file = Read("sample.exe");
        var plan = WinRelease.Verify(feed, "1.2.9", der) ?? throw new InvalidDataException();
        plan.Authenticate(new MemoryStream(file));
        Expect(WinRelease.Verify(feed, "1.2.10", der) == null && plan.Version == "1.2.10" && plan.Size == file.Length);
        Console.WriteLine("PASS Windows .NET verifies the CryptoKit signature and selects the Windows asset");
        Reject("a foreign signing key", () => WinRelease.Verify(feed, "1.0.0"));
        Reject("a signed wrong project", () => WinRelease.Verify(Read("wrong.json"), "1.0.0", der));
        Reject("a modified payload", () => WinRelease.Verify(Read("edited.json"), "1.0.0", der));
        Reject("a rollback", () => WinRelease.Verify(feed, "1.2.11", der));
        Reject("an oversized response", () => WinRelease.Verify(new byte[4097], "1.0.0", der));
        Reject("truncated EXE", () => plan.Authenticate(new MemoryStream(file[..^1])));
        Reject("same-size changed EXE", () => plan.Authenticate(new MemoryStream(new byte[file.Length])));
        foreach (string address in new[] { WinRelease.Latest, plan.Asset, "https://objects.githubusercontent.com/file",
            "https://release-assets.githubusercontent.com/file" }) Expect(WinRelease.Trusted(new Uri(address)));
        foreach (string address in new[] { "http://github.com/test", "https://github.com:444/path", "https://github.com/user/other/releases/x",
            "https://release-assets.githubusercontent.com.example.com/asset", "https://user@objects.githubusercontent.com/file",
            "file:///tmp/x", "https://github.com.evil.invalid/x", "https://github.com/contentriumkorea/Remote-Rium/issues" })
            Expect(!WinRelease.Trusted(new Uri(address)));
        Console.WriteLine("PASS Windows update host, HTTPS, port and repository policy");
        string a = Path.Combine(folder,"next"), b = Path.Combine(folder,"previous"), backup = Path.Combine(folder,"backup");
        File.WriteAllText(a,"new");
        File.WriteAllText(b,"old");
        Reject("post-replacement validation failure", () => Replacement.Commit(a, b, backup, path =>
        {
            if (path == b) throw new InvalidDataException();
        }));
        Expect(File.ReadAllText(b) == "old");
        File.WriteAllText(a,"new");
        Replacement.Commit(a, b, backup, path => Expect(File.ReadAllText(path) == "new"));
        Expect(File.ReadAllText(b) == "new" && !File.Exists(backup));
        Console.WriteLine("PASS .NET replacement and recovery of the prior bytes");
    }
    internal static void VerifyReal(string manifest, string asset)
    {
        byte[] feed = File.ReadAllBytes(manifest);
        var plan = WinRelease.Verify(feed, "0.0.0") ?? throw new InvalidDataException();
        using var file = File.OpenRead(asset);
        plan.Authenticate(file);
        Expect(WinRelease.Verify(feed, plan.Version) == null);
        Console.WriteLine($"PASS Published signed Windows update {plan.Version} and exact file digest");
    }
}
