// Finder displays this multi-resolution background behind its own draggable icons.
import AppKit

let output = URL(fileURLWithPath:CommandLine.arguments[1])
let width = 660, height = 408
func rgb(_ rgb:Int, _ alpha:CGFloat = 1) -> NSColor {
    NSColor(srgbRed:CGFloat(rgb>>16)/255, green:CGFloat((rgb>>8)&255)/255, blue:CGFloat(rgb&255)/255, alpha:alpha)
}
func text(_ string:String, at x:CGFloat, _ y:CGFloat, size:CGFloat, color:NSColor, weight:NSFont.Weight = .medium, center:Bool = false) {
    let style:[NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:size,weight:weight),.foregroundColor:color,
        .kern: -size * 0.018]
    let t = string as NSString
    t.draw(at:NSPoint(x:center ? x - t.size(withAttributes:style).width/2 : x,y:y),withAttributes:style)
}
var layers = [NSImageRep]()
for scale in [1,2] {
    let rep = NSBitmapImageRep(bitmapDataPlanes:nil, pixelsWide:width*scale, pixelsHigh:height*scale,
        bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    NSGraphicsContext.saveGraphicsState()
    let g = NSGraphicsContext(bitmapImageRep:rep)!
    NSGraphicsContext.current = g
    g.cgContext.scaleBy(x:CGFloat(scale),y:CGFloat(scale))
    let all = NSRect(x:0,y:0,width:width,height:height)
    NSGradient(starting:rgb(0xffffff),ending:rgb(0xeaf2fc))!.draw(in:all,angle:90)
    text("Remote Rium",at:330,331,size:26,color:rgb(0x1d1d1f),weight:.semibold,center:true)
    text("앱을 응용 프로그램 폴더로 드래그하세요.",at:330,299,size:15,
         color:rgb(0x515865),weight:.regular,center:true)
    let arrow = NSBezierPath()
    arrow.move(to:NSPoint(x:278,y:193))
    arrow.line(to:NSPoint(x:380,y:193))
    arrow.move(to:NSPoint(x:362,y:211))
    arrow.line(to:NSPoint(x:380,y:193))
    arrow.line(to:NSPoint(x:362,y:175))
    arrow.lineWidth = 4
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    rgb(0x0876e5).setStroke()
    arrow.stroke()
    rgb(0x192d43,0.1).setFill()
    NSRect(x:39,y:69,width:582,height:1).fill()
    text("복사가 끝나면 응용 프로그램에서 Remote Rium을 여세요.",at:330,28,size:14,
         color:rgb(0x545961),weight:.regular,center:true)
    NSGraphicsContext.restoreGraphicsState()
    rep.size = NSSize(width:width,height:height)
    layers.append(rep)
}
let result = NSBitmapImageRep.representationOfImageReps(in:layers,using:.tiff,properties:[.compressionMethod:NSBitmapImageRep.TIFFCompression.lzw.rawValue])!
try result.write(to:output,options:.withoutOverwriting)
