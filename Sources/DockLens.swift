import Cocoa
import SwiftUI
import ScreenCaptureKit

/// The output is transparent except for a narrow band around the glass.
/// Coordinates include the panel's 8-point transparent margin.
enum DockLens {
    static let inset:CGFloat=8, radius:CGFloat=27, band:CGFloat=9
    static let colorSpace=CGColorSpace(name:CGColorSpace.sRGB)!
    static let format=CGImageAlphaInfo.premultipliedLast.rawValue
    static func render(_ input:CGImage, points:CGSize)->CGImage? {
        let w=input.width,h=input.height
        guard points.width>2*(radius+inset),points.height>2*(radius+inset),w>=2,h>=2,w<=16384,h<=2048,
              let src=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:colorSpace,bitmapInfo:format),
              let dst=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:colorSpace,bitmapInfo:format),
              let raw=src.data,let output=dst.data else{return nil}
        src.draw(input,in:CGRect(x:0,y:0,width:w,height:h))
        let pixels=raw.assumingMemoryBound(to:UInt8.self)
        let out=output.assumingMemoryBound(to:UInt8.self)
        memset(output,0,w*h*4)
        let sx=CGFloat(w)/points.width,sy=CGFloat(h)/points.height
        let r=radius+inset
        let right=points.width-r,bottom=points.height-r
        let skip=Int(ceil((r+1)*sx))
        for y in 0..<h {
            let py=(CGFloat(y)+0.5)/sy
            let dy=py-min(bottom,max(r,py))
            if abs(dy)>radius+1 {continue}
            var x=0
            while x<w {
                if x==skip && abs(dy)<radius-band && w-skip>skip {x=w-skip}
                let px=(CGFloat(x)+0.5)/sx
                let dx=px-min(right,max(r,px))
                let index=(y*w+x)*4
                x+=1
                let distance=sqrt(dx*dx+dy*dy)
                let depth=radius-distance
                guard depth>=0,depth<band else{continue}
                let nx=dx/distance,ny=dy/distance
                let t=1-depth/band
                // A curved surface bends rays toward the interior, most strongly
                // at grazing angles. Blend back to native glass at the inner edge.
                let shift=14*t*t
                let u=max(0,min(CGFloat(w-2),(px-nx*shift)*sx-0.5))
                let v=max(0,min(CGFloat(h-2),(py-ny*shift)*sy-0.5))
                let base=(Int(v)*w+Int(u))*4
                let fx=u.rounded(.down),fy=v.rounded(.down)
                let a=u-fx,b=v-fy
                let light=abs(0.48*nx+0.877*ny)
                let glint=max(0,1-abs(depth-0.65)/0.95)*(0.25+0.51*light*light)
                let shade=max(0,1-abs(depth-2.1)/1.8)*0.19
                let opacity=min(1,depth*sx+0.22)*t*(2-t)*0.93
                for c in 0..<3 {
                    let pos=base+c
                    let first=CGFloat(pixels[pos])*(1-a)+CGFloat(pixels[pos+4])*a
                    let second=CGFloat(pixels[pos+w*4])*(1-a)+CGFloat(pixels[pos+w*4+4])*a
                    let color=(first*(1-b)+second*b)*(1-shade)
                    out[index+c]=UInt8(min(255,max(0,(color+(255-color)*glint)*opacity)))
                }
                out[index+3]=UInt8(255*opacity)
            }
        }
        return dst.makeImage()
    }

    static func crop(frame:CGRect, screen:CGRect)->CGRect {
        CGRect(x:frame.minX-screen.minX,y:screen.maxY-frame.maxY,width:frame.width,height:frame.height)
    }
}

extension DockController {
    @MainActor func updateRim(_ content:SCShareableContent?,token:Int) {
        guard pictures,active,panel.isVisible,!rimBusy,
              UserDefaults.standard.bool(forKey:"dockRefraction"),
              !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency,
              let screen=anchorScreen,screen.frame.contains(panel.frame),
              let number=screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let display=content?.displays.first(where:{$0.displayID==number.uint32Value}),
              let own=content?.applications.first(where:{$0.processID==ProcessInfo.processInfo.processIdentifier}) else{return}
        let frame=panel.frame
        let filter=SCContentFilter(display:display,excludingApplications:[own],exceptingWindows:[])
        let config=SCStreamConfiguration()
        config.sourceRect=DockLens.crop(frame:frame,screen:screen.frame)
        config.width=Int(frame.width*screen.backingScaleFactor)
        config.height=Int(frame.height*screen.backingScaleFactor)
        config.showsCursor=false
        rimBusy=true
        Task { @MainActor in
            defer {rimBusy=false}
            let sample=try? await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config)
            guard active,pictures,panel.isVisible,token==generation,panel.frame==frame else{return}
            let edge=await Task.detached(priority:.userInitiated) {
                sample.flatMap{DockLens.render($0,points:frame.size)}
            }.value
            guard active,pictures,panel.isVisible,token==generation,panel.frame==frame,
                  UserDefaults.standard.bool(forKey:"dockRefraction") else{return}
            model.rim=edge
        }
    }
}
