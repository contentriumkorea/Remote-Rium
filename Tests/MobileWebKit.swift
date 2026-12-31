// Run only on loopback with Interop's synthetic host. No window, sound or OS input.
import AppKit
import WebKit

@main
enum PhoneWebKit {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        guard CommandLine.arguments.count == 2, let port = UInt16(CommandLine.arguments[1]), port >= 1024,
              let url = URL(string:"http://127.0.0.1:\(port)/") else { exit(2) }
        DispatchQueue.main.asyncAfter(deadline:.now()+17) { print("FAIL WebKit mobile timeout"); exit(3) }
        Task { @MainActor in
            do { try await run(url); exit(0) }
            catch { print("FAIL WebKit mobile",error); exit(1) }
        }
        app.run()
    }
    @MainActor static func run(_ url: URL) async throws {
        let options = WKWebViewConfiguration()
        options.websiteDataStore = .nonPersistent()
        // An offscreen web view has no display or speaker. Retain the native network,
        // image decoder and JS engine while substituting a recording playback sink.
        let stub = """
            Object.defineProperty(document,"hidden",{value:false});
            window.starts=0;
            window.AudioContext=class {
              constructor(){this.state="running";this.currentTime=0}
              createBuffer(n,len){return {getChannelData:()=>new Float32Array(len)}}
              createBufferSource(){return {connect(){},start(){window.starts++}}}
              async resume(){} async close(){}
            };
            """
        options.userContentController.addUserScript(WKUserScript(source:stub, injectionTime:.atDocumentStart,forMainFrameOnly:true))
        let view = WKWebView(frame:.init(x:0,y:0,width:390,height:844),configuration:options)
        func verify(_ script:String,_ title:String, attempts:Int=1) async throws {
            for _ in 0..<attempts {
                if (try? await view.evaluateJavaScript(script)) as? Bool == true {
                    print("PASS WebKit mobile",title)
                    return
                }
                try await Task.sleep(nanoseconds:60_000_000)
            }
            print("FAIL WebKit mobile",title)
            if let message = try? await view.evaluateJavaScript("document.querySelector('#message')?.textContent") {
                print(message)
            }
            exit(1)
        }
        view.load(URLRequest(url:url))
        try await verify("typeof connect==='function' && document.querySelector('#connect')!==null",
                         "page loads over native HTTP",attempts:90)
        try await verify("""
          document.documentElement.scrollWidth<=innerWidth &&
          $("connect").getBoundingClientRect().bottom<=innerHeight && $("connect").getBoundingClientRect().width>0
          ""","portrait control fits the viewport",attempts:10)
        _ = try await view.evaluateJavaScript("document.querySelector('#connect').click();true")
        try await verify("ready && negotiated && canvas.width===320 && canvas.height===180 && !$('remote').hidden",
                         "native WebSocket and detail frame decode",attempts:105)
        try await verify("""
            $("pointMode").click(); const direct=!pad && $("pointer").hasAttribute("hidden");
            $("pointMode").click(); direct && pad && $("pointer").getBoundingClientRect().width>0 && !begun
            ""","cursor and touch mode changes do not synthesize a click")
        try await verify("window.starts===1 && nextSound>0","schedules host audio in test sink",attempts:32)
        try await verify("""
            tap({x:.5,y:.5},0); $("right").click();
            events({kind:'wheel',x:.5,y:.5,dx:0,dy:10});
            $("keyboard").click(); $("text").value='한글'; $("commit").click();
            document.querySelector('[data-key="Enter"]').click(); begun && $("text").value===""
            ""","tap, secondary click, scroll and Korean composition")
        try await Task.sleep(nanoseconds:180_000_000)
        try await verify("""
          $("leave").click(); !socket && !context && !ready && canvas.width===1 && $("remote").hidden
          ""","disconnect clears the remote screen and input")
    }
}
