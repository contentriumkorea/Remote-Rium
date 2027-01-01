using System;
using System.Threading.Tasks;
using System.Linq;
using System.Windows.Forms;
using System.Text.Json;
using System.Collections.Generic;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace RemoteRium;

internal sealed partial class Client
{
    private string closeReason = "";
    private readonly ActiveKeyboard keyboard = new();
    private int commandGeneration;
    private int viewScale;
    private bool CanScale => !Done && !closing && !asleep && !screenLocked && ready &&
        peer != null && session?.CoreWebView2 != null;
    private void SetViewScale(int level)
    {
        if (!CanScale || level is < 0 or > 3) return;
        try
        {
            session!.CoreWebView2.PostWebMessageAsJson(JsonSerializer.Serialize(new { viewScale = level }));
        }
        catch (InvalidOperationException) { /* The session was closed while the tray menu was open. */ }
    }
    private bool shortcutFallback, commandMode;
    private System.Drawing.Rectangle? listBounds;
    private int LanguageKeys => (rightLang ? 1 : 0) | (f18Lang ? 2 : 0) | (capsLang ? 4 : 0) | (shiftLang ? 8 : 0);
    private bool CanCapture => input.Active && CanDirectInput;
    private bool CanDirectInput => !Done && !closing && !asleep && !screenLocked && ready &&
        session is { Visible: true } && Foreground && Environment.TickCount64 - heartbeat < 3000;
    private void StopKeyboard()
    {
        commandMode = false;
        ++commandGeneration;
        keyboard.Stop();
    }
    private void EnterCommand(bool caps, bool pointerLocked, bool fromShortcut=false)
    {
        if (commandMode || !CanDirectInput) return;
        if (input.Active)
        {
            // End any held ordinary keys before the new generation. Don't
            // discard the pointer lock acquired by the user's toggle gesture.
            SendEnd();
            input.End();
        }
        StopKeyboard();
        commandMode = true;
        locked = pointerLocked;
        int generation = commandGeneration;
        var first = input.Begin(caps, locked, LanguageKeys, generation);
        bool Allowed() => commandMode && generation == commandGeneration && CanCapture;
        shortcutFallback = !keyboard.Start(Handle, caps, fromShortcut, Allowed, edge =>
        {
            // Return immediately to Windows. Never deliver callbacks queued by an earlier session.
            BeginInvoke((Action)(() =>
            {
                if (generation != commandGeneration) return;
                if (!Allowed() || edge.Exit) { Detach(); return; }
                if (input.ApplyKey(edge) is { } change)
                {
                    if (edge.Code is "Lang1" or "Lang2" && input.ApplyKey(edge with { Down = false }) is { } release)
                        Send([change, release]);
                    else Send([change]);
                }
            }));
        });
        Send([first]);
    }
    private TaskCompletionSource<bool>? frameResult;
    private static bool Allowed(string uri) => uri is "about:blank" or ViewerPage;
    private async Task ShowRemote(WebView2 view, ViewerLink connection)
    {
        if (viewerStarted) return;
        viewerStarted = true;
        try
        {
            await connection.Run(data =>
            {
                if (Done || session != view || closing) return Task.FromResult(false);
                var completion = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
                frameResult = completion;
                view.CoreWebView2.PostWebMessageAsJson(JsonSerializer.Serialize(new { jpeg = Convert.ToBase64String(data) }));
                return completion.Task;
            }, data =>
            {
                if (!Done && session == view && !closing)
                    view.CoreWebView2.PostWebMessageAsJson(JsonSerializer.Serialize(new { audio = Convert.ToBase64String(data) }));
            });
        }
        catch { /* Disconnected or no response. Restore local control below. */ }
        finally
        {
            if (!Done && session == view && !closing) Finish("원격 연결이 종료되었습니다. 상대 컴퓨터의 접속 허용과 화면 권한을 확인하세요.");
        }
    }
    private async Task StartSession(Machine? selected)
    {
        if (!Installation.Installed || session != null || Done || closing) return;
        probes?.Cancel();
        peer = selected;
        if (selected != null && WindowState == FormWindowState.Normal)
        {
            var area = Screen.FromControl(this).WorkingArea;
            int width = Math.Min(area.Width, Math.Max(Width, (int)(area.Width * .94)));
            int height = Math.Min(area.Height, Math.Max(Height, (int)(area.Height * .94)));
            if (width > Width || height > Height)
            {
                listBounds = Bounds;
                Bounds = new(area.X + (area.Width - width) / 2, area.Y + (area.Height - height) / 2, width, height);
            }
        }
        initialCommand = selected != null && Foreground && autoCommand;
        viewScale = 0;
        ready = false; locked = false; start = heartbeat = Environment.TickCount64;
        Text = "Remote Rium   ·   " + (peer == null ? "입력 테스트" : DisplayNameFor(peer));
        tag = Guid.NewGuid().ToString("N");
        var box = MakeView();
        session = box;
        viewerStarted = false;
        Reconcile();
        Controls.Add(box); box.BringToFront();
        try
        {
            await Initialize(box);
            if (Done || box != session || closing) return;
            var web = box.CoreWebView2;
            string code = FileText("WindowsInput.js").Replace("##RIUM_TOKEN##", tag)
                .Replace("##RIUM_LOCK##", lockPointer ? "true" : "false")
                .Replace("/* ##RIUM_BRIDGE## */", FileText("Bridge.js").Replace("/* ##RIUM_DISPLAY## */",FileText("Display.js")));
            await web.AddScriptToExecuteOnDocumentCreatedAsync(code);
            if (Done || box != session || closing) return;
            web.NavigationStarting += (_, e) =>
            {
                if (box != session || !Allowed(e.Uri)) { e.Cancel = true; return; }
                ready = false; start = Environment.TickCount64; Detach();
            };
            web.NavigationCompleted += (_, e) =>
            {
                if (box == session && !closing && !e.IsSuccess && e.WebErrorStatus != CoreWebView2WebErrorStatus.OperationCanceled)
                    Finish("원격 화면을 열지 못했습니다. Tailscale 연결을 확인하세요.");
            };
            web.ProcessFailed += (_, _) => { if (box == session) Finish("뷰어가 종료되어 로컬 입력으로 복귀했습니다."); };
            web.WebMessageReceived += (_, e) => { if (box == session) Receive(e); };
            home.Visible = false;
            if (selected == null) box.NavigateToString(FileText("Lab.html"));
            else
            {
                var viewer = FileText("Viewer.html");
                if (!LocalPage(web, ViewerPage, viewer)) box.NavigateToString(viewer);
            }
            box.Focus();
        }
        catch { if (box == session) Finish("뷰어를 열 수 없습니다. Microsoft Edge WebView2 런타임을 확인하세요."); }
    }
    private bool Foreground => ActiveForm == this && WindowState != FormWindowState.Minimized && !Done;
    private void Receive(CoreWebView2WebMessageReceivedEventArgs args)
    {
        if (Done || session == null || !Allowed(args.Source)) return;
        try
        {
            string json = args.WebMessageAsJson;
            if (json.Length > 66000) return;
            using var data = JsonDocument.Parse(json);
            var e = data.RootElement;
            if (e.Text("tag") != tag) return;
            string op = e.Text("op");
            if (closing) { if (op == "released") RemoveSession(); return; }
            switch (op)
            {
                case "viewScale":
                    if (CanScale && e.Item("value").ValueKind == JsonValueKind.Number &&
                        e.Item("value").TryGetInt32(out int level) && level is >= 0 and <= 3) viewScale = level;
                    break;
                case "displayed":
                    frameResult?.TrySetResult(e.Flag("ok"));
                    break;
                case "state":
                    if (e.Flag("labDone") && peer == null && !input.Active) { Finish(""); return; }
                    if (e.Flag("viewer") && link != null) _ = ShowRemote(session, link);
                    if (link != null && VideoChannel.Option(e.Text("videoMode")) is byte[] option)
                        link.Send(option);
                    if (e.Item("wire") is { ValueKind: JsonValueKind.Array } events && link != null &&
                        e.Number("commandID") == commandGeneration)
                    {
                        if (CanCapture) link.Send(System.Text.Encoding.UTF8.GetBytes(events.GetRawText()));
                        else if (events.GetArrayLength() == 1 && events[0].Text("kind") == "end") SendEnd();
                    }
                    if (e.Flag("detached")) { initialCommand = false; Detach(); }
                    if (e.Item("ready").ValueKind is JsonValueKind.True or JsonValueKind.False)
                    {
                        heartbeat = Environment.TickCount64;
                        bool ok = e.Flag("ready");
                        if (ok != ready || e.Flag("waitingForUser")) start = heartbeat;
                        ready = ok;
                        if (!ready) Detach();
                        if (ready && initialCommand)
                        {
                            initialCommand = false;
                            // Pointer lock requires an actual user keypress in Chromium.
                            if (Foreground && !input.Active) EnterCommand(Control.IsKeyLocked(Keys.CapsLock), false);
                        }
                    }
                    break;
                case "toggle":
                    uint flags = (uint)e.Number("mods");
                    if (Core.rr_hotkey(34, flags) == 0) return;
                    if (commandMode || !CanDirectInput) { Detach(); return; }
                    EnterCommand((flags & 16) != 0, lockPointer && e.Flag("locked"), fromShortcut:true);
                    break;
                case "input":
                    if (!CanDirectInput) { if (input.Active) Detach(); return; }
                    if (commandMode == e.Flag("basic")) return;
                    if (!input.Active)
                    {
                        if (peer == null || link == null || !e.Flag("basic") ||
                            e.Text("kind") is not ("mousemove" or "mousedown" or "wheel" or "keydown")) return;
                        ++commandGeneration;
                        locked = false;
                        Send([input.Begin(Input.InitialCaps(e, Control.IsKeyLocked(Keys.CapsLock)), false, LanguageKeys, commandGeneration, basic: true)]);
                        if (!CanCapture) return;
                    }
                    // Mapped native events are consumed before WebView2. Keep the DOM
                    // fallback for drivers whose virtual key is unknown to Win32.
                    var frame = input.Apply(e, extraButtons, locked);
                    if (frame != null) Send([frame]);
                    break;
            }
        }
        catch { Detach(); }
    }
    private void Send(List<object> frames)
    {
        if (session == null || Done || frames.Count == 0) return;
        try { session.CoreWebView2.PostWebMessageAsJson(JsonSerializer.Serialize(new { frames })); }
        catch { StopKeyboard(); if (input.Active) SendEnd(); input.End(); locked = false; ready = false; }
    }
    private void SendEnd() => link?.Send("[{\"kind\":\"end\"}]"u8.ToArray());
    private void Detach()
    {
        StopKeyboard();
        locked = false;
        if (input.Active) { SendEnd(); Send(input.End()); }
    }
    private async void Finish(string message)
    {
        if (closing || Done || session == null) return;
        var old = session; closing = true; ready = false;
        closeReason = message;
        if (input.Active) Detach(); else Send([new { kind = "end" }]);
        await Task.Delay(400);
        if (!Done && old == session && closing) RemoveSession();
    }
    private void RemoveSession()
    {
        if (session == null || Done) return;
        StopKeyboard();
        var old = session;
        frameResult?.TrySetResult(false); frameResult = null; link?.Dispose(); link = null;
        viewScale = 0;
        session = null; peer = null; closing = false; ready = false; initialCommand = false; tag = ""; opening = "";
        Controls.Remove(old); old.Dispose();
        if (listBounds is { } original && WindowState == FormWindowState.Normal &&
            Screen.AllScreens.Any(s => s.WorkingArea.IntersectsWith(original))) Bounds = original;
        listBounds = null;
        Text = "Remote Rium"; home.Visible = true; home.BringToFront(); home.Focus();
        error = closeReason; Reconcile(); Render();
        if (!busy) _ = RefreshList();
    }
}
