using System;
using System.Diagnostics;
using System.IO;
using System.Security.Cryptography;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace RemoteRium;

internal sealed partial class Client
{
    private bool showSetup, installing, automaticUpdates = true;
    private readonly bool preserveSettings = !Installation.Installed && Installation.HasExistingSetup;
    private bool checkingUpdate, updateReady, updaterStarted, cleanedStage;
    private long due = Environment.TickCount64 + 8000;
    private readonly long cleanupAfter = Environment.TickCount64 + 3500;
    private string setupError = "", updateStatus = "", nextVersion = "";
    private CancellationTokenSource? request;
    private int updateProgress = -1;
    private uint updateFailures;
    private string checkedAt = "";
    private bool CanReplace => !Done && !installing && !asleep && !screenLocked && session == null &&
        opening == "" && host.Viewer == "" && !closing;
    private static string TrayPath => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "Tailscale", "tailscale-ipn.exe");
    private void SavePreferences()
    {
        Directory.CreateDirectory(AppDir);
        string path = Path.Combine(AppDir, "preferences.json");
        string tmp = path + "." + Guid.NewGuid().ToString("N");
        File.WriteAllText(tmp, JsonSerializer.Serialize(new { lockPointer, extraButtons, autoCommand,
            rightLang, f18Lang, capsLang, shiftLang, aliases, pinnedDevices, automaticUpdates }));
        File.Move(tmp, path, true);
    }
    private object SetupModel() => new
    {
        show = showSetup, installed = Installation.Installed, preserveSettings, idle = CanReplace, login = Installation.LoginItem,
        error = setupError, busy = installing, version = Installation.Version, tailscale = File.Exists(TrayPath)
    };
    private object UpdateModel() => new
    {
        automatic = automaticUpdates, checking = checkingUpdate, ready = updateReady, idle = CanReplace,
        status = updateStatus, next = nextVersion, progress = updateProgress, checkedAt
    };
    private void SetupMessage(JsonElement e)
    {
        if (installing || updaterStarted || Done) return;
        switch (e.Text("op"))
        {
            case "cancelInstall":
                if (!Installation.Installed && showSetup && ContainsFocus) Close();
                return;
            case "launchAtLogin":
                if (ContainsFocus && Installation.Installed)
                {
                    try { Installation.SetLogin(e.Flag("value")); setupError = ""; }
                    catch { setupError = "시작 프로그램 폴더와 Windows의 시작 앱 설정을 확인하세요."; }
                }
                break;
            case "setupRefresh":
                setupError = "";
                if (!busy && opening == "") _ = RefreshList();
                break;
            case "installApp":
                if (showSetup && CanReplace && !Installation.Installed && ContainsFocus &&
                    InstallPreferences.Parse(e) is { } selected) _ = InstallLocal(selected);
                break;
            case "startTailscale":
                if (!ContainsFocus) break;
                if (File.Exists(TrayPath)) Process.Start(new ProcessStartInfo(TrayPath) { UseShellExecute = false })?.Dispose();
                else Process.Start(new ProcessStartInfo("https://tailscale.com/download/windows") { UseShellExecute = true })?.Dispose();
                break;
            case "automaticUpdates":
                automaticUpdates = e.Flag("value");
                if (!automaticUpdates)
                {
                    request?.Cancel();
                    updateReady = false;
                    nextVersion = "";
                    updateFailures = 0;
                    updateProgress = -1;
                    if (Installation.Installed && !checkingUpdate) Installation.ClearStage();
                    updateStatus = "자동 업데이트가 꺼져 있습니다.";
                }
                else { updateStatus = ""; due = 0; }
                SavePreferences();
                break;
            case "checkUpdate":
                if (!checkingUpdate && !updateReady) _ = CheckRelease();
                break;
            case "cancelUpdate":
                if (checkingUpdate && !updateReady && ContainsFocus)
                {
                    request?.Cancel();
                    nextVersion = "";
                    updateProgress = -1;
                    updateFailures = 0;
                    updateStatus = "업데이트 확인을 취소했습니다.";
                    due = Environment.TickCount64 + Core.rr_update_delay(0) * 1000L;
                }
                break;
            case "applyUpdate":
                if (!CanReplace || !updateReady || !ContainsFocus) break;
                if (ApplyOnWindows(true)) { Close(); return; }
                break;
            default: return;
        }
        Render();
    }
    private async Task InstallLocal(InstallPreferences selected)
    {
        installing = true;
        setupError = "";
        host.StopAndDrain();
        Render();
        try
        {
            await Task.Run(() => Installation.Install(selected, preserveSettings));
            if (!Done) Close();
        }
        catch
        {
            installing = false;
            setupError = "설치된 Remote Rium을 종료하고 저장 공간과 쓰기 권한을 확인한 뒤 다시 시도하세요.";
            if (!Done) Render();
        }
    }
    private void TickDistribution(long now)
    {
        if (!Installation.Installed || Done || installing || updaterStarted) return;
        if (!cleanedStage && now >= cleanupAfter && !checkingUpdate && !updateReady)
        {
            Installation.ClearStage();
            cleanedStage = true;
        }
        if (automaticUpdates && CanReplace && now >= due && !checkingUpdate && !updateReady) _ = CheckRelease();
    }
    private async Task CheckRelease()
    {
        if (checkingUpdate || updateReady || Done) return;
        using var cts = CancellationTokenSource.CreateLinkedTokenSource(life.Token);
        request = cts;
        checkingUpdate = true;
        nextVersion = "";
        updateStatus = "새 버전을 확인하고 있습니다.";
        due = Environment.TickCount64 + Core.rr_update_delay(0) * 1000L;
        updateProgress = -1;
        Render();
        try
        {
            byte[] manifest = await WinRelease.Download(WinRelease.Latest, 4096, cts.Token);
            cts.Token.ThrowIfCancellationRequested();
            var plan = WinRelease.Verify(manifest, Installation.Version);
            checkedAt = DateTime.Now.ToString("g");
            if (plan == null) { updateFailures = 0; updateStatus = "최신 버전입니다."; return; }
            nextVersion = plan.Version;
            if (!Installation.Installed)
            {
                updateStatus = $"이 PC에 설치하면 {plan.Version} 버전으로 업데이트할 수 있습니다.";
                return;
            }
            updateStatus = $"{plan.Version} 버전을 내려받고 있습니다.";
            updateProgress = 0;
            Render();
            var progress = new Progress<int>(percent =>
            {
                if (request != cts || cts.IsCancellationRequested || updateProgress < 0 || Done) return;
                updateProgress = percent;
                Render();
            });
            byte[] bytes = await WinRelease.Download(plan.Asset, plan.Size, cts.Token, progress);
            updateProgress = -1;
            cts.Token.ThrowIfCancellationRequested();
            updateStatus = "파일과 배포 서명을 확인하고 있습니다.";
            Render();
            await Task.Run(() => Installation.Stage(manifest, bytes), cts.Token);
            if (cts.IsCancellationRequested) { Installation.ClearStage(); return; }
            updateFailures = 0;
            updateReady = true;
            updateStatus = $"{plan.Version} 준비 완료 · 원격 연결이 없을 때 앱을 종료하면 적용됩니다.";
        }
        catch (Exception ex)
        {
            if (!cts.IsCancellationRequested)
            {
                bool retry = ex is EarlierReleaseException or System.Net.Http.HttpRequestException or
                    OperationCanceledException or EndOfStreamException;
                updateStatus = ex is EarlierReleaseException
                    ? "배포 정보가 설치된 버전보다 이전입니다. 현재 버전을 유지합니다."
                    : retry ? "업데이트 서버에 연결하지 못했습니다." : "파일 또는 서명을 확인하지 못해 업데이트를 중단했습니다.";
                nextVersion = "";
                updateFailures = retry ? Math.Min(3u, updateFailures + 1) : 3;
                uint delay = Core.rr_update_delay(updateFailures);
                if (automaticUpdates && retry) updateStatus += $" {delay / 60}분 뒤 연결이 없을 때 다시 확인합니다.";
                due = Environment.TickCount64 + delay * 1000L;
            }
        }
        finally
        {
            if (cts.IsCancellationRequested && !updateReady && Installation.Installed) Installation.ClearStage();
            request = null;
            updateProgress = -1;
            checkingUpdate = false;
            if (!Done) Render();
        }
    }
    private bool ApplyOnWindows(bool restart)
    {
        if (!CanReplace || !updateReady || updaterStarted) return false;
        installing = true;
        host.StopAndDrain();
        try
        {
            Installation.Apply(restart);
            updateReady = false;
            updaterStarted = true;
            return true;
        }
        catch
        {
            installing = updateReady = false;
            updateStatus = "업데이트를 시작하지 못했습니다. 앱을 다시 열어 확인하세요.";
            if (restart) Reconcile();
            return false;
        }
    }
}
