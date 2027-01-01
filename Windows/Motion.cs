using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;
using System;
using System.IO;
using System.Text;
using System.Text.Json;
using System.Threading.Tasks;

namespace RemoteRium;

internal sealed partial class Client
{
    // Satisfy the secure-context requirement for WebCodecs from the signed
    // assembly. Intercept every resource. No request leaves the in-memory view.
    private const string ViewerPage = "https://viewer.remoterium.invalid/";
    private const string EncoderPage = "https://encoder.remoterium.invalid/";
    private static bool LocalPage(CoreWebView2 web, string url, string html)
    {
        try
        {
            byte[] page = Encoding.UTF8.GetBytes(html);
            web.AddWebResourceRequestedFilter("*", CoreWebView2WebResourceContext.All,
                CoreWebView2WebResourceRequestSourceKinds.All);
            web.WebResourceRequested += (_, e) =>
            {
                bool local = e.Request.Uri == url && e.Request.Method == "GET" &&
                    e.ResourceContext == CoreWebView2WebResourceContext.Document;
                var content = new MemoryStream(local ? page : Array.Empty<byte>(), false);
                e.Response = web.Environment.CreateWebResourceResponse(content, local ? 200 : 403,
                    local ? "OK" : "Forbidden", "Content-Type: text/html; charset=utf-8\r\nCache-Control: no-store\r\n" +
                    "Content-Security-Policy: default-src 'none'; img-src data:; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'\r\n" +
                    "Permissions-Policy: camera=(), microphone=(), geolocation=()\r\nX-Content-Type-Options: nosniff");
            };
            web.Navigate(url);
            return true;
        }
        catch { return false; }
    }

    // Created on the capture worker only for motion in an authorized session.
    // The UI thread never waits for the renderer or for the capture worker.
    internal sealed class Motion(Client owner) : IDisposable
    {
        private volatile bool stopped;
        private WebView2? box;
        private CoreWebView2SharedBuffer? shared;
        private TaskCompletionSource<string>? pending;
        private long last, lastKey;
        private bool prepared;
        private byte[] pane=Array.Empty<byte>();
        private Core.VideoPlan previous;
        private void Receive(object? sender, CoreWebView2WebMessageReceivedEventArgs args)
        {
            if (stopped || args.Source != EncoderPage || pending == null) return;
            try
            {
                string text = args.TryGetWebMessageAsString();
                pending.TrySetResult(text.Length <= 5592409 ? text : "");
            }
            catch { pending.TrySetResult(""); }
        }
        private async Task Open()
        {
            box = MakeView();
            box.Visible = false;
            box.TabStop = false;
            owner.Controls.Add(box);
            _ = box.Handle;
            await owner.Initialize(box);
            if (owner.Done || stopped || box.IsDisposed) throw new OperationCanceledException();
            var web = box.CoreWebView2;
            web.NavigationStarting += (_, e) => e.Cancel = stopped || e.Uri != EncoderPage;
            web.WebMessageReceived += Receive;
            web.ProcessFailed += (_, _) => pending?.TrySetResult("");
            await web.AddScriptToExecuteOnDocumentCreatedAsync(FileText("Motion.js"));
            if (stopped || owner.Done || !LocalPage(web, EncoderPage, "<!doctype html><title>Remote Rium</title>"))
                throw new OperationCanceledException();
        }
        private string Request(byte[]? pixels, string? metadata, int timeout)
        {
            var source = new TaskCompletionSource<string>(TaskCreationOptions.RunContinuationsAsynchronously);
            owner.BeginInvoke((Action)(async () =>
            {
                if (stopped || owner.Done) { source.TrySetResult(""); return; }
                pending = source;
                try
                {
                    if (pixels == null) { await Open(); return; }
                    var web = box!.CoreWebView2;
                    if (web.Source != EncoderPage) throw new InvalidDataException();
                    if (shared!=null && shared.Size!=(ulong)pixels.Length)
                    {
                        shared.Dispose(); shared=null;
                    }
                    shared ??= web.Environment.CreateSharedBuffer((ulong)pixels.Length);
                    if (shared.Size != (ulong)pixels.Length) throw new InvalidDataException();
                    using (var stream = shared.OpenStream()) { stream.Position = 0; stream.Write(pixels); }
                    web.PostSharedBufferToScript(shared, CoreWebView2SharedBufferAccess.ReadOnly, metadata!);
                }
                catch { source.TrySetResult(""); }
            }));
            return source.Task.WaitAsync(TimeSpan.FromMilliseconds(timeout)).GetAwaiter().GetResult();
        }
        internal byte[]? Encode(byte[] pixels, uint width, uint height, Core.VideoPlan plan, bool reduced)
        {
            if (stopped || owner.InvokeRequired == false || pixels.Length != width*height*4) return null;
            try
            {
                if (!prepared)
                {
                    if (Request(null, null, 1600) != "ready") return null;
                    prepared = true;
                }
                long now = Environment.TickCount64;
                bool refresh = last == 0 || now-last > 500 || now-lastKey >= 2000 ||
                    plan.X!=previous.X || plan.Y!=previous.Y || plan.Width!=previous.Width || plan.Height!=previous.Height;
                var metadata = JsonSerializer.Serialize(new { width=plan.Width, height=plan.Height, refresh, reduced });
                var sample=Core.VideoRows(pixels,width,height,plan,ref pane);
                string response = Request(sample, metadata, refresh ? 1050 : 500);
                previous=plan;
                if (response.Length < 9 || response[0] is not ('K' or 'D') || (refresh && response[0]!='K')) return null;
                bool key = response[0]=='K';
                last = now;
                if (key) lastKey = now;
                return Core.VideoPacket(Convert.FromBase64String(response[1..]), width, height, plan, 3, key);
            }
            catch { return null; }
        }
        public void Dispose()
        {
            if (stopped) return;
            stopped = true;
            try
            {
                owner.BeginInvoke((Action)(() =>
                {
                    pending?.TrySetResult(""); pending = null;
                    try { shared?.Dispose(); } catch { }
                    shared = null; box?.Dispose(); box = null;
                }));
            }
            catch (InvalidOperationException) { }
        }
    }
}
