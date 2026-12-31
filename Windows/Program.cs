using System;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Windows.Forms;
using System.Text;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using System.Collections.Generic;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace RemoteRium;

internal static class Program
{
    [STAThread]
    private static int Main(string[] args)
    {
        if (args.Contains("--check") && !Installation.Installed) return 2;
        if (args.Contains("--check"))
        {
            try
            {
                var inventory = Network.Status(CancellationToken.None).GetAwaiter().GetResult();
                bool valid = inventory.Self is Machine me && Network.Verify(me, me.Address, CancellationToken.None).GetAwaiter().GetResult();
                Console.WriteLine($"Tailscale={inventory.State} verifiedSelf={valid} outbound={inventory.Peers.Count(p => p.CanOpen)} inboundCandidates={inventory.Incoming.Count} sharees={inventory.Sharees} listed={inventory.Peers.Count}");
                return inventory.Running ? 0 : 2;
            }
            catch { return 1; }
        }
        ApplicationConfiguration.Initialize();
        try
        {
            if (args.Length > 0 && args[0] == "--finish-update") return Installation.Finish(args);
            if (args.Length == 1 && args[0] == "--uninstall") return Installation.Remove();
            bool own = true;
            using var guard = Installation.Installed ? Installation.Lock(out own)
                : new Mutex(true, @"Local\Contentrium.RemoteRium.Setup", out own);
            if (!own)
            {
                if (args.Contains("--background")) return 0;
                if (!Installation.Installed) { MessageBox.Show("설치 창이 이미 열려 있습니다.", "Remote Rium"); return 0; }
                if (EventWaitHandle.TryOpenExisting(Installation.ReopenName, out var wake))
                { using (wake) wake.Set(); }
                else MessageBox.Show("작업 표시줄의 Remote Rium 아이콘을 눌러 창을 여세요.", "Remote Rium");
                return 0;
            }
            using var client = new Client();
            if (InstallPreferences.Background(Installation.Installed, args))
                client.RunInTray();
            else Application.Run(client);
            return 0;
        }
        catch
        {
            MessageBox.Show(args.Length > 0 ? "Remote Rium 창을 종료하고 설치 위치를 확인한 후 다시 시도하세요." :
                "Remote Rium을 시작하지 못했습니다. WebView2 런타임과 프로그램 파일을 확인하세요.", "Remote Rium", MessageBoxButtons.OK, MessageBoxIcon.Warning);
            return 1;
        }
    }
}

