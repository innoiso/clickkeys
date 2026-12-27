import AppKit

func color(_ n: Int) -> NSColor {
    NSColor(srgbRed:CGFloat(n >> 16)/255, green:CGFloat((n >> 8) & 255)/255, blue:CGFloat(n & 255)/255, alpha:1)
}
func rounded(_ rect:NSRect, _ r:CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect:rect,xRadius:r,yRadius:r)
}
func draw() {
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.32)
    shadow.shadowOffset = NSSize(width:0,height:-17)
    shadow.shadowBlurRadius = 27
    shadow.set()
    color(0x152e91).setFill()
    rounded(NSRect(x:99,y:99,width:826,height:826),187).fill()
    NSGraphicsContext.restoreGraphicsState()
    let base = rounded(NSRect(x:100,y:100,width:824,height:824),186)
    NSGradient(starting:color(0x233995),ending:color(0x7899ff))?.draw(in:base,angle:100)
    let top = rounded(NSRect(x:115,y:154,width:794,height:759),175)
    NSGradient(colors:[color(0x284fe2),color(0x4169f1),color(0x82b4ff)])?.draw(in:top,angle:75)
    NSColor.white.withAlphaComponent(0.36).setStroke()
    top.lineWidth=6
    top.stroke()
    let command=NSBezierPath()
    let cx:CGFloat=459, cy:CGFloat=570, mid:CGFloat=104, r:CGFloat=65
    command.move(to:.init(x:cx-mid,y:cy+mid))
    command.line(to:.init(x:cx+mid+r,y:cy+mid))
    command.appendArc(withCenter:.init(x:cx+mid+r,y:cy+mid+r),radius:r,startAngle:-90,endAngle:180,clockwise:false)
    command.line(to:.init(x:cx+mid,y:cy-mid-r))
    command.appendArc(withCenter:.init(x:cx+mid+r,y:cy-mid-r),radius:r,startAngle:180,endAngle:450,clockwise:false)
    command.line(to:.init(x:cx-mid-r,y:cy-mid))
    command.appendArc(withCenter:.init(x:cx-mid-r,y:cy-mid-r),radius:r,startAngle:90,endAngle:360,clockwise:false)
    command.line(to:.init(x:cx-mid,y:cy+mid+r))
    command.appendArc(withCenter:.init(x:cx-mid-r,y:cy+mid+r),radius:r,startAngle:0,endAngle:270,clockwise:false)
    command.close()
    command.lineJoinStyle = .round
    command.lineCapStyle = .round
    command.lineWidth = 63
    NSGraphicsContext.saveGraphicsState()
    shadow.shadowColor=color(0x112f9e).withAlphaComponent(0.5)
    shadow.shadowOffset=NSSize(width:0,height:-8)
    shadow.shadowBlurRadius=14
    shadow.set()
    NSColor.white.setStroke()
    command.stroke()
    NSGraphicsContext.restoreGraphicsState()
    let cursor=NSBezierPath()
    cursor.move(to:NSPoint(x:542,y:522))
    for p in [(891,347),(779,313),(850,187),(745,131),(675,263),(590,174)] {
        cursor.line(to:NSPoint(x:p.0,y:p.1))
    }
    cursor.close()
    cursor.lineJoinStyle = .round
    cursor.lineWidth = 52
    NSGraphicsContext.saveGraphicsState()
    shadow.shadowOffset = NSSize(width:0,height:-10)
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.29)
    shadow.set()
    color(0x112552).setStroke()
    cursor.stroke()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting:color(0x55e2d1),ending:color(0xbcffec))?.draw(in:cursor,angle:60)
}
let directory = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
for base in [16,32,128,256,512] {
    for scale in [1,2] {
        let pixels=base*scale
        let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:pixels,pixelsHigh:pixels,
                                 bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,
                                 colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let ctx=NSGraphicsContext(bitmapImageRep:rep)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current=ctx
        ctx.cgContext.scaleBy(x:CGFloat(pixels)/1024,y:CGFloat(pixels)/1024)
        draw()
        NSGraphicsContext.restoreGraphicsState()
        let file="icon_\(base)x\(base)" + (scale == 2 ? "@2x" : "") + ".png"
        try rep.representation(using:.png,properties:[:])!.write(to:directory.appendingPathComponent(file))
    }
}
