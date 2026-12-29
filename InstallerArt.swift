// Finder displays this multi-resolution background behind its own draggable icons.
import AppKit

let output = URL(fileURLWithPath:CommandLine.arguments[1])
let product = NSImage(contentsOfFile: CommandLine.arguments[2])!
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
    NSGradient(starting:rgb(0x16151f),ending:rgb(0x242033))!.draw(in:all,angle:87)
    let header = NSRect(x:0,y:286,width:660,height:122)
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(rect:header).addClip()
    rgb(0x07070b).setFill()
    header.fill()
    let h = 375 * product.size.height / product.size.width
    g.imageInterpolation = .high
    product.draw(in:NSRect(x:291,y:header.midY-h/2,width:375,height:h))
    NSGradient(starting:rgb(0x07070b),ending:rgb(0x07070b,0))!.draw(in:NSRect(x:290,y:286,width:145,height:122),angle:0)
    NSGraphicsContext.restoreGraphicsState()
    text("Remote Rium",at:38,341,size:29,color:.white,weight:.bold)
    text("앱을 응용 프로그램 폴더로 드래그하세요.",at:39,312,size:14,color:rgb(0xe1d7f4))
    let arrow = NSBezierPath()
    arrow.move(to:NSPoint(x:278,y:193))
    arrow.line(to:NSPoint(x:380,y:193))
    arrow.move(to:NSPoint(x:362,y:211))
    arrow.line(to:NSPoint(x:380,y:193))
    arrow.line(to:NSPoint(x:362,y:175))
    arrow.lineWidth = 4
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    rgb(0xc4a4ff).setStroke()
    arrow.stroke()
    rgb(0xffffff,0.105).setFill()
    NSRect(x:39,y:69,width:582,height:1).fill()
    text("복사가 끝나면 응용 프로그램에서 Remote Rium을 여세요.",at:330,28,size:14,
         color:rgb(0xdcd6e8),weight:.medium,center:true)
    NSGraphicsContext.restoreGraphicsState()
    rep.size = NSSize(width:width,height:height)
    layers.append(rep)
}
let result = NSBitmapImageRep.representationOfImageReps(in:layers,using:.tiff,properties:[.compressionMethod:NSBitmapImageRep.TIFFCompression.lzw.rawValue])!
try result.write(to:output,options:.withoutOverwriting)