internal sealed partial class Client : Form
{
    private readonly CancellationTokenSource life = new();
    private readonly System.Windows.Forms.Timer tick = new() { Interval = 500 };
    private CancellationTokenSource? probes;
    private PeerChecks checks = new();
    private readonly Input input = new();
    private Inventory? inventory;
    private WebView2? session;
    private readonly WebView2 home;
    private Machine? peer;
    private bool busy, loaded, closing, ready, locked, lockPointer, extraButtons = true;
    private bool autoCommand, initialCommand;
    private bool rightLang = true, f18Lang = true, capsLang, shiftLang;
    private long last, heartbeat, start;
    private string error = "", tag = "", opening = "";
    private int openGeneration;
    private bool Done => life.IsCancellationRequested || IsDisposed;
    private static readonly string AppDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Contentrium", "Remote Rium");
    private static string FileText(string name, string prefix = "Web.")
    {
        using var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream(prefix + name) ?? throw new FileNotFoundException(name);
        using var reader = new StreamReader(stream, Encoding.UTF8);
        return reader.ReadToEnd();
    }
    private readonly Action startClient;
    private bool initialized;
    // Application.Run(Form) shows the main form before WebView2 has initialized.
    // Use an empty application context so a login never steals focus or flashes a window.
    internal void RunInTray()
    {
        using var context = new ApplicationContext();
        FormClosed += (_, _) => context.ExitThread();
        _ = Handle;
        BeginInvoke(startClient);
        Application.Run(context);
    }
    internal Client()
    {
        host = new(() => new WindowsDesktop(this));
        AutoScaleMode = AutoScaleMode.Dpi;
        Text = "Remote Rium"; BackColor = SystemColors.Window;
        StartPosition = FormStartPosition.CenterScreen;
        Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        ClientSize = new Size(880, 606); MinimumSize = new Size(462, 425);
        try
        {
            using var prefs = JsonDocument.Parse(File.ReadAllText(Path.Combine(AppDir, "preferences.json")));
            automaticUpdates = prefs.RootElement.Item("automaticUpdates").ValueKind != JsonValueKind.False;
            if (prefs.RootElement.Item("aliases") is { ValueKind: JsonValueKind.Object } stored)
                foreach (var item in stored.EnumerateObject().Take(1024))
                    if (item.Value.ValueKind == JsonValueKind.String && item.Value.GetString() is string value && value.Length > 0)
                        aliases[item.Name] = Inventory.Clean(value);
            if (prefs.RootElement.Item("pinnedDevices") is { ValueKind: JsonValueKind.Array } pins)
                foreach (var item in pins.EnumerateArray().Take(1024))
                    if (item.ValueKind == JsonValueKind.String && item.GetString() is { Length: > 0 and <= 600 } key)
                        pinnedDevices.Add(key);
            lockPointer = prefs.RootElement.Flag("lockPointer");
            autoCommand = prefs.RootElement.Flag("autoCommand");
            rightLang = prefs.RootElement.Item("rightLang").ValueKind != JsonValueKind.False;
            f18Lang = prefs.RootElement.Item("f18Lang").ValueKind != JsonValueKind.False;
            capsLang = prefs.RootElement.Flag("capsLang");
            shiftLang = prefs.RootElement.Flag("shiftLang");
            extraButtons = prefs.RootElement.Flag("extraButtons");
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or JsonException) { }
        showSetup = !Installation.Installed;
        Activated += (_, _) => { if (Installation.Installed && loaded && session == null && !Done && !busy && opening == "" && !installing) _ = RefreshList(); };
        var status = new Label { Text = "Remote Rium   ·   Tailscale 확인 중", ForeColor = SystemColors.WindowText, Dock = DockStyle.Fill, TextAlign = ContentAlignment.MiddleCenter, Font = new Font("Segoe UI", 13) };
        Controls.Add(status);
        home = MakeView();
        home.Visible = false;
        Controls.Add(home);
        startClient = async () =>
        {
            if (initialized || Done) return;
            initialized = true;
            try
            {
                if (Installation.Installed)
                {
                    SetupHosting();
                    tick.Tick += (_, _) => Tick();
                    tick.Start();
                    _ = RefreshList();
                }
                else status.Text = "Remote Rium   ·   설치 준비 중";
                _ = home.Handle;
                await Initialize(home);
                if (Done) return;
                home.CoreWebView2.NavigationStarting += (_, e) => e.Cancel = e.Uri != "about:blank";
                home.CoreWebView2.WebMessageReceived += HomeMessage;
                home.CoreWebView2.ProcessFailed += (_, _) => { if (!Done) { loaded = false; status.Text = "목록을 열 수 없습니다. 앱을 다시 실행하세요."; home.Visible = false; } };
                home.NavigateToString(FileText("Home.html"));
            }
            catch
            {
                if (Done) return;
                if (Installation.Installed && sharing == null)
                {
                    // An invisible host must never keep running without a tray.
                    quitRequested = true;
                    Close();
                    return;
                }
                status.Text = "WebView2 런타임을 설치하거나 복구한 후 앱을 다시 실행하세요.";
                var runtime = new Button { Text = "Microsoft WebView2 다운로드 페이지 열기", Dock = DockStyle.Bottom,
                    Height = 48, BackColor = SystemColors.Highlight, ForeColor = SystemColors.HighlightText };
                runtime.Click += (_, _) =>
                {
                    try
                    {
                        System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(
                            "https://developer.microsoft.com/microsoft-edge/webview2/#download") { UseShellExecute = true })?.Dispose();
                    }
                    catch { status.Text = "Microsoft Edge WebView2 Runtime을 설치한 뒤 앱을 다시 여세요."; }
                };
                Controls.Add(runtime);
                status.BringToFront();
                runtime.BringToFront();
            }
        };
        Shown += (_, _) => startClient();
        Deactivate += (_, _) => { initialCommand = false; Detach(); };
        Resize += (_, _) => { if (WindowState == FormWindowState.Minimized) Detach(); };
        FormClosing += (_, e) =>
        {
            if (e.CloseReason == CloseReason.UserClosing && !updaterStarted && !quitRequested && !installing)
            {
                if (session != null) { e.Cancel = true; Finish(""); return; }
                if (sharing != null && Installation.Installed)
                {
                    e.Cancel = true;
                    openGeneration++;
                    opening = "";
                    Detach(); probes?.Cancel(); Hide(); Reconcile();
                    return;
                }
            }
            if (Installation.Installed && e.CloseReason == CloseReason.UserClosing && !updaterStarted && !installing) ApplyOnWindows(false);
            tick.Stop(); Detach(); probes?.Cancel(); life.Cancel(); StopHosting();
        };
        FormClosed += (_, _) => { StopKeyboard(); tick.Dispose(); };
        Disposed += (_, _) => StopKeyboard();
    }
    private static WebView2 MakeView() => new()
    {
        Dock = DockStyle.Fill,
        DefaultBackgroundColor = SystemColors.Window,
        CreationProperties = new CoreWebView2CreationProperties
        {
            UserDataFolder = Path.Combine(AppDir, "WebView2"),
            IsInPrivateModeEnabled = true,
            ProfileName = "RemoteRium"
        }
    };
    private async Task Initialize(WebView2 view)
    {
        await view.EnsureCoreWebView2Async();
        view.AllowExternalDrop = false;
        var web = view.CoreWebView2;
        var cfg = web.Settings;
        cfg.AreBrowserAcceleratorKeysEnabled = false;
        cfg.AreDevToolsEnabled = false; cfg.AreDefaultContextMenusEnabled = false;
        cfg.AreDefaultScriptDialogsEnabled = false; cfg.IsSwipeNavigationEnabled = false;
        cfg.IsStatusBarEnabled = false; cfg.IsGeneralAutofillEnabled = false;
        cfg.IsPasswordAutosaveEnabled = false; cfg.IsZoomControlEnabled = false;
        cfg.IsPinchZoomEnabled = false; cfg.AreHostObjectsAllowed = false;
        web.NewWindowRequested += (_, e) => e.Handled = true;
        web.DownloadStarting += (_, e) => e.Cancel = true;
        web.FrameNavigationStarting += (_, e) => e.Cancel = true;
        web.PermissionRequested += (_, e) =>
        {
            // Only the app's private, local session page may start remote playback.
            if (e.PermissionKind == CoreWebView2PermissionKind.Autoplay)
            {
                e.SavesInProfile = false;
                e.State = !closing && !Done && session == view && peer != null && Allowed(e.Uri)
                    ? CoreWebView2PermissionState.Allow : CoreWebView2PermissionState.Deny;
                return;
            }
            if (e.PermissionKind == CoreWebView2PermissionKind.Camera ||
               e.PermissionKind == CoreWebView2PermissionKind.Microphone ||
               e.PermissionKind == CoreWebView2PermissionKind.Geolocation)
                e.State = CoreWebView2PermissionState.Deny;
        };
    }
    private void HomeMessage(object? sender, CoreWebView2WebMessageReceivedEventArgs args)
    {
        if (Done || session != null || installing || args.Source != "about:blank") return;
        try
        {
            using var doc = JsonDocument.Parse(args.WebMessageAsJson);
            var e = doc.RootElement;
            // A downloaded EXE can install or close. No device list, listener,
            // tray, viewer, settings writes or update checks until the installed app starts.
            if (!Installation.Installed && e.Text("op") is not ("ready" or "installApp" or "cancelInstall")) return;
            string id = e.Text("id");
            switch (e.Text("op"))
            {
                case "ready": loaded = true; home.Visible = true; home.BringToFront(); if (Visible && ContainsFocus) home.Focus(); Render(); break;
                case "refresh": if (opening == "") _ = RefreshList(); break;
                case "sharingHelp":
                    if (Visible && ContainsFocus)
                        System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(
                            "https://tailscale.com/docs/features/sharing") { UseShellExecute = true })?.Dispose();
                    break;
                case "host": case "mobileHTTPS": HandleAccess(e); break;
                case "alias": RenamePeer(e); break;
                case "open": if (opening == "") _ = Open(id); break;
                case "lab": if (opening == "" && host.Viewer == "") _ = StartSession(null); break;
                case "notices":
                    var text = string.Join("\n\n", new[] { "WebView2", "WebView2.ThirdParty", "DotNet", "WindowsDesktop", "DotNet.ThirdParty" }
                        .Select(item => item + "\n" + FileText(item, "Notices.")));
                    _ = home.ExecuteScriptAsync("document.getElementById('licenseText').textContent=" + JsonSerializer.Serialize(text));
                    break;
                case "copyLink":
                    if (Foreground && inventory?.Self is Machine machine && machine.Id == id && machine.Address.Length > 0)
                    {
                        try
                        {
                            Clipboard.SetText(host.WebLink(machine) is { Length: > 0 } secureMobileLink ? secureMobileLink : Wire.MobileLink(host.MobileAddress(machine)));
                            _ = home.ExecuteScriptAsync("linkCopied(true)");
                        }
                        catch (System.Runtime.InteropServices.ExternalException)
                        {
                            _ = home.ExecuteScriptAsync("linkCopied(false)");
                        }
                    }
                    break;
                case "copy":
                    if (inventory?.Self?.Address is { Length: > 0 } url)
                    {
                        Clipboard.SetText(url);
                        _ = home.ExecuteScriptAsync("note('이 컴퓨터의 Tailscale 주소를 복사했습니다.')");
                    }
                    break;
                case "option":
                    if (id == "lockPointer") lockPointer = e.Flag("value");
                    else if (id == "autoCommand") autoCommand = e.Flag("value");
                    else if (id == "rightLang") rightLang = e.Flag("value");
                    else if (id == "f18Lang") f18Lang = e.Flag("value");
                    else if (id == "capsLang") capsLang = e.Flag("value");
                    else if (id == "shiftLang") shiftLang = e.Flag("value");
                    else if (id == "extraButtons") extraButtons = e.Flag("value");
                    else break;
                    SavePreferences();
                    break;
                default: SetupMessage(e); break;
            }
        }
        catch { error = "작업을 마치지 못했습니다. 창을 확인하고 다시 시도하세요."; Render(); }
    }
    private void Render()
    {
        if (!loaded || Done || session != null) return;
        if (!Installation.Installed)
        {
            var installer = new { setup = SetupModel(), devices = Array.Empty<object>(), network = "", heading = "", detail = "" };
            _ = home.ExecuteScriptAsync("render(" + JsonSerializer.Serialize(installer) + ")");
            return;
        }
        var inv = inventory;
        bool running = inv?.Running == true;
        string network = running ? "Tailscale 연결됨" : inv == null && busy ? "Tailscale 확인 중" : "Tailscale 연결 필요";
        string heading = running ? "아직 연결할 컴퓨터가 없습니다" : busy ? "컴퓨터를 찾고 있습니다" : "Tailscale을 먼저 연결하세요";
        string detail = running ? "다른 컴퓨터에서 Tailscale과 Remote Rium을 열면 목록에 나타납니다." :
            busy ? "Tailscale 기기 목록을 확인하고 있습니다." : "Tailscale 앱을 연결하면 목록이 자동으로 갱신됩니다.";
        if (inv is { Running: true, Sharees: > 0 }) detail = $"이 컴퓨터를 공유받은 기기 {inv.Sharees}대는 반대 방향으로 접속할 수 없습니다. 대상 컴퓨터를 이쪽에 공유하거나 같은 Tailscale 네트워크에 연결하세요.";
        object Card(Machine p)
        {
            Check check = checks.Status(p.Id);
            string status = !p.Online ? "오프라인" : !p.Computer ? "온라인 · 원격 미지원" : !p.Accessible ? "주소 확인 필요" : check.Label();
            return new { id = p.Id, name = p.Name, alias = Alias(p) ?? "", pinned = IsFavorite(p), os = p.Os, host = p.HiddenName ? "" : p.Host, hiddenName = p.HiddenName, ips = p.IPs, online = p.Online, computer = p.Computer, open = inv?.Self?.Route(p) != null && host.Viewer == "", ok = !p.InboundOnly && p.Online && check == Check.Ready, inboundOnly = p.InboundOnly, status };
        }
        var model = new
        {
            lockPointer,
            extraButtons,
            autoCommand,
            rightLang, f18Lang, capsLang, shiftLang,
            koreanReady = Korean.Configured(),
            shortcutFallback,
            running,
            loading = busy,
            heading,
            detail,
            network,
            devices = inv?.Peers.Select(Card).ToArray() ?? [],
            opening,
            error,
            setup = SetupModel(), update = UpdateModel(),
            sharing = ShareModel(),
            self = inv?.Self == null ? null : Card(inv.Self)
        };
        _ = home.ExecuteScriptAsync("render(" + JsonSerializer.Serialize(model) + ")");
    }
    private void Tick()
    {
        long now = Environment.TickCount64;
        TickDistribution(now);
        if (session != null)
        {
            if (input.Active && !CanCapture) Detach();
            if ((ready || input.Active) && now - heartbeat > 3000) { ready = false; start = now; Detach(); }
            if (peer == null || closing) return;
            if (!ready && now - start > 55000) { Finish("화면 응답이 없습니다. 대상의 화면 기록 권한과 Tailscale 연결을 확인하세요."); return; }
        }
        if (!busy && opening == "" && now - last > (host.Viewer != "" ? 4000 : session == null ? 10000 : 8000)) _ = RefreshList();
    }
    private async Task RefreshList()
    {
        if (busy || Done) return;
        busy = true; last = Environment.TickCount64; probes?.Cancel(); Render();
        try
        {
            var inv = await Network.Status(life.Token);
            if (Done) return;
            var previous = inventory;
            inventory = inv;
            var targets = checks.Refresh(inv, previous);
            if (access.Pending && inv.Running && inv.Self is Machine self && self.Accessible) SetAccess(new Access(self.Account));
            Reconcile();
            if (previous?.State != inv.State) error = "";
            if (peer != null)
            {
                if (!inv.Running || inv.Self?.Matches(previous?.Self) != true || !inv.Peers.Any(p => p.CanOpen && p.Matches(peer)))
                    Finish("Tailscale 연결 또는 대상 기기 상태가 변경되어 접속을 종료했습니다.");
            }
            else if (session == null)
            {
                if (inv.Running && opening == "" && Visible && WindowState != FormWindowState.Minimized && targets.Length > 0)
                {
                    probes?.Dispose(); probes = CancellationTokenSource.CreateLinkedTokenSource(life.Token);
                    _ = CheckList(inv, targets, probes.Token);
                }
            }
        }
        catch (Exception ex)
        {
            if (Done) return;
            inventory = null;
            checks = new();
            host.Stop(); ShowSharing();
            error = ex is FileNotFoundException ? "Tailscale을 기본 경로에 설치해 주세요." : "Tailscale 상태를 확인하지 못했습니다. 연결 후 새로고침하세요.";
            if (peer != null) Finish(error);
        }
        finally { busy = false; Render(); }
    }
    private async Task CheckList(Inventory inv, Machine[] targets, CancellationToken token)
    {
        if (inv.Self is not Machine me) return;
        async Task<(string Id, Check Result)> Probe(Machine p) => (p.Id, await Network.Probe(me, p, token));
        var pending = new List<Task<(string Id, Check Result)>>();
        int next = 0;
        long lastDraw = Environment.TickCount64 - 120;
        while (!token.IsCancellationRequested)
        {
            while (pending.Count < 6 && next < targets.Length) pending.Add(Probe(targets[next++]));
            if (pending.Count == 0) return;
            var task = await Task.WhenAny(pending);
            pending.Remove(task);
            var item = await task;
            if (token.IsCancellationRequested || Done || session != null || opening != "" || !ReferenceEquals(inv, inventory)) return;
            checks.Record(item.Id, item.Result);
            long now = Environment.TickCount64;
            if (now - lastDraw >= 120 || (pending.Count == 0 && next == targets.Length))
            {
                lastDraw = now;
                Render();
            }
        }
    }
    private async Task Open(string id)
    {
        var candidate = inventory?.Peers.FirstOrDefault(p => p.Id == id && p.CanOpen);
        if (candidate == null || inventory?.Self is not Machine me || me.Route(candidate) == null ||
            opening != "" || session != null || host.Viewer != "") return;
        int generation = ++openGeneration;
        opening = id; error = ""; probes?.Cancel(); Reconcile(); Render();
        try
        {
            var fresh = await Network.Status(life.Token);
            if (Done || generation != openGeneration || opening != id || !Visible) return;
            var current = fresh.Peers.FirstOrDefault(p => p.Matches(candidate) && p.CanOpen);
            if (current == null || !me.Matches(fresh.Self)) { error = "기기 상태가 바뀌었습니다. 목록을 새로고침해 주세요."; return; }
            var (result, wire) = await Wire.Dial(me, current, false, life.Token);
            if (Done || generation != openGeneration || opening != id || !Visible || session != null || screenLocked || asleep || !me.Matches(inventory?.Self) ||
                inventory?.Peers.Any(p => p.Matches(current) && p.CanOpen) != true) { wire?.Dispose(); return; }
            if (wire == null) { checks.Record(id, result); error = DisplayNameFor(current) + " · " + result.Reason(); }
            else { link = new ViewerLink(wire); await StartSession(current); }
        }
        catch { if (generation == openGeneration) error = Check.Unreachable.Reason(); }
        finally { if (!Done && generation == openGeneration) { opening = ""; Reconcile(); Render(); } }
    }
}
