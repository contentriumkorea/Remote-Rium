using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Windows.Forms;
using Microsoft.Win32;

namespace RemoteRium;

internal sealed partial class Client
{
    private readonly HostService host = new(sound => new WindowsDesktop(sound));
    private Access access = Access.Disabled;
    private NotifyIcon? sharing;
    private bool asleep, screenLocked;
    private ViewerLink? link;
    private bool viewerStarted;
    private void SetupHosting()
    {
        try
        {
            var saved = JsonSerializer.Deserialize<Access>(File.ReadAllText(Path.Combine(AppDir, "access-v2.json")));
            if (saved?.Guests != null && !string.IsNullOrEmpty(saved.Owner)) access = saved;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or JsonException) { }
        host.Changed = () => OnForm(ShowSharing);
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
        DropNotice();
    }
    private void DropNotice()
    {
        if (sharing == null) return;
        sharing.Visible = false;
        sharing.ContextMenuStrip?.Dispose();
        sharing.Dispose(); sharing = null;
    }
    private bool hadViewer;
    private void ShowSharing()
    {
        string name = host.Viewer;
        bool active = name.Length > 0;
        if (sharing == null)
        {
            var menu = new ContextMenuStrip();
            void OpenWindow()
            {
                Show();
                if (WindowState == FormWindowState.Minimized) WindowState = FormWindowState.Normal;
                Activate();
            }
            menu.Items.Add("창 열기", null, (_, _) => OpenWindow());
            menu.Items.Add("원격 접속 차단", null, (_, _) => SetAccess(Access.Disabled));
            menu.Items.Add("완전히 종료", null, (_, _) => { if (session != null) Finish(""); Close(); });
            sharing = new NotifyIcon { Icon = Icon, Text = "Remote Rium", Visible = true, ContextMenuStrip = menu };
            sharing.DoubleClick += (_, _) => OpenWindow();
        }
        sharing.Text = active ? "Remote Rium · 원격 접속 중" : "Remote Rium";
        if (session == null) Text = active ? "Remote Rium   ·   " + name + " 원격 접속 중" : "Remote Rium";
        if (active && !hadViewer)
            sharing.ShowBalloonTip(4000, "Remote Rium", name + "에서 이 컴퓨터에 접속했습니다.", ToolTipIcon.Info);
        hadViewer = active;
        Render();
    }
    private void SetAccess(Access value)
    {
        // Write atomically. A failed save cannot silently enable access.
        bool disabling = value.Owner == "";
        if (disabling) { access = Access.Disabled; host.Stop(); }
        try
        {
            Directory.CreateDirectory(AppDir);
            var path = Path.Combine(AppDir, "access-v2.json");
            if (disabling) File.Delete(path);
            else
            {
                var tmp = path + "." + Guid.NewGuid().ToString("N");
                File.WriteAllText(tmp, JsonSerializer.Serialize(value));
                File.Move(tmp, path, true);
            }
            access = value;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException)
        {
            error = "접속 허용 설정을 저장하지 못했습니다. 다시 열기 전에 저장 권한을 확인하세요.";
        }
        Reconcile(); Render();
    }
    private void HandleAccess(JsonElement e)
    {
        var op = e.Text("op");
        if (op == "host" && !e.Flag("value")) { SetAccess(Access.Disabled); return; }
        if (inventory?.Self is not Machine me || host.Viewer != "" || opening != "") return;
        if (op == "host" && e.Text("id") == me.Id && me.Accessible)
            SetAccess(access.Enabled(me) ? access : new Access(me.Account, []));
        if (op == "sound" && access.Enabled(me) && e.Text("id") == me.Id) SetAccess(access with { Sound = e.Flag("value") });
        if (op == "grant" && access.Enabled(me) && inventory.Incoming.FirstOrDefault(p => p.Id == e.Text("id")) is Machine other &&
            e.Text("account") == other.Account)
        {
            var updated = new HashSet<string>(access.Guests);
            if (e.Flag("value")) updated.Add(other.Account); else updated.Remove(other.Account);
            SetAccess(access with { Guests = updated });
        }
    }
    private void Reconcile() =>
        host.Reconcile(inventory, access, !installing && !asleep && !screenLocked && !Done && session == null && opening == "");
    private object ShareModel()
    {
        var me = inventory?.Self;
        bool enabled = access.Enabled(me);
        return new
        {
            enabled,
            sound = enabled && access.Sound,
            possible = me?.Accessible == true,
            ready = host.Running,
            viewer = host.Viewer,
            screen = true,
            control = true,
            others = inventory?.Incoming.Where(p => p.User != me?.User || p.InboundOnly || p.Tagged || me?.Tagged == true).Select(p =>
                new { id = p.Id, name = p.Name, address = p.Address, account = p.Account, @checked = enabled && access.Guests.Contains(p.Account), online = p.Online }).ToArray() ?? []
        };
    }
}
