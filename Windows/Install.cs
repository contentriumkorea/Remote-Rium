using System;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

namespace RemoteRium;

internal static class Installation
{
    internal static string Version => Assembly.GetExecutingAssembly().GetName().Version!.ToString(3);
    internal static string Source => Environment.ProcessPath ?? throw new InvalidOperationException();
    private static string Programs => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs");
    private static string Folder => Path.Combine(Programs, "Remote Rium");
    private static string Target => Path.Combine(Folder, "Remote Rium.exe");
    private static string Pending => Path.Combine(Folder, "Update");
    private static string Next => Path.Combine(Pending, "RemoteRium-Windows-x64.exe");
    private static string Manifest => Path.Combine(Pending, "RemoteRium-Update.json");
    private const string Registration = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\Contentrium.RemoteRium";
    internal const string ReopenName = @"Local\Contentrium.RemoteRium.Reopen";
    private const string MutexName = @"Local\Contentrium.RemoteRium.Installed";
    private static bool Same(string a, string b) =>
        String.Equals(Path.GetFullPath(a), Path.GetFullPath(b), StringComparison.OrdinalIgnoreCase);
    internal static bool Installed => Same(Source, Target);
    internal static Mutex Lock(out bool owner) => new(true, MutexName, out owner);
    private static void Regular(string path)
    {
        if ((File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0) throw new IOException();
    }
    private static void SafeFolder()
    {
        if (Directory.Exists(Programs)) Regular(Programs);
        if (Directory.Exists(Folder)) Regular(Folder);
        if (Directory.Exists(Pending)) Regular(Pending);
    }
    private static string ReadVersion(string path)
    {
        Regular(path);
        var info = FileVersionInfo.GetVersionInfo(path);
        if (info.CompanyName != "Contentrium" || info.ProductName != "Remote Rium") throw new InvalidDataException();
        return new Version(info.FileMajorPart, info.FileMinorPart, info.FileBuildPart).ToString(3);
    }
    private static void Start(string path, params string[] args)
    {
        var info = new ProcessStartInfo(path) { UseShellExecute = false, WorkingDirectory = Path.GetDirectoryName(path)! };
        foreach (string a in args) info.ArgumentList.Add(a);
        using var launched = Process.Start(info) ?? throw new IOException();
    }
    private static byte[] Digest(string path)
    {
        using var file = File.OpenRead(path);
        return SHA256.HashData(file);
    }
    private static void MatchingCopy(string source, string version, Action<string> verify, bool install)
    {
        SafeFolder();
        Directory.CreateDirectory(Folder);
        var tmp = Path.Combine(Folder, Guid.NewGuid().ToString("N") + ".exe");
        try
        {
            File.Copy(source, tmp);
            void Check(string path)
            {
                if (ReadVersion(path) != version) throw new InvalidDataException();
                verify(path);
            }
            Check(tmp);
            if (File.Exists(Target))
            {
                if (System.Version.Parse(ReadVersion(Target)) >= System.Version.Parse(version)) throw new IOException();
                Replacement.Commit(tmp, Target, tmp + ".old", Check);
            }
            else if (install) File.Move(tmp, Target);
            else throw new FileNotFoundException();
        }
        finally { File.Delete(tmp); }
    }
    private static string AccessFile(string version) => Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Contentrium", "Remote Rium", $"access-{version}.json");
    internal static bool HasAccessSettings => File.Exists(AccessFile("v3")) || File.Exists(AccessFile("v2"));
    internal static bool HasExistingSetup => File.Exists(Target) || HasAccessSettings;

    internal static void Install(InstallPreferences selected, bool preserveSettings)
    {
        if (Installed) return;
        bool fresh;
        using (var guard = Lock(out bool own))
        {
            if (!own) throw new IOException();
            SafeFolder();
            fresh = !preserveSettings && !HasExistingSetup;
            var version = Version;
            if (!File.Exists(Target) || System.Version.Parse(ReadVersion(Target)) < System.Version.Parse(version))
            {
                byte[] digest = Digest(Source);
                MatchingCopy(Source, version, path =>
                {
                    if (!CryptographicOperations.FixedTimeEquals(Digest(path), digest)) throw new InvalidDataException();
                }, true);
            }
            else
            {
                // Never launch an unknown existing file merely because its metadata matches.
                if (!CryptographicOperations.FixedTimeEquals(Digest(Target), Digest(Source))) throw new IOException();
            }
            Register(version);
            guard.ReleaseMutex();
        }
        Start(Target, selected.Arguments(fresh));
    }

    // A same-named shortcut belonging to another app is neither ours to remove
    // nor evidence that we start at login. Cache the COM read until the file changes.
    private static DateTime? inspectedLogin;
    private static bool ownedLogin;
    internal static bool LoginItem
    {
        get
        {
            if (!Installed) return false;
            try
            {
                string dir = Environment.GetFolderPath(Environment.SpecialFolder.Startup);
                if (dir.Length == 0) return false;
                string path = Path.Combine(dir, "Remote Rium.lnk");
                if (!File.Exists(path)) { inspectedLogin = null; return false; }
                Regular(path);
                DateTime modified = File.GetLastWriteTimeUtc(path);
                if (inspectedLogin == modified) return ownedLogin;
                object shell = Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell", true)!)!;
                try
                {
                    dynamic link = ((dynamic)shell).CreateShortcut(path);
                    try
                    {
                        string target = link.TargetPath;
                        string args = link.Arguments;
                        ownedLogin = !string.IsNullOrEmpty(target) && Same(target, Target) && args == "--background";
                        inspectedLogin = modified;
                        return ownedLogin;
                    }
                    finally { Marshal.FinalReleaseComObject((object)link); }
                }
                finally { Marshal.FinalReleaseComObject(shell); }
            }
            catch { return false; }
        }
    }
    internal static void SetLogin(bool enabled)
    {
        if (!Installed) return;
        inspectedLogin = null;
        Shortcut(Environment.SpecialFolder.Startup, !enabled);
        if (LoginItem != enabled) throw new IOException();
    }
    private static void Shortcut(Environment.SpecialFolder location, bool remove)
    {
        var dir = Environment.GetFolderPath(location);
        if (dir.Length == 0) return;
        string path = Path.Combine(dir, "Remote Rium.lnk");
        if (remove && !File.Exists(path)) return;
        object shell = Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell", true)!)!;
        try
        {
            dynamic link = ((dynamic)shell).CreateShortcut(path);
            try
            {
                if (File.Exists(path))
                {
                    Regular(path);
                    string destination = link.TargetPath;
                    if (string.IsNullOrEmpty(destination) || !Same(destination, Target)) return;
                    if (remove) { File.Delete(path); return; }
                    if (location != Environment.SpecialFolder.Startup) return;
                    if ((string)link.Arguments == "--background") return;
                    // Only repair a shortcut to our verified installation on the user's request.
                    link.Arguments = "--background";
                    link.Save();
                    return;
                }
                if (remove) return;
                link.TargetPath = Target;
                if (location == Environment.SpecialFolder.Startup) link.Arguments = "--background";
                link.WorkingDirectory = Folder;
                link.IconLocation = Target + ",0";
                link.Description = "Remote Rium";
                link.Save();
            }
            finally { Marshal.FinalReleaseComObject((object)link); }
        }
        finally { Marshal.FinalReleaseComObject(shell); }
    }
    private static void Register(string version)
    {
        using var key = Registry.CurrentUser.CreateSubKey(Registration, true);
        key.SetValue("DisplayName", "Remote Rium");
        key.SetValue("Publisher", "Contentrium");
        key.SetValue("InstallLocation", Folder);
        key.SetValue("DisplayVersion", version);
        key.SetValue("DisplayIcon", "\"" + Target + "\",0");
        key.SetValue("UninstallString", "\"" + Target + "\" --uninstall");
        key.SetValue("URLInfoAbout", "https://github.com/contentriumkorea/Remote-Rium");
        key.SetValue("NoModify", 1, RegistryValueKind.DWord);
        key.SetValue("NoRepair", 1, RegistryValueKind.DWord);
        key.SetValue("EstimatedSize", (int)(new FileInfo(Target).Length / 1024), RegistryValueKind.DWord);
        Shortcut(Environment.SpecialFolder.DesktopDirectory, false);
        Shortcut(Environment.SpecialFolder.Programs, false);
    }
    internal static int Remove()
    {
        if (!Installed) return 1;
        using var guard = Lock(out bool own);
        if (!own) throw new IOException();
        if (MessageBox.Show("Remote Rium과 바로가기, 로그인 항목과 수신 설정을 제거할까요?\n입력 설정과 문서는 보존됩니다.",
            "Remote Rium 제거", MessageBoxButtons.OKCancel, MessageBoxIcon.Question, MessageBoxDefaultButton.Button2) != DialogResult.OK) return 0;
        SafeFolder();
        Regular(Target);
        ClearStage();
        Shortcut(Environment.SpecialFolder.DesktopDirectory, true);
        Shortcut(Environment.SpecialFolder.Programs, true);
        Shortcut(Environment.SpecialFolder.Startup, true);
        File.Delete(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "Contentrium", "Remote Rium", "access-v3.json"));
        File.Delete(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "Contentrium", "Remote Rium", "access-v2.json"));
        // The command is constant except for a locally generated GUID. No filename supplied by the caller or the network is used.
        string retired = "removed-" + Guid.NewGuid().ToString("N") + ".exe";
        string moved = Path.Combine(Folder, retired);
        File.Move(Target, moved);
        try
        {
            var clean = new ProcessStartInfo(Path.Combine(Environment.SystemDirectory, "cmd.exe"))
            {
                UseShellExecute = false, WorkingDirectory = Programs, CreateNoWindow = true,
                Arguments = "/d /v:off /c for /L %i in (1,1,12) do @if exist \"Remote Rium\\" + retired +
                    "\" (\"%SystemRoot%\\System32\\ping.exe\" -n 2 127.0.0.1 >nul & del /q \"Remote Rium\\" + retired +
                    "\" 2>nul & rd \"Remote Rium\" 2>nul)"
            };
            using var child = Process.Start(clean) ?? throw new IOException();
        }
        catch { File.Move(moved, Target); throw; }
        Registry.CurrentUser.DeleteSubKey(Registration, false);
        return 0;
    }

    internal static void ClearStage()
    {
        try
        {
            SafeFolder();
            File.Delete(Next);
            File.Delete(Manifest);
            if (Directory.Exists(Pending)) Directory.Delete(Pending, false);
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
    }
    internal static void Stage(byte[] manifest, byte[] bytes)
    {
        if (!Installed) throw new IOException();
        var plan = WinRelease.Verify(manifest, Version) ?? throw new InvalidDataException();
        plan.Authenticate(new MemoryStream(bytes, false));
        ClearStage();
        try
        {
            SafeFolder();
            Directory.CreateDirectory(Pending);
            using (var f = new FileStream(Next, FileMode.CreateNew)) f.Write(bytes);
            using (var f = new FileStream(Manifest, FileMode.CreateNew)) f.Write(manifest);
            using var check = File.OpenRead(Next);
            plan.Authenticate(check);
            if (ReadVersion(Next) != plan.Version) throw new InvalidDataException();
        }
        catch { ClearStage(); throw; }
    }
    internal static void Apply(bool restart)
    {
        if (!Installed) throw new IOException();
        SafeFolder();
        Regular(Manifest);
        var plan = WinRelease.Verify(File.ReadAllBytes(Manifest), ReadVersion(Target)) ?? throw new InvalidDataException();
        if (plan.Version != ReadVersion(Next)) throw new InvalidDataException();
        // Keep the verified file open without write/delete sharing until Windows has started it.
        using var update = File.OpenRead(Next);
        plan.Authenticate(update);
        Start(Next, "--finish-update", Environment.ProcessId.ToString(CultureInfo.InvariantCulture), restart ? "restart" : "exit");
    }
    internal static int Finish(string[] args)
    {
        if (!Same(Source, Next) || args.Length != 3 || !int.TryParse(args[1], out int pid) || pid <= 0 ||
            args[2] is not ("restart" or "exit")) return 1;
        SafeFolder();
        Regular(Manifest);
        var plan = WinRelease.Verify(File.ReadAllBytes(Manifest), ReadVersion(Target)) ?? throw new InvalidDataException();
        if (plan.Version != Version) throw new InvalidDataException();
        using var update = File.OpenRead(Next);
        plan.Authenticate(update);
        try
        {
            using var old = Process.GetProcessById(pid);
            if (!old.HasExited && (old.MainModule?.FileName is not string source || !Same(source, Target) ||
                !old.WaitForExit(20000))) return 1;
        }
        catch (ArgumentException) { /* already exited */ }
        using (var guard = Lock(out bool own))
        {
            if (!own) throw new IOException();
            MatchingCopy(Next, Version, path =>
            {
                using var file = File.OpenRead(path);
                plan.Authenticate(file);
            }, false);
            Register(Version);
            guard.ReleaseMutex();
        }
        if (args[2] == "restart") Start(Target);
        return 0;
    }
}
