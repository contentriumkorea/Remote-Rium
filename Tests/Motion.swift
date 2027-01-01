// Run the actual display compositor in the same isolated content world as
// the Mac viewer. Only offline, generated frames enter the WebView.
import AppKit
import WebKit

@main enum MotionDisplay {
    @MainActor static func main() {
        let app=NSApplication.shared
        app.setActivationPolicy(.prohibited)
        DispatchQueue.main.asyncAfter(deadline:.now()+32){ print("FAIL motion WebKit timeout");exit(3) }
        Task { @MainActor in
            do { try await test();exit(0) }
            catch { print("FAIL WebKit motion",error);exit(1) }
        }
        app.run()
    }
    @MainActor static func test() async throws {
        guard CommandLine.arguments.count==2 else {exit(2)}
        let dir=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        let config=WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let js=try String(contentsOfFile:"Web/Display.js",encoding:.utf8)
        config.userContentController.addUserScript(WKUserScript(source:js + """
        ;const requests=[], canvas=document.querySelector('canvas');
        const present=raw=>rrDraw(canvas,raw,()=>true,mode=>requests.push(mode));
        const sample=()=>canvas.getContext('2d').getImageData(96,80,32,32).data.join(',');
        """,injectionTime:.atDocumentEnd,forMainFrameOnly:true,in:.defaultClient))
        let view=WKWebView(frame:CGRect(x:0,y:0,width:800,height:600),configuration:config)
        view.loadHTMLString("<!doctype html><canvas></canvas>",baseURL:nil)
        func run(_ code:String,_ frame:String?=nil) async throws -> Bool {
            var args:[String:Any]=[:]
            if let frame {args["raw"]=try Data(contentsOf:dir.appendingPathComponent(frame+".rrd")).base64EncodedString()}
            return try await view.callAsyncJavaScript(code,arguments:args,in:nil,contentWorld:.defaultClient) as? Bool == true
        }
        func check(_ value:Bool,_ label:String){
            if !value { print("FAIL WebKit",label);exit(1) }
            print("PASS WebKit",label)
        }
        for _ in 0..<100 {
            if (try? await run("return typeof present==='function'"))==true {break}
            try await Task.sleep(nanoseconds:40_000_000)
        }
        var metrics=[String:Double]()
        let ref=try Data(contentsOf:dir.appendingPathComponent("text-source.rgba")).base64EncodedString()
        for mode in ["avc","both"] {
            check(try await run("rrStop(canvas);requests.length=0;return await present(raw)&&canvas.width===3840&&canvas.height===2160","native"),
                  "4K still in the isolated viewer "+mode)
            check(try await run("const before=sample();return await present(raw)&&sample()!==before&&canvas.width===3840","pointer"),
                  "lossless pointer patch at host size "+mode)
            check(try await run("""
                const keep=sample();
                if(!await present(raw)||sample()!==keep)return false;
                const p=canvas.getContext("2d").getImageData(3798,2116,1,1).data;
                return p[0]>225&&p[1]>165&&p[1]<205&&p[2]<25
                ""","sparse-1"),"far PNG preserves the first 4K patch "+mode)
            var updated=try await run("return await present(raw)","native")
            for part in 0..<4 {
                let ok=try await run("return await present(raw)","four-"+String(part))
                updated=updated && ok
            }
            check(updated,"four sparse 4K packets decoded "+mode)
            check(try await run("""
                const ctx=canvas.getContext('2d');
                const gold=(x,y)=>{const p=ctx.getImageData(x,y,1,1).data;
                  return p[0]>225&&p[1]>165&&p[1]<205&&p[2]<25};
                const green=ctx.getImageData(110,100,1,1).data;
                return green[0]<30&&green[1]>160&&green[2]<65&&gold(1924,134)&&gold(226,2096)&&gold(3798,2116)
                """),"four independent 4K updates remain visible "+mode)
            for _ in 0..<35 {
                if try await run("return requests.length>0") {break}
                try await Task.sleep(nanoseconds:30_000_000)
            }
            let file=dir.appendingPathComponent(mode+"-0.rrd")
            if !FileManager.default.fileExists(atPath:file.path) { continue }
            let codec=(try Data(contentsOf:file))[16]
            let canDecode=try await run(codec==4 ? "return requests[0]==='both'" : "return !!requests.length")
            if !canDecode {
                check(try await run("return await present(raw)","native"),"image path for unavailable WebCodecs "+mode)
                continue
            }
            for i in 0...2 {
                check(try await run("const last=sample();return await present(raw)&&sample()!==last&&requests.length===1",
                                    mode+"-"+String(i)),"hardware picture decoded "+mode+" "+String(i))
            }
            // Full frame 2 returns the synthetic content to its initial position.
            // Read only the same 640 x 128 region at the lower left used by the still tests.
            func measureText() async throws -> (Double,Data) {
                let measurement=try await view.callAsyncJavaScript("""
                    const exact=Uint8Array.from(atob(original),ch=>ch.charCodeAt(0));
                    if(exact.length!==640*128*4)throw Error('reference dimensions');
                    const area=document.createElement('canvas');area.width=640;area.height=128;
                    const ctx=area.getContext('2d',{alpha:false});
                    ctx.drawImage(canvas,0,canvas.height-128,640,128,0,0,640,128);
                    const output=ctx.getImageData(0,0,640,128).data;
                    let value=0;
                    for(let i=0;i<output.length;i++)if((i&3)!==3)value+=Math.abs(output[i]-exact[i]);
                    return {error:value/(640*128*3),png:area.toDataURL('image/png').split(',')[1]}
                    """,arguments:["original":ref],in:nil,contentWorld:.defaultClient)
                guard let result=measurement as? [String:Any], let error=result["error"] as? Double,
                      let base64=result["png"] as? String, let data=Data(base64Encoded:base64) else {exit(1)}
                return (error,data)
            }
            let (error,data)=try await measureText()
            metrics[mode]=error
            print("Measured WebKit RGB error",mode,error)
            try data.write(to:dir.appendingPathComponent("motion-"+mode+".png"))
            check(try await run("""
                const picture=rrUnpack(raw),box=rrBox(picture);
                try{rrAccess(picture.subarray(18),{...box,width:box.width-32});return false}catch{}
                return true
                """,mode+"-0"),"reject mismatched sequence and canvas "+mode)
            if FileManager.default.fileExists(atPath:dir.appendingPathComponent("pane-"+mode+"-0.rrd").path) {
                check(try await run("""
                    window.outside=sample();
                    window.priorPixels=new Uint32Array(canvas.getContext('2d').getImageData(0,0,3840,2160).data.buffer);
                    window.inside=()=>canvas.getContext('2d').getImageData(1280,256,180,90).data.join(',');
                    const old=inside();return await present(raw)&&inside()!==old&&sample()===outside
                    ""","pane-"+mode+"-0"),"Video crop preserves original 4K background "+mode)
                for part in ["1","2","stop"] {
                    check(try await run("""
                        const old=inside();
                        return await present(raw)&&inside()!==old&&sample()===outside&&canvas.width===3840&&canvas.height===2160&&requests.length===1
                        ""","pane-"+mode+"-"+part),"Clip coordinates and unchanged text "+mode+" "+part)
                }
                check(try await run("""
                    const pixels=new Uint32Array(canvas.getContext('2d').getImageData(0,0,3840,2160).data.buffer);
                    let insideDelta=0,outsideDelta=0;
                    for(let j=0;j<pixels.length;j++)if(priorPixels[j]!==pixels[j]){
                        const x=j%3840,y=Math.floor(j/3840);
                        if(x>=1280&&x<2240&&y>=256&&y<800)insideDelta++;else outsideDelta++
                    }
                    window.priorPixels=null;return insideDelta>0 && outsideDelta===0
                    """),"All 7772160 surrounding pixels unchanged "+mode)
                // The stop and startup stills have the same source pixels. Put a
                // different frame between them so a skipped draw cannot pass.
                check(try await run("""
                    window.priorStill=inside();window.preStart=sample();
                    return await present(raw)&&inside()!==priorStill&&sample()===preStart
                    ""","pane-"+mode+"-0"),"Distinct movie frame before the first still "+mode)
                check(try await run("""
                    const image=rrBox(rrUnpack(raw)),before=inside();
                    return image.codec===1&&image.x===1280&&image.y===256&&image.w===960&&image.h===544&&
                        await present(raw)&&before!==inside()&&inside()===priorStill&&sample()===preStart&&requests.length===1
                    ""","start-"+mode),"First still of a movie with simultaneous notices preserves nearby text "+mode)
                check(try await run("""
                    window.lit=()=>{const p=canvas.getContext('2d').getImageData(3360,1650,1,1).data;
                        return Math.abs(p[0]-162)<4&&Math.abs(p[1]-222)<4&&Math.abs(p[2]-121)<4};
                    return await present(raw)&&!lit()
                    ""","pane-"+mode+"-0"),"Restart cropped video before notification "+mode)
                check(try await run("const prev=inside();return await present(raw)&&lit()&&prev===inside()","mark-"+mode+"-1"),
                      "Notification does not repaint the clip "+mode)
                check(try await run("const prev=inside();return await present(raw)&&lit()&&prev!==inside()","pane-"+mode+"-1"),
                      "Video after PNG retains notification and decoder "+mode)
                check(try await run("return await present(raw)&&!lit()&&requests.length===1","mark-"+mode+"-2"),
                      "Notification clears without video renegotiation "+mode)
                check(try await run("""
                    window.markBits=()=>[[88,52],[3360,1650],[308,1940]].reduce((mask,[x,y],i)=>{
                        const p=canvas.getContext('2d').getImageData(x,y,1,1).data;
                        return Math.abs(p[0]-162)<4&&Math.abs(p[1]-222)<4&&Math.abs(p[2]-121)<4?mask|1<<i:mask
                    },0);
                    return markBits()===0
                    """),"Three clean marker locations "+mode)
                for wave in 1...2 {
                    for (index,x) in [80,3344,304].enumerated() {
                        let on=(1<<(index+1))-1
                        let mask=wave==1 ? on:7^on
                        check(try await run("""
                            const old=inside();
                            return await present(raw)&&markBits()===\(mask)&&inside()===old&&requests.length===1
                            ""","multi-\(mode)-\(wave)-\(x)"),"Independent PNG \(mode) \(wave) \(x)")
                    }
                    if wave==1 {
                        check(try await run("const old=inside();return await present(raw)&&inside()!==old&&markBits()===7","pane-"+mode+"-2"),
                              "Video continues without flicker under three marks "+mode)
                    }
                }
                check(try await run("return await present(raw)&&requests.length===1","repair-"+mode+"-wide"),
                      "Temporary desktop-wide repaint "+mode)
                // Frame 13 restores the exact original text outside the movie.
                // The new clip is a key frame, so we can seek directly to it.
                check(try await run("return await present(raw)&&requests.length===1","repair-"+mode+"-return"),
                      "Original text returns in full-resolution video "+mode)
                let (beforeRepair,_)=try await measureText()
                check(try await run("""
                    window.scrolled=sample();const before=inside();
                    return await present(raw)&&inside()!==before&&sample()===scrolled
                    ""","repair-"+mode+"-crop"),"New key frame restores the small movie without moving the canvas "+mode)
                check(try await run("""
                    const before=inside();if(!await present(raw))return false;
                    window.repaired=sample();return repaired!==scrolled&&inside()===before
                    ""","repair-"+mode+"-piece"),"Background tile restores text outside the new movie "+mode)
                check(try await run("""
                    const before=inside();
                    return await present(raw)&&inside()!==before&&sample()===repaired&&requests.length===1
                    ""","repair-"+mode+"-delta"),"Delta frame preserves the newly restored background "+mode)
                check(try await run("const old=inside();return await present(raw)&&old===inside()","repair-"+mode+"-bottom"),
                      "Last row of background text repaired without overwriting the movie "+mode)
                let (afterRepair,_)=try await measureText()
                metrics[mode+"BeforeRepair"]=beforeRepair
                metrics[mode+"AfterRepair"]=afterRepair
                print("Measured WebKit background",mode,beforeRepair,afterRepair)
                check(afterRepair==0 && beforeRepair>=afterRepair,
                      "All RGB components in the restored 640 x 128 text match the reference "+mode)
                check(try await run("return await present(raw)&&requests.length===1",mode+"-0"),
                      "Decoder returns from cropped to full video "+mode)
            }
            check(try await run("""
                const bad=rrUnpack(raw);bad[18]=64;
                return await present(bad)&&await present(raw)&&requests.length===2&&requests[1]==='image'
                """,mode+"-1"),"request one full refresh after a failed decoder "+mode)
            check(try await run("return await present(raw)&&requests.length===2","native"),
                  "stills resume after a video error "+mode)
        }
        try JSONSerialization.data(withJSONObject:metrics,options:[.prettyPrinted,.sortedKeys])
            .write(to:dir.appendingPathComponent("webkit.json"),options:.atomic)
        check(try await run("rrStop(canvas);return !rrSessions.has(canvas)"),"disconnect releases video decoder")
    }
}
