using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading;
using System.Text.Json;
using System.Windows.Forms;
using Microsoft.Win32;

namespace RemoteRium;

internal sealed partial class Client
{
    private readonly HostService host;
    private Access access = Access.Disabled;
    private NotifyIcon? sharing;
    private bool asleep, screenLocked;
    private ViewerLink? link;
    private bool viewerStarted;
    private void SetupHosting()
    {
        try
        {
            var path = Path.Combine(AppDir, "access-v3.json");
            if (Installation.Installed && File.Exists(path))
                access = JsonSerializer.Deserialize<Access>(File.ReadAllText(path)) ?? Access.Disabled;
            else if (InstallPreferences.Selection(Environment.GetCommandLineArgs(), Installation.Installed,
                         Installation.HasAccessSettings) is { } initial)
            {
                SetAccess(initial.InitialAccess);
                if (initial.Login)
                {
                    try { Installation.SetLogin(true); }
                    catch { setupError = "로그인 시 자동 실행을 등록하지 못했습니다. 설정 → 일반에서 다시 시도하세요."; }
                }
            }
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or JsonException) { }
        host.Changed = () => OnForm(() => { ShowSharing(); Render(); });
        SetupTray();
        ShowSharing();
        SystemEvents.SessionSwitch += SessionChanged;
        SystemEvents.PowerModeChanged += PowerChanged;
    }
    private void OnForm(Action action)
    {
        if (Done || !IsHandleCreated) return;
        try { BeginInvoke(new Action(() => { if (!Done) action(); })); }
        catch (InvalidOperationException) { }
    }
    private void SessionChanged(object sender, SessionSwitchEventArgs e)
    {
        if (e.Reason is SessionSwitchReason.SessionLock or SessionSwitchReason.ConsoleDisconnect or
            SessionSwitchReason.RemoteDisconnect or SessionSwitchReason.SessionLogoff)
            OnForm(() => { screenLocked = true; PauseSharing(); });
        else if (e.Reason is SessionSwitchReason.SessionUnlock or SessionSwitchReason.ConsoleConnect or SessionSwitchReason.RemoteConnect)
            OnForm(() => { screenLocked = false; _ = RefreshList(); });
    }
    private void PowerChanged(object sender, PowerModeChangedEventArgs e)
    {
        if (e.Mode == PowerModes.Suspend) OnForm(() => { asleep = true; PauseSharing(); });
        if (e.Mode == PowerModes.Resume) OnForm(() => { asleep = false; _ = RefreshList(); });
    }
    private void PauseSharing()
    {
        host.Stop();
        Detach();
        if (peer != null) Finish("이 컴퓨터의 세션이 잠겨 연결을 종료했습니다.");
    }
    private void StopHosting()
    {
        SystemEvents.SessionSwitch -= SessionChanged;
        SystemEvents.PowerModeChanged -= PowerChanged;
        host.Changed = null;
        host.StopAndDrain();
        link?.Dispose();
        wakeRegistration?.Unregister(null);
        wake?.Dispose();
        DropNotice();
    }
    private void DropNotice()
    {
        if (sharing == null) return;
        sharing.Visible = false;
        sharing.ContextMenuStrip?.Dispose();
        sharing.Dispose(); sharing = null;
    }
    private bool hadViewer, quitRequested;
    private ToolStripMenuItem? shareStatus, pauseItem, quickConnect;
    private EventWaitHandle? wake;
    private RegisteredWaitHandle? wakeRegistration;
    private readonly Dictionary<string, string> aliases = new();
    private readonly HashSet<string> pinnedDevices = new(StringComparer.Ordinal);
    private bool IsFavorite(Machine peer) => inventory?.Self is Machine me && !peer.Local &&
        pinnedDevices.Contains(me.Account + "/" + peer.Account);
    private string? Alias(Machine machine) => inventory?.Self is Machine me && !machine.Local
        ? aliases.GetValueOrDefault(me.Account + "/" + machine.Account) : null;
    private string DisplayNameFor(Machine machine) => Alias(machine) ?? machine.Name;
    private void RenamePeer(JsonElement e)
    {
        if (inventory?.Self is not Machine me || inventory.Peers.FirstOrDefault(p => p.Id == e.Text("id")) is not Machine device ||
            (e.Item("localID").ValueKind == JsonValueKind.String && e.Text("localID") != me.Id) ||
            e.Item("value").ValueKind != JsonValueKind.String || e.Text("value").Length > 512) return;
        string alias = Inventory.Clean(e.Text("value"));
        string key = me.Account + "/" + device.Account;
        bool pin = e.Item("pinned").ValueKind is JsonValueKind.True or JsonValueKind.False ? e.Flag("pinned") : pinnedDevices.Contains(key);
        if ((alias != "" && aliases.Count >= 1024 && !aliases.ContainsKey(key)) ||
            (pin && pinnedDevices.Count >= 1024 && !pinnedDevices.Contains(key)))
        { error = "저장할 수 있는 기기 수를 초과했습니다."; Render(); return; }
        if (alias == "") aliases.Remove(key);
        else aliases[key] = string.Concat(alias.EnumerateRunes().Take(48));
        if (pin) pinnedDevices.Add(key); else pinnedDevices.Remove(key);
        SavePreferences();
        Render();
    }
    private void OpenWindow()
    {
        if (Done) return;
        Show();
        if (WindowState == FormWindowState.Minimized) WindowState = FormWindowState.Normal;
        Activate();
        if (session == null && !busy && opening == "" && !installing) _ = RefreshList();
    }
    private void SetupTray()
    {
        var menu = new ContextMenuStrip();
        shareStatus = new ToolStripMenuItem("Tailscale 연결 대기") { Enabled = false };
        menu.Items.Add(shareStatus);
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("Remote Rium 열기", null, (_, _) => OpenWindow());
        var scale = new ToolStripMenuItem("원격 화면 배율") { Visible = false };
        string[] labels = ["창에 맞춤", "1.5배", "2배", "원본 크기"];
        for (int index = 0; index < labels.Length; index++)
        {
            int level = index;
            scale.DropDownItems.Add(labels[index], null, (_, _) => SetViewScale(level));
        }
        menu.Items.Add(scale);
        quickConnect = new ToolStripMenuItem("컴퓨터에 연결");
        menu.Items.Add(quickConnect);
        pauseItem = new ToolStripMenuItem("수신 일시 중지", null, (_, _) =>
        {
            if (access.Enabled(inventory?.Self) || access.WaitingForNetwork(inventory?.Self) || host.Viewer != "")
                SetAccess(access with { Paused = true, Pending = false });
            else if (inventory?.Self is Machine me && me.Accessible && session == null && opening == "")
            {
                if (access.Owner == me.Account) SetAccess(access with { Paused = false });
                else { OpenWindow(); if (loaded) _ = home.ExecuteScriptAsync("showSharing()"); }
            }
        });
        menu.Items.Add(pauseItem);
        menu.Items.Add("설정…", null, (_, _) =>
        {
            OpenWindow();
            if (loaded && session == null) _ = home.ExecuteScriptAsync("showPreferences()");
        });
        var updates = menu.Items.Add("업데이트 확인…", null, (_, _) =>
        {
            if (!loaded || Done || installing || showSetup || session != null || opening != "" || screenLocked || asleep) return;
            OpenWindow();
            _ = home.ExecuteScriptAsync("homeShortcut('updates')");
        });
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("Remote Rium 종료", null, (_, _) =>
        {
            if (installing) return;
            quitRequested = true;
            if (session != null) Finish("");
            Close();
        });
        menu.Opening += (_, _) =>
        {
            string name = host.Viewer;
            bool receiving = access.Enabled(inventory?.Self) || access.WaitingForNetwork(inventory?.Self) || name != "";
            shareStatus.Text = (name != "" ? name + " 접속 중" : TrayState()).Replace("&", "&&");
            scale.Visible = peer != null && session != null;
            scale.Enabled = CanScale;
            for (int i = 0; i < scale.DropDownItems.Count; i++)
                if (scale.DropDownItems[i] is ToolStripMenuItem option) option.Checked = viewScale == i;
            updates.Enabled = loaded && !installing && !showSetup && session == null && opening == "" && !screenLocked && !asleep;
            updates.Text = updateReady ? "새 버전 준비 완료…" : "업데이트 확인…";
            pauseItem.Text = receiving ? "수신 일시 중지" : "수신 시작";
            pauseItem.Enabled = !installing && (receiving || (inventory?.Self?.Accessible == true && session == null && opening == ""));
            while (quickConnect.DropDownItems.Count > 0)
            {
                var previous = quickConnect.DropDownItems[0];
                quickConnect.DropDownItems.RemoveAt(0);
                previous.Dispose();
            }
            if (session == null && name == "" && opening == "" && !installing && inventory?.Self is Machine self)
            {
                foreach (var item in inventory.Peers.Where(p => self.Route(p) != null).OrderByDescending(IsFavorite).Take(10))
                {
                    var text = ((IsFavorite(item) ? "★ " : "") + DisplayNameFor(item) + "   " + item.Address).Replace("&", "&&");
                    quickConnect.DropDownItems.Add(text, null, async (_, _) => { OpenWindow(); await Open(item.Id); });
                }
            }
            quickConnect.Visible = quickConnect.DropDownItems.Count > 0;
        };
        sharing = new NotifyIcon { Icon = Icon ?? System.Drawing.SystemIcons.Application, Text = "Remote Rium", Visible = true, ContextMenuStrip = menu };
        sharing.MouseClick += (_, e) => { if (e.Button == MouseButtons.Left) OpenWindow(); };
        if (Installation.Installed)
        {
            wake = new EventWaitHandle(false, EventResetMode.AutoReset, Installation.ReopenName);
            wakeRegistration = ThreadPool.RegisterWaitForSingleObject(wake, (_, _) => OnForm(OpenWindow), null, Timeout.Infinite, false);
        }
    }
    private string TrayState() => host.Viewer != "" ? "원격 접속 중" : inventory?.Running != true ? "Tailscale 연결 대기"
        : session != null || opening != "" ? "원격 화면 사용 중" : host.Running ? "접속 대기 중"
        : access.Enabled(inventory.Self) ? "연결 확인 중" : "수신 일시 중지";
    private void ShowSharing()
    {
        string name = host.Viewer;
        bool active = name.Length > 0;
        if (sharing != null) sharing.Text = "Remote Rium · " + TrayState();
        if (session == null) Text = active ? "Remote Rium   ·   " + name + " 접속 중" : "Remote Rium";
        if (active && !hadViewer)
            sharing?.ShowBalloonTip(4000, "Remote Rium", name + "에서 이 컴퓨터에 접속했습니다.", ToolTipIcon.Info);
        hadViewer = active;
    }
    private void SetAccess(Access value)
    {
        if (!Installation.Installed)
        {
            access = value;
            Reconcile();
            Render();
            return;
        }
        if (value.Paused || value.Owner == "") { access = Access.Disabled; host.Stop(); }
        try
        {
            Directory.CreateDirectory(AppDir);
            var path = Path.Combine(AppDir, "access-v3.json");
            var tmp = path + "." + Guid.NewGuid().ToString("N");
            File.WriteAllText(tmp, JsonSerializer.Serialize(value));
            File.Move(tmp, path, true);
            access = value;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException)
        {
            error = "수신 설정을 저장하지 못했습니다. 앱을 다시 열기 전에 폴더의 쓰기 권한을 확인하세요.";
        }
        Reconcile(); Render();
    }
    private void HandleAccess(JsonElement e)
    {
        var op = e.Text("op");
        if (!ContainsFocus) return;
        if (op == "host" && !e.Flag("value")) { SetAccess(access with { Paused = true, Pending = false }); return; }
        if (inventory?.Self is not Machine me || host.Viewer != "" || opening != "") return;
        if (op == "mobileHTTPS" && access.Enabled(me) && e.Text("id") == me.Id &&
            e.Item("value").ValueKind is JsonValueKind.True or JsonValueKind.False &&
            (!e.Flag("value") || inventory.HttpsName.Length > 0))
            SetAccess(access with { MobileHTTPS = e.Flag("value") });
        if (op == "host" && e.Text("id") == me.Id && me.Accessible)
            SetAccess(access.Owner == me.Account ? access with { Paused = false } : new Access(me.Account));
    }
    private void Reconcile()
    {
        host.Reconcile(inventory, access, !installing && !asleep && !screenLocked && !Done && session == null && opening == "");
        ShowSharing();
    }
    private object ShareModel()
    {
        var me = inventory?.Self;
        bool enabled = access.Enabled(me);
        return new { enabled, pending = access.WaitingForNetwork(me), paused = access.Paused && me?.Account == access.Owner, possible = me?.Accessible == true,
            ready = host.Running, viewer = host.Viewer, mobileAddress = host.MobileAddress(me),
            mobileLink = host.WebLink(me), webStatus = host.WebStatus,
            httpsEnabled = enabled && access.MobileHTTPS, httpsAvailable = inventory?.HttpsName.Length > 0,
            screen = true, control = true };
    }
}
