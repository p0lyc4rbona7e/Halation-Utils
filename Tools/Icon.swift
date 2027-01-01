import Cocoa
let _=NSApplication.shared
let icon=NSImage(size:NSSize(width:1024,height:1024))
icon.lockFocus()
let base=NSBezierPath(roundedRect:NSRect(x:84,y:84,width:856,height:856),xRadius:206,yRadius:206)
NSGradient(colors:[NSColor(calibratedRed:0.06,green:0.04,blue:0.12,alpha:1),NSColor(calibratedRed:0.19,green:0.1,blue:0.22,alpha:1)])!.draw(in:base,angle:70)
base.addClip()
for (radius,width,alpha) in [(304.0,6.0,0.7),(209.0,26.0,1.0)] {
    for blur in [105,42,12,0] {
        NSGraphicsContext.saveGraphicsState()
        let shadow=NSShadow()
        shadow.shadowColor=NSColor(calibratedRed:1,green:0.22,blue:0.06,alpha:1)
        shadow.shadowBlurRadius=CGFloat(blur);shadow.shadowOffset = .zero;shadow.set()
        let path=NSBezierPath(ovalIn:NSRect(x:512-radius,y:512-radius,width:radius*2,height:radius*2))
        path.lineWidth=width
        NSColor(calibratedRed:1,green:0.86,blue:0.64,alpha:alpha).setStroke()
        path.stroke()
        NSGraphicsContext.restoreGraphicsState()
    }
}
icon.unlockFocus()
let dir="build/App.iconset"
try FileManager.default.createDirectory(atPath:dir,withIntermediateDirectories:true)
for n in [16,32,128,256,512] {
for scale in [1,2] {
let size=n*scale
let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:size,pixelsHigh:size,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:rep)
icon.draw(in:NSRect(x:0,y:0,width:size,height:size))
NSGraphicsContext.restoreGraphicsState()
try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"\(dir)/icon_\(n)x\(n)\(scale==2 ? "@2x":"").png"))
}}
