import AppKit
let out=URL(fileURLWithPath:CommandLine.arguments[1])
for base in [16,32,128,256,512] {
    for scale in [1,2] {
        let n=base*scale
        if n>512 {continue}
        let image=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        let gc=NSGraphicsContext(bitmapImageRep:image)!
        NSGraphicsContext.current=gc
        gc.cgContext.scaleBy(x:CGFloat(n)/1024,y:CGFloat(n)/1024)
        let rect=NSRect(x:88,y:88,width:848,height:848)
        let outline=NSBezierPath(roundedRect:rect,xRadius:194,yRadius:194)
        NSGradient(colors:[NSColor(srgbRed:0.11,green:0.13,blue:0.21,alpha:1),.black])!.draw(in:outline,angle:-75)
        NSColor.white.withAlphaComponent(0.25).setStroke();outline.lineWidth=7;outline.stroke()
        let bar=NSBezierPath(roundedRect:NSRect(x:186,y:384,width:652,height:256),xRadius:120,yRadius:120)
        NSGradient(colors:[NSColor(srgbRed:0.57,green:1,blue:0.82,alpha:1),NSColor(srgbRed:0.34,green:0.59,blue:1,alpha:1)])!.draw(in:bar,angle:5)
        NSColor.black.setFill()
        NSBezierPath(roundedRect:NSRect(x:329,y:466,width:366,height:200),xRadius:56,yRadius:56).fill()
        NSColor.white.withAlphaComponent(0.92).setFill()
        NSBezierPath(ovalIn:NSRect(x:486,y:521,width:52,height:52)).fill()
        NSGraphicsContext.restoreGraphicsState()
        let filename="icon_\(base)x\(base)"+(scale==1 ? "":"@2x")+".png"
        try image.representation(using:.png,properties:[:])!.write(to:out.appendingPathComponent(filename))
    }
}
