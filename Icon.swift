import AppKit
let folder = URL(fileURLWithPath:CommandLine.arguments[1], isDirectory:true)
for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let pixels = size * scale
        let image = NSBitmapImageRep(bitmapDataPlanes:nil, pixelsWide:pixels,pixelsHigh:pixels,
                bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,
                bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:image)
        let ctx = NSGraphicsContext.current!.cgContext
        ctx.scaleBy(x:CGFloat(pixels)/1024,y:CGFloat(pixels)/1024)
        let base = NSBezierPath(roundedRect:NSRect(x:94,y:94,width:836,height:836),xRadius:187,yRadius:187)
        let top = NSColor(srgbRed:0.04,green:0.7,blue:0.72,alpha:1)
        let dark = NSColor(srgbRed:0.02,green:0.13,blue:0.32,alpha:1)
        NSGradient(starting:dark,ending:top)!.draw(in:base,angle:62)
        NSColor.white.withAlphaComponent(0.32).setStroke()
        base.lineWidth = 5; base.stroke()
        for (i,h) in [108,244,396,294,164,242,108].enumerated() {
            let x = 512 + (i-3)*88
            let b = NSBezierPath(roundedRect:NSRect(x:x-27,y:585-h/2,width:54,height:h),xRadius:27,yRadius:27)
            NSColor.white.setFill(); b.fill()
        }
        let book = NSBezierPath()
        book.move(to:NSPoint(x:246,y:363))
        book.curve(to:NSPoint(x:512,y:263),controlPoint1:NSPoint(x:343,y:363),controlPoint2:NSPoint(x:445,y:321))
        book.curve(to:NSPoint(x:778,y:363),controlPoint1:NSPoint(x:579,y:321),controlPoint2:NSPoint(x:681,y:363))
        book.lineWidth = 49; book.lineJoinStyle = .round; book.lineCapStyle = .round
        NSColor(srgbRed:0.45,green:1,blue:0.89,alpha:1).setStroke(); book.stroke()
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try image.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent(name))
    }
}
