import AppKit
import CoreImage
import CoreText
import CoreVideo
import Foundation

// Synthetic 4K typography, fine chroma edges and a moving rectangle. Never
// reads the local desktop, posts events or contacts a remote computer.
extension Interop {
    static func video(_ dir:URL) throws {
        let cw=3840,ch=2160
        let rgb=CGColorSpace(name:CGColorSpace.sRGB)!
        let context=CIContext(options:[.cacheIntermediates:false])
        let attrs=[kCVPixelBufferIOSurfacePropertiesKey as String:[:]] as CFDictionary
        func scene(_ offset:Int, pointer:Bool=false) throws -> CVPixelBuffer {
            var surface:CVPixelBuffer?
            guard CVPixelBufferCreate(nil,cw,ch,kCVPixelFormatType_32BGRA,attrs,&surface)==kCVReturnSuccess,
                  let surface, CVPixelBufferLockBaseAddress(surface,[])==kCVReturnSuccess else {throw WireFailure.transport}
            defer { CVPixelBufferUnlockBaseAddress(surface,[]) }
            let dc=CGContext(data:CVPixelBufferGetBaseAddress(surface), width:cw,height:ch,bitsPerComponent:8,
                 bytesPerRow:CVPixelBufferGetBytesPerRow(surface),space:rgb,
                 bitmapInfo:CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)!
            dc.setFillColor(red:0.97,green:0.98,blue:1,alpha:1)
            dc.fill(CGRect(x:0,y:0,width:cw,height:ch))
            let text="편집실 01    화면 공유    움직이는 영상과 작은 글자     Remote Rium  0123456789"
            let style:[NSAttributedString.Key:Any]=[.font:NSFont.systemFont(ofSize:15),.foregroundColor:NSColor.black]
            let line=CTLineCreateWithAttributedString(NSAttributedString(string:text,attributes:style))
            for y in stride(from:0,to:ch,by:64){
                for x in stride(from:0,to:cw,by:640) {
                    let xx=x+offset
                    dc.textPosition=CGPoint(x:xx+12,y:y+30)
                    CTLineDraw(line,dc)
                    for i in 0..<8 {
                        dc.setFillColor(red:i.isMultiple(of:2) ? 1:0,green:0.2,blue:i.isMultiple(of:2) ? 0:1,alpha:1)
                        dc.fill(CGRect(x:xx+12+i*3,y:y+8,width:1,height:14))
                    }
                    dc.setFillColor(red:0.25,green:0.45,blue:0.81,alpha:1)
                    dc.fill(CGRect(x:xx+48,y:y+12,width:420,height:1))
                    dc.setFillColor(red:0.92,green:0.37,blue:0.18,alpha:1)
                    dc.fill(CGRect(x:xx+546,y:y+17,width:78,height:26))
                }
            }
            if pointer {
                dc.setFillColor(red:0.05,green:0.75,blue:0.16,alpha:1)
                dc.fill(CGRect(x:100,y:ch-110,width:22,height:19))
            }
            dc.flush()
            return surface
        }
        let surface=try scene(0)
        let raw=CIImage(cvPixelBuffer:surface)
        let area=CGRect(x:0,y:0,width:cw,height:ch)
        let sample=CGRect(x:0,y:0,width:640,height:128)
        func scaled(_ image:CIImage, _ ratio:Double, _ crop:CGRect) -> CIImage {
            image.applyingFilter("CILanczosScaleTransform",parameters:[kCIInputScaleKey:ratio,kCIInputAspectRatioKey:1])
                .cropped(to:crop)
        }
        func pixels(_ image:CIImage, _ rect:CGRect) -> Data {
            let row=Int(rect.width)*4
            var output=Data(count:Int(rect.height)*row)
            output.withUnsafeMutableBytes { dst in
                context.render(image,toBitmap:dst.baseAddress!,rowBytes:row,bounds:rect,format:.RGBA8,colorSpace:rgb)
            }
            return output
        }
        func meanError(_ data:Data,_ compared:Data) -> Double {
            guard data.count==compared.count else {return .infinity}
            var sum=0
            for n in data.indices where n%4 != 3 { sum+=abs(Int(data[n])-Int(compared[n])) }
            return Double(sum)/Double(data.count/4*3)
        }
        // The old path has a 2560-wide raster and quality 0.93. Both paths use
        // the same synthetic source. This is not a camera or network benchmark.
        let q=CIImageRepresentationOption(rawValue:kCGImageDestinationLossyCompressionQuality as String)
        let resized=scaled(raw,2.0/3,CGRect(x:0,y:0,width:2560,height:1440))
        let old=context.jpegRepresentation(of:resized,colorSpace:rgb,options:[q:0.93])!
        let expected=pixels(raw,sample)
        // Compare browser pixels against the synthetic source in screen order.
        // A reference PNG may have a different transfer tag from a wire PNG.
        // Both engines read these same opaque RGBA bytes without decoding an image.
        let reference:Data = try {
            guard CVPixelBufferLockBaseAddress(surface,.readOnly)==0 else {throw WireFailure.transport}
            defer {CVPixelBufferUnlockBaseAddress(surface,.readOnly)}
            guard let base=CVPixelBufferGetBaseAddress(surface) else {throw WireFailure.transport}
            var bytes=[UInt8]();bytes.reserveCapacity(640*128*4)
            for y in (ch-128)..<ch {
                let row=base.advanced(by:y*CVPixelBufferGetBytesPerRow(surface)).assumingMemoryBound(to:UInt8.self)
                for x in 0..<640 {
                    let i=x*4
                    bytes.append(row[i+2]);bytes.append(row[i+1]);bytes.append(row[i]);bytes.append(row[i+3])
                }
            }
            return Data(bytes)
        }()
        try reference.write(to:dir.appendingPathComponent("text-source.rgba"))
        let before=meanError(expected,pixels(scaled(CIImage(data:old)!,1.5,area),sample))
        let host=MacDesktop()
        guard let compat=try host.nextFrame(surface,now:1200), let thumb=CIImage(data:compat) else {throw WireFailure.transport}
        check(thumb.extent.width==2560 && thumb.extent.height==1440,"Legacy viewer retains the bounded 16:9 image")
        host.video?.enable()
        guard let full=try host.nextFrame(nil,now:1210) else {throw WireFailure.transport}
        func word(_ part:Data,_ i:Int)->Int { Int(part[i])*256+Int(part[i+1]) }
        func valid(_ part:Data)->Bool {
            part.withUnsafeBytes { rr_picture($0.bindMemory(to:UInt8.self).baseAddress,UInt32(part.count))==1 }
        }
        check(valid(full) && word(full,4)==cw && word(full,6)==ch && full[16]==1 && full[17]==0,
              "Opt-in promotion retains the last sample and sends a full 3840 by 2160 picture")
        let native=CIImage(data:full.dropFirst(18))!
        let firstError=meanError(expected,pixels(native,sample))
        check(firstError<before,"Native-resolution moving image preserves more fine text and colour detail than the QHD baseline")
        // The left half retains the reference text. The right half simulates a
        // high-entropy image editor pane. No user screen or external photos.
        let mixed=try scene(0)
        guard CVPixelBufferLockBaseAddress(mixed,[])==kCVReturnSuccess,
              let base=CVPixelBufferGetBaseAddress(mixed) else { throw WireFailure.transport }
        var seed:UInt32=315
        for y in 0..<ch {
            let row=base.advanced(by:y*CVPixelBufferGetBytesPerRow(mixed)).assumingMemoryBound(to:UInt32.self)
            for x in cw/2..<cw {
                seed=seed &* 1664525 &+ 1013904223
                row[x]=0xff000000 | (seed >> 8)
            }
        }
        CVPixelBufferUnlockBaseAddress(mixed,[])
        let mixedHost=MacDesktop()
        mixedHost.video?.enable()
        guard let startMixed=try mixedHost.nextFrame(mixed,now:1050),valid(startMixed),
              var composite=CIImage(data:startMixed.dropFirst(18)) else {throw WireFailure.transport}
        let mixedInitial=meanError(expected,pixels(composite,sample))
        let firstMixed=composite
        var mixedBytes=0,mixedTiles=0,mixedPixels=0,largest=0
        for n in 0..<100 {
            if let packet=try mixedHost.nextFrame(nil,now:UInt32(1400+50*n)){
                guard valid(packet),packet[16]==2,let patch=CIImage(data:packet.dropFirst(18)) else {throw WireFailure.transport}
                let x=word(packet,8),y=word(packet,10),w=word(packet,12),h=word(packet,14)
                mixedPixels+=max(0,min(x+w,cw/2)-x)*h
                mixedTiles+=1;mixedBytes+=packet.count;largest=max(largest,packet.count)
                let pos=CGAffineTransform(translationX:CGFloat(x),y:CGFloat(ch-y-h))
                composite=patch.transformed(by:pos).composited(over:composite)
            }
        }
        let mixedFinal=meanError(expected,pixels(composite,sample))
        check(mixedPixels==cw/2*ch && mixedFinal<0.01 && mixedInitial>mixedFinal,
              "Mixed 4K desktop restores all text-side pixels beside a high-entropy image")
        check(mixedBytes>0 && mixedBytes<=16*256*1024+mixedTiles*18 && largest<=256*1024+18 &&
              mixedTiles<=64,"Idle mixed tiles stay within the original byte budget")
        let finished=try mixedHost.nextFrame(nil,now:6700)
        check(finished==nil,"Mixed idle tiles stop without a later capture")
        let leftSide=CGRect(x:0,y:0,width:cw/2,height:ch)
        let mixedMatch=pixels(composite,leftSide)==pixels(raw,leftSide)
        check(mixedMatch,"Every RGBA byte in the restored 1920 by 2160 left pane matches the source")
        for (name,image) in [("mixed-first",firstMixed),("mixed-restored",composite)] {
            try context.writePNGRepresentation(of:image.cropped(to:sample),to:dir.appendingPathComponent(name+".png"),
                                               format:.RGBA8,colorSpace:rgb)
        }
        let mixedStats:[String:Any]=["initialRGBError":mixedInitial,"finalRGBError":mixedFinal,"leftPaneExact":mixedMatch,
            "textPixels":mixedPixels,"refreshBytes":mixedBytes,"tiles":mixedTiles,"largestBytes":largest,
            "source":"4K typography with deterministic noise on the right half"]

        // The cursor-sized patch is always sent first. Exercise exactly one
        // new credit per update, with no idle capture between the 180 edges.
        let activeStats:[String:Any] = try {
            let active=MacDesktop()
            active.video?.enable()
            let alternate=try scene(0,pointer:true)
            guard let first=try active.nextFrame(surface,now:1000),valid(first),
                  var result=CIImage(data:first.dropFirst(18)) else {throw WireFailure.transport}
            var bands=0,rows=0,total=0,lastRefresh=0,smallBytes=0
            func place(_ p:Data) throws {
                guard let piece=CIImage(data:p.dropFirst(18)) else { throw WireFailure.transport }
                let offset=CGAffineTransform(translationX:CGFloat(word(p,8)),y:CGFloat(ch-word(p,10)-word(p,14)))
                result=piece.transformed(by:offset).composited(over:result)
            }
            for i in 1...180 {
                let t=UInt32(1000+17*i)
                let src=i.isMultiple(of:2) ? surface : alternate
                guard let small=try active.nextFrame(src,now:t),valid(small),small[16]==2,
                      word(small,8)==96,word(small,10)==80,word(small,12)==32,word(small,14)==32
                else {throw WireFailure.transport}
                smallBytes+=small.count
                // All small edits replace the same rectangle. Only the final
                // one is needed in the comparison after composing the bands.
                if i==180 {try place(small)}
                if let p=try active.spareFrame(now:t+3) {
                    guard valid(p),p[16]==2,word(p,12)==cw,word(p,8)==0,word(p,10)==rows,
                          p.count<=262144+18 else {throw WireFailure.transport}
                    bands+=1;rows+=word(p,14);total+=p.count;lastRefresh=Int(t+3)-1000
                    try place(p)
                }
                if try active.spareFrame(now:t+4) != nil {throw WireFailure.transport}
            }
            check(bands==16 && rows==ch && lastRefresh<2000,
                  "All 180 small 4K changes lead and 2160 background rows recover on spare credits")
            let allMatch=pixels(result,area)==pixels(raw,area)
            check(allMatch,"Every 4K pixel matches even while small changes continue")
            return ["frames":180,"intervalMs":17,"creditAfterMs":3,"restoredAtMs":lastRefresh,
                    "rows":rows,"bands":bands,"patchBytes":smallBytes,"refreshBytes":total,"exact":allMatch,
                    "source":"4K typography with a continuously changing 22 x 19 marker and simulated spare credits"]
        }()
        var output=native
        var rows=0,polishBytes=0
        for n in 0..<22 {
            if let part=try host.nextFrame(nil,now:UInt32(1520+50*n)) {
                guard valid(part), part[16]==2,word(part,8)==0,word(part,10)==rows,word(part,12)==cw else { throw WireFailure.transport }
                rows+=word(part,14)
                let tile=CIImage(data:part.dropFirst(18))!.transformed(by:CGAffineTransform(translationX:0,y:CGFloat(ch-rows)))
                output=tile.composited(over:output)
                polishBytes+=part.count
            }
        }
        let after=meanError(expected,pixels(output,sample))
        check(rows==ch && after<firstError && after<1,"Idle lossless strips cover 4K exactly and recover fine colour edges")
        // Half a screen away from the first edit, a status indicator changes
        // in the same sample. Measure both routes using identical source pixels.
        let sparseHost=MacDesktop()
        sparseHost.video?.enable()
        _ = try sparseHost.nextFrame(surface,now:1000)
        for n in 0..<22 { _ = try sparseHost.nextFrame(nil,now:UInt32(1500+50*n)) }
        let far=try scene(0,pointer:true)
        guard CVPixelBufferLockBaseAddress(far,[])==kCVReturnSuccess,
              let sparseBase=CVPixelBufferGetBaseAddress(far) else { throw WireFailure.transport }
        for y in (ch-52)..<(ch-32){
            let row=sparseBase.advanced(by:y*CVPixelBufferGetBytesPerRow(far)).assumingMemoryBound(to:UInt32.self)
            for x in (cw-48)..<(cw-30){row[x]=0xfff0ba03}
        }
        CVPixelBufferUnlockBaseAddress(far,[])
        let repaint=MacDesktop()
        repaint.video?.enable()
        guard let entire=try repaint.nextFrame(far,now:2700),valid(entire),entire[16]==1 else {throw WireFailure.transport}
        var recovered=output,sparseBytes=0,sparsePixels=0
        for i in 0..<2 {
            guard let p=try sparseHost.nextFrame(i==0 ? far : nil,now:UInt32(2700+20*i)),
                  valid(p),p[16]==2,let image=CIImage(data:p.dropFirst(18)) else { throw WireFailure.transport }
            let x=word(p,8),y=word(p,10),w=word(p,12),h=word(p,14)
            let offset=CGAffineTransform(translationX:CGFloat(x),y:CGFloat(ch-y-h))
            recovered=image.transformed(by:offset).composited(over:recovered)
            sparseBytes+=p.count;sparsePixels+=w*h
            try p.write(to:dir.appendingPathComponent("sparse-\(i).rrd"))
        }
        let sparseIdle=try sparseHost.nextFrame(nil,now:2850)
        check(sparseIdle==nil && sparsePixels<=4096 && sparseBytes*100<entire.count,
              "Two distant 4K edits send two small lossless patches without another sample")
        let sparseExact=pixels(recovered,area)==pixels(CIImage(cvPixelBuffer:far),area)
        check(sparseExact,"Every 4K pixel matches after the two separated changes")
        let sparseStats:[String:Any]=["wholeJPEGBytes":entire.count,"pairPNGBytes":sparseBytes,
            "changedAreaSent":sparsePixels,"exact":sparseExact,"displayPixels":cw*ch,
            "source":"Two distant marks on settled 4K typography"]
        // Cursor, clock and two status indicators. Capture once, then let
        // the normal sender drain the remaining coordinates on spare turns.
        var multiStats=[[String:Any]]()
        for count in [3,4] {
            let source=try scene(0,pointer:true)
            guard CVPixelBufferLockBaseAddress(source,[])==kCVReturnSuccess,
                  let ptr=CVPixelBufferGetBaseAddress(source) else {throw WireFailure.transport}
            for (xx,yy) in [(cw-48,ch-52),(cw/2,130),(220,ch-70)].prefix(count-1) {
                for y in yy..<(yy+20) {
                    let row=ptr.advanced(by:y*CVPixelBufferGetBytesPerRow(source)).assumingMemoryBound(to:UInt32.self)
                    for x in xx..<(xx+18){row[x]=0xfff0ba03}
                }
            }
            CVPixelBufferUnlockBaseAddress(source,[])
            let fullHost=MacDesktop(),multi=MacDesktop()
            fullHost.video?.enable();multi.video?.enable()
            guard let jpeg=try fullHost.nextFrame(source,now:2700),valid(jpeg),jpeg[16]==1,
                  try multi.nextFrame(surface,now:1000) != nil else {throw WireFailure.transport}
            for n in 0..<22 { _=try multi.nextFrame(nil,now:UInt32(1500+50*n)) }
            var composite=output,bytes=0,areaSent=0
            for i in 0..<count {
                guard let part=try multi.nextFrame(i==0 ? source : nil,now:UInt32(2700+17*i)),
                      valid(part),part[16]==2,let image=CIImage(data:part.dropFirst(18)) else {throw WireFailure.transport}
                let x=word(part,8),y=word(part,10),w=word(part,12),h=word(part,14)
                let origin=CGAffineTransform(translationX:CGFloat(x),y:CGFloat(ch-y-h))
                composite=image.transformed(by:origin).composited(over:composite)
                bytes+=part.count;areaSent+=w*h
                if count==4 {try part.write(to:dir.appendingPathComponent("four-"+String(i)+".rrd"))}
            }
            let quiet=try multi.nextFrame(nil,now:2870)
            check(quiet==nil && areaSent<=8192 && bytes*100<jpeg.count,
                  "Separated changes avoid a full 4K repaint and drain once, count "+String(count))
            let exact=pixels(composite,area)==pixels(CIImage(cvPixelBuffer:source),area)
            check(exact,"All pixels match after sparse 4K updates, count "+String(count))
            multiStats.append(["regions":count,"wholeJPEGBytes":jpeg.count,"patchPNGBytes":bytes,
                "patchPixels":areaSent,"displayPixels":cw*ch,"exact":exact,
                "source":"Separated marks on settled 4K typography with no new capture during drain"])
        }
        let held=try host.nextFrame(surface,now:2700)
        check(held==nil,"Identical 4K samples stop sending after refinement")
        let mouse=try scene(0,pointer:true)
        guard let patch=try host.nextFrame(mouse,now:2720) else {throw WireFailure.transport}
        check(valid(patch) && patch[16]==2 && word(patch,8)==96 && word(patch,10)==80 &&
              word(patch,12)==32 && word(patch,14)==32 && patch.count<full.count/20,
              "A 22 by 19 change sends one aligned lossless patch in the upper-left quadrant")
        let tile=CIImage(data:patch.dropFirst(18))!
        let target=CGRect(x:96,y:ch-112,width:32,height:32)
        check(meanError(pixels(tile,tile.extent),pixels(CIImage(cvPixelBuffer:mouse),target))<1,
              "Core Image lower-left crop maps to top-left pointer coordinates")
        host.video?.delay=145
        let motion=try scene(8)
        guard let preview=try host.nextFrame(motion,now:2740) else {throw WireFailure.transport}
        let pressure=try host.nextFrame(surface,now:2790) ?? preview
        check(valid(pressure) && pressure[17]==1 && word(pressure,4)==cw,
              "Congestion uses one scaled motion frame without changing the canvas size")
        guard let restored=try host.nextFrame(nil,now:3030) else {throw WireFailure.transport}
        check(valid(restored) && restored[17]==0 && word(restored,12)==cw && word(restored,14)==ch,
              "Capture inactivity restores the full picture without another desktop event")
        var bad=patch;bad[8]=255
        check(!valid(bad),"Reject a patch past the right edge before decoding")
        bad=patch;bad[16]=1
        check(!valid(bad),"Reject a mismatched image signature")
        bad=full;bad[17]=1
        check(!valid(bad),"Reject a motion preview with wrong physical dimensions")
        var videoResults=[[String:Any]]()
        let sources=[surface,motion,try scene(16),try scene(24)]
        for (mode,codec) in [("avc",3),("both",4)] {
            let demo=MacDesktop()
            let option=VideoChannel.option(mode)!
            check(demo.video?.negotiate(option)==false,"Ignore codec before detail negotiation "+mode)
            demo.video?.enable()
            guard demo.video?.negotiate(option)==true, demo.video?.negotiate(option)==false,
                  try demo.nextFrame(surface,now:10) != nil,
                  try demo.nextFrame(motion,now:30) != nil else {throw WireFailure.transport}
            let start=Wire.now
            var bytes=0,first=0,n=0,actual=0
            for i in 0..<32 {
                let picture=try autoreleasepool {try demo.nextFrame(sources[(i+2)%4],now:UInt32(50+17*i))}
                guard let part=picture,valid(part),word(part,4)==cw,word(part,6)==ch else {throw WireFailure.transport}
                if i==0 && part[16]==1 {break} // no suitable hardware on this machine
                if i==0 {actual=Int(part[16]); first=part.count}
                guard (actual==codec || actual==3), Int(part[16])==actual,
                      i>0 || part[17]==1 else {throw WireFailure.transport}
                if i<3 {try part.write(to:dir.appendingPathComponent(mode+"-"+String(i)+".rrd"))}
                bytes+=part.count; n+=1
            }
            let elapsed=Wire.now-start
            if n>0 {
                check(n==32 && bytes<full.count*n,"4K motion uses bounded inter-frame video "+mode)
                guard let crisp=try demo.nextFrame(nil,now:820) else {throw WireFailure.transport}
                check(crisp[16]==1 && crisp[17]==0 && word(crisp,12)==cw,
                      "Original resolution is refreshed when motion ends "+mode)
            } else {
                check(demo.video?.detail==true,"Hardware unavailable retains detail stills "+mode)
            }
            videoResults.append(["mode":mode,"codec":actual,"frames":n,"bytes":bytes,"firstBytes":first,
                                 "seconds":elapsed,"source":"synthetic 4K typography translated 8 pixels per step"])
            guard demo.video?.negotiate(VideoChannel.option("image")!)==true,
                  let fallback=try demo.nextFrame(nil,now:835) else {throw WireFailure.transport}
            check(fallback[16]==1 && fallback[17]==0 && demo.video?.negotiate(option)==false,
                  "Viewer decoder fallback repaints even if capture is idle "+mode)
        }
        func panel(_ delta:Int) throws -> CVPixelBuffer {
            let a=try scene(0), b=try scene(delta)
            guard CVPixelBufferLockBaseAddress(a,[])==0,CVPixelBufferLockBaseAddress(b,.readOnly)==0 else {throw WireFailure.transport}
            defer {CVPixelBufferUnlockBaseAddress(b,.readOnly);CVPixelBufferUnlockBaseAddress(a,[])}
            for r in 256..<800 {
                let x=1280*4
                memcpy(CVPixelBufferGetBaseAddress(a)!.advanced(by:r*CVPixelBufferGetBytesPerRow(a)+x),
                       CVPixelBufferGetBaseAddress(b)!.advanced(by:r*CVPixelBufferGetBytesPerRow(b)+x),960*4)
            }
            return a
        }
        var paneStats=[[String:Any]]()
        do {
            let paneSources=try [8,16,24,32].map(panel)
            for kind in ["avc","both"] {
                let p=MacDesktop()
                check(p.video?.negotiate(VideoChannel.clipRequest)==false,"No clipped video before detail "+kind)
                p.video?.enable()
                guard p.video?.negotiate(VideoChannel.clipRequest)==true,p.video?.clips==true,
                      p.video?.negotiate(VideoChannel.option(kind)!)==true,
                      try p.nextFrame(surface,now:1000) != nil else {throw WireFailure.transport}
                var sent=0,total=0,frames=0,actual=0
                for j in 0..<33 {
                    guard let f=try p.nextFrame(paneSources[j%4],now:UInt32(3000+17*j)) else {throw WireFailure.transport}
                    if j==0 {continue}
                    if j==1 && f[16]==1 {break}
                    guard valid(f),word(f,4)==cw,word(f,6)==ch,word(f,8)==1280,word(f,10)==256,
                          word(f,12)==960,word(f,14)==544,f[16]>=3,f[17]&2 != 0,
                          j>1 || f[17]==3 else {throw WireFailure.transport}
                    if j<=3 {try f.write(to:dir.appendingPathComponent("pane-"+kind+"-"+String(j-1)+".rrd"))}
                    sent+=f.count;total+=word(f,12)*word(f,14);frames+=1;actual=Int(f[16])
                }
                if frames==0 {continue}
                check(frames==32 && total==960*544*32,"Bounded 4K clip through 32 pictures "+kind)
                guard let f=try p.nextFrame(nil,now:3800) else {throw WireFailure.transport}
                check(valid(f) && f[16]==1 && word(f,8)==1280 && word(f,10)==256 && word(f,12)==960 &&
                      word(f,14)==544,"Pane-only still recovery "+kind)
                try f.write(to:dir.appendingPathComponent("pane-"+kind+"-stop.rrd"))
                paneStats.append(["mode":kind,"codec":actual,"frames":frames,"encodedPixels":total,
                     "canvasPixels":cw*ch*frames,"bytes":sent,"refreshBytes":f.count,
                     "source":"960 x 544 moving typography in a stationary 3840 x 2160 desktop"])
            }
        }
        var pairedStats=[[String:Any]](),multiPaneStats=[[String:Any]](),startupStats=[[String:Any]]()
        do {
            let clear=try [8,16,24,32].map(panel)
            let marked=try [8,16,24,32].map(panel)
            for m in marked {
                guard CVPixelBufferLockBaseAddress(m,[])==0 else {throw WireFailure.transport}
                let raw=CVPixelBufferGetBaseAddress(m)!
                for j in 1648..<1668 {
                    let row=raw.advanced(by:j*CVPixelBufferGetBytesPerRow(m)).assumingMemoryBound(to:UInt32.self)
                    for x in 3356..<3374 {row[x]=0xffa2de79}
                }
                CVPixelBufferUnlockBaseAddress(m,[])
            }
            for kind in ["avc","both"] where paneStats.contains(where:{$0["mode"] as? String==kind}) {
                let p=MacDesktop();p.video?.enable()
                guard p.video?.negotiate(VideoChannel.clipRequest)==true,
                      p.video?.negotiate(VideoChannel.option(kind)!)==true,
                      try p.nextFrame(surface,now:1000) != nil else {throw WireFailure.transport}
                var bytes=0,pictures=0,patches=0,keys=0
                for j in 0...72 {
                    let source=(j/12)%2==1 ? marked:clear
                    let t=UInt32(3000+17*j)
                    guard var packet=try p.nextFrame(source[j%4],now:t) else {throw WireFailure.transport}
                    if j==0 {continue}
                    if j%12==0 {
                        guard valid(packet),packet[16]==2,word(packet,8)==3344,word(packet,10)==1648,
                              word(packet,12)==32,word(packet,14)==32 else {throw WireFailure.transport}
                        patches+=1;bytes+=packet.count
                        if j<=24 {try packet.write(to:dir.appendingPathComponent("mark-"+kind+"-"+String(patches)+".rrd"))}
                        guard let next=try p.spareFrame(now:t+3),try p.spareFrame(now:t+4)==nil else {throw WireFailure.transport}
                        packet=next
                    }
                    guard valid(packet),packet[16]>=3,packet[17]&2 != 0,word(packet,8)==1280,word(packet,10)==256,
                          word(packet,12)==960,word(packet,14)==544 else {throw WireFailure.transport}
                    pictures+=1;bytes+=packet.count
                    if packet[17]&1 != 0 {keys+=1}
                }
                guard let stop=try p.nextFrame(nil,now:4650) else {throw WireFailure.transport}
                check(pictures==72 && patches==6 && keys>=1 && keys<=4 &&
                    valid(stop) && stop[16]==1 && word(stop,12)==960 && word(stop,14)==544,
                    "4K updates keep the clipped movie and all six notification changes "+kind)
                pairedStats.append(["mode":kind,"frames":pictures,"keys":keys,"marks":patches,"bytes":bytes,
                    "refreshBytes":stop.count,"source":"4K 960 x 544 motion with 18 x 20 blink every 12 frames and a 3 ms spare credit"])
            }
            // Add one distant mark at a time. Each picture, including a small
            // PNG, uses its own simulated send credit. No wall clock assumptions.
            for (index,origin) in [(84,48),(304,1936)].enumerated() {
                let count=index+2
                for m in marked {
                    guard CVPixelBufferLockBaseAddress(m,[])==0 else {throw WireFailure.transport}
                    let raw=CVPixelBufferGetBaseAddress(m)!
                    for y in origin.1..<(origin.1+20) {
                        let row=raw.advanced(by:y*CVPixelBufferGetBytesPerRow(m)).assumingMemoryBound(to:UInt32.self)
                        for x in origin.0..<(origin.0+18) {row[x]=0xffa2de79}
                    }
                    CVPixelBufferUnlockBaseAddress(m,[])
                }
                for onStart in [false,true] {
                    for kind in ["avc","both"] where paneStats.contains(where:{$0["mode"] as? String==kind}) {
                        let p=MacDesktop();p.video?.enable()
                        guard p.video?.negotiate(VideoChannel.clipRequest)==true,
                              p.video?.negotiate(VideoChannel.option(kind)!)==true,
                              try p.nextFrame(surface,now:1000) != nil else {throw WireFailure.transport}
                        var bytes=0,frames=0,marks=0,keys=0,first=0
                        let expected=Set([3344,80,304].prefix(count))
                        for j in 0...72 {
                            let show=onStart ? j==0:(j/12)%2==1
                            let source=show ? marked:clear
                            let t=UInt32(3000+17*j)
                            guard var packet=try p.nextFrame(source[j%4],now:t) else {throw WireFailure.transport}
                            if j==0 && !onStart {continue}
                            var seen=Set<Int>()
                            let changed=onStart ? j<2:j%12==0
                            let extra=changed ? count:0
                            for slot in 0...extra {
                                if slot>0 {
                                    guard let more=try p.spareFrame(now:t+UInt32(slot*3)) else {throw WireFailure.transport}
                                    packet=more
                                }
                                guard valid(packet) else {throw WireFailure.transport}
                                bytes+=packet.count
                                let x=Int(word(packet,8))
                                if onStart && j==0 && slot==0 {
                                    guard packet[16]==1,x==1280,word(packet,10)==256,
                                          word(packet,12)==960,word(packet,14)==544 else {throw WireFailure.transport}
                                    first=packet.count
                                    if count==3 {try packet.write(to:dir.appendingPathComponent("start-\(kind).rrd"))}
                                } else if packet[16]==2 {
                                    guard expected.contains(x),seen.insert(x).inserted,
                                          word(packet,12)==32,word(packet,14)==32 else {throw WireFailure.transport}
                                    marks+=1
                                    if !onStart && count==3 && j<=24 {
                                        try packet.write(to:dir.appendingPathComponent("multi-\(kind)-\(j/12)-\(x).rrd"))
                                    }
                                } else {
                                    guard packet[16]>=3,packet[17]&2 != 0,x==1280,word(packet,10)==256,
                                          word(packet,12)==960,word(packet,14)==544 else {throw WireFailure.transport}
                                    frames+=1
                                    if packet[17]&1 != 0 {keys+=1}
                                }
                            }
                            guard seen.count==extra,try p.spareFrame(now:t+12)==nil else {throw WireFailure.transport}
                        }
                        guard let stop=try p.nextFrame(nil,now:4650) else {throw WireFailure.transport}
                        check(frames==72 && marks==(onStart ? 2:6)*count && (1...4).contains(keys) && valid(stop) &&
                              stop[16]==1 && word(stop,12)==960 && word(stop,14)==544,
                              "4K keeps 960 x 544 with \(count) markers at "+(onStart ? "startup ":"playback ")+kind)
                        var row:[String:Any]=["mode":kind,"frames":frames,"marks":marks,"locations":count,
                            "encodedPixels":frames*960*544,"bytes":bytes,"keys":keys,"refreshBytes":stop.count]
                        if onStart {
                            row["firstJPEGBytes"]=first
                            row["source"]="Synthetic 4K, 18 x 20 marks on first picture only, 3 ms per additional send credit"
                            startupStats.append(row)
                        } else {
                            row["source"]="Synthetic 4K, 18 x 20 marks every 12 frames, 3 ms per additional send credit"
                            multiPaneStats.append(row)
                        }
                    }
                }
            }
        }
        // A one-frame desktop change should not keep a small movie full-screen.
        // Check every background PNG against its source, never a live desktop.
        var recoveryStats=[[String:Any]]()
        do {
            let frames=try [8,16,24,32].map(panel)
            let wide=try scene(40)
            let movie=CGRect(x:1280,y:ch-256-544,width:960,height:544)
            for kind in ["avc","both"] where paneStats.contains(where:{$0["mode"] as? String==kind}) {
                let p=MacDesktop();p.video?.enable()
                guard p.video?.negotiate(VideoChannel.clipRequest)==true,
                      p.video?.negotiate(VideoChannel.option(kind)!)==true,
                      try p.nextFrame(surface,now:1000) != nil else {throw WireFailure.transport}
                var tiles=[CGRect](),refilled=0,refillBytes=0,backAt=0,lastRepair=0,large=0,narrow=0
                var bytes=0,videoKeys=0
                for j in 0...112 {
                    let t=UInt32(3000+17*j)
                    let next=try autoreleasepool {try p.nextFrame(j==12 ? wide:frames[j%4],now:t)}
                    guard let packet=next,valid(packet) else {throw WireFailure.transport}
                    if j==0 {continue}
                    guard packet[16]>=3 else {throw WireFailure.transport}
                    let crop=packet[17]&2 != 0,key=packet[17]&1 != 0
                    if key {videoKeys+=1}
                    if j<=72 {bytes+=packet.count}
                    if crop {
                        guard word(packet,8)==1280,word(packet,10)==256,
                              word(packet,12)==960,word(packet,14)==544 else {throw WireFailure.transport}
                        if j<=72 {narrow+=1}
                        if j>12 && backAt==0 {
                            guard key else {throw WireFailure.transport}
                            backAt=j
                        }
                    } else {
                        guard word(packet,12)==cw,word(packet,14)==ch,j>=12,backAt==0 else {throw WireFailure.transport}
                        large+=1
                    }
                    if j==13 {
                        try packet.write(to:dir.appendingPathComponent("repair-\(kind)-return.rrd"))
                    }
                    if j==12 || j==backAt || (backAt>0 && j==backAt+1) {
                        let name=j==12 ? "wide":j==backAt ? "crop":"delta"
                        if j==12 && !key {throw WireFailure.transport}
                        try packet.write(to:dir.appendingPathComponent("repair-\(kind)-\(name).rrd"))
                    }
                    guard let update=try p.spareFrame(now:t+3) else {continue}
                    guard backAt>0,valid(update),update[16]==2,update.count<=65536+18,
                          try p.spareFrame(now:t+4)==nil,
                          let patch=CIImage(data:update.dropFirst(18)) else {throw WireFailure.transport}
                    let x=word(update,8),y=word(update,10),w=word(update,12),h=word(update,14)
                    let rect=CGRect(x:x,y:ch-y-h,width:w,height:h)
                    guard !rect.intersects(movie),!tiles.contains(where:{$0.intersects(rect)}),
                          pixels(raw,rect)==pixels(patch,CGRect(x:0,y:0,width:w,height:h)) else {throw WireFailure.transport}
                    if tiles.isEmpty {try update.write(to:dir.appendingPathComponent("repair-\(kind)-piece.rrd"))}
                    if x==0 && y+h==ch && w>=640 && h>=128 {
                        try update.write(to:dir.appendingPathComponent("repair-\(kind)-bottom.rrd"))
                    }
                    tiles.append(rect);refilled+=w*h;refillBytes+=update.count;lastRepair=j
                }
                guard let final=try p.nextFrame(nil,now:5400) else {throw WireFailure.transport}
                check(backAt==38 && large==26 && narrow==46 && videoKeys==3,
                      "4K full change returns to a clipped key frame after a stable region "+kind)
                check(refilled==cw*ch-960*544 && tiles.count==62 && lastRepair<112,
                      "Every background pixel outside the movie restored once while it plays "+kind)
                check(valid(final) && final[16]==1 && word(final,12)==960 && word(final,14)==544,
                      "Only the recovered movie refreshes on stop "+kind)
                recoveryStats.append(["mode":kind,"framesCompared":72,"fullFrames":large,"clipFrames":narrow,
                    "firstNewClip":backAt,"mainBytes72":bytes,"keyFrames112":videoKeys,
                    "repairBytes112":refillBytes,"repairTiles":tiles.count,"lastRepairFrame":lastRepair,
                    "repairedPixels":refilled,"exactOutside":true,"refreshBytes":final.count,
                    "source":"4K, full change on frame 12, 112 frames at 17 ms, 3 ms spare credits"])
            }
        }
        let stats:[String:Any]=["afterFullChange":recoveryStats,"multipleBesideVideo":multiPaneStats,"marksAtStartup":startupStats,"paired":pairedStats,"pane":paneStats,"multiple":multiStats,"active":activeStats,"sparse":sparseStats,"mixed":mixedStats,"motion":videoResults,"baselineRGBError":before,"nativeRGBError":firstError,"settledRGBError":after,
            "baselineBytes":old.count,"firstNativeBytes":full.count,"losslessRefreshBytes":polishBytes,
            "pointerBytes":patch.count,"refinedRows":rows,"width":cw,"height":ch,"samplePixels":Int(sample.width*sample.height)]
        try JSONSerialization.data(withJSONObject:stats,options:[.prettyPrinted,.sortedKeys])
            .write(to:dir.appendingPathComponent("quality.json"),options:.atomic)
        for (name,image) in [("baseline",scaled(CIImage(data:old)!,1.5,area)),("native",native),("settled",output)] {
            let snap=image.cropped(to:sample)
            try context.writePNGRepresentation(of:snap,to:dir.appendingPathComponent(name+".png"),format:.RGBA8,colorSpace:rgb)
        }
        try full.write(to:dir.appendingPathComponent("native.rrd"))
        try patch.write(to:dir.appendingPathComponent("pointer.rrd"))
    }
}
