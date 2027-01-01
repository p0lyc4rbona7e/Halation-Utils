import SwiftUI
import ImageIO
import UniformTypeIdentifiers

enum Thumbnails {
    static let cache:NSCache<NSURL,NSImage> = {
        let store = NSCache<NSURL,NSImage>()
        store.countLimit = 128
        return store
    }()
    static func read(_ url:URL) -> NSImage? {
        guard UTType(filenameExtension:url.pathExtension)?.conforms(to:.image) == true else { return nil }
        if let cached = cache.object(forKey:url as NSURL) { return cached }
        let options:[CFString:Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceCreateThumbnailWithTransform:true,
            kCGImageSourceThumbnailMaxPixelSize:180,
            kCGImageSourceShouldCacheImmediately:true
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL,nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary) else { return nil }
        let image = NSImage(cgImage:cg,size:NSSize(width:cg.width,height:cg.height))
        cache.setObject(image,forKey:url as NSURL)
        return image
    }
}
struct FilePreview:View {
    let file:URL
    let size:CGFloat
    @AppStorage("filePreviews") private var previews = true
    @State private var thumb:NSImage?
    var body:some View {
        Group {
            if previews, let image = thumb ?? Thumbnails.cache.object(forKey:file as NSURL) {
                Image(nsImage:image).resizable().scaledToFill()
                    .frame(width:size,height:size)
                    .clipShape(RoundedRectangle(cornerRadius:size*0.19,style:.continuous))
                    .overlay(RoundedRectangle(cornerRadius:size*0.19,style:.continuous).strokeBorder(.white.opacity(0.22),lineWidth:0.7))
            } else {
                Image(nsImage:NSWorkspace.shared.icon(forFile:file.path)).resizable().frame(width:size,height:size)
            }
        }.task(id:previews ? file : nil) {
            guard previews else { return }
            let url = file
            await Task.detached(priority:.utility) { _ = Thumbnails.read(url) }.value
            if !Task.isCancelled { thumb = Thumbnails.cache.object(forKey:url as NSURL) }
        }
    }
}

// Both endpoints use a single cover, so the actual artwork follows the arc.
struct FloatingCover:View, Animatable {
    let image:NSImage?
    let bar:CGFloat
    let gap:CGFloat
    let playing:Bool
    let compact:Bool
    let style:OpenLayout
    let openWidth:CGFloat
    var fileOffset:CGFloat
    var progress:CGFloat
    var animatableData:AnimatablePair<CGFloat,CGFloat> {
        get { .init(progress,fileOffset) }
        set { progress = newValue.first; fileOffset = newValue.second }
    }
    @AppStorage("driftingCover") private var drifting = true
    @Environment(\.accessibilityReduceMotion) var reduced
    var body:some View {
        let small = min(21,bar-5)
        let p = progress
        let bend = sin(p * .pi)
        let cx = -gap/2 - 25 - fileOffset + small/2
        let x = cx + (-openWidth/2+style.inset+style.art/2-cx)*p - 6*bend
        let y = bar/2 + (bar/2+style.row/2+(style == .side ? 4 : 0))*p - 4*bend
        TimelineView(.animation(minimumInterval:1/30,paused:reduced || !drifting || !playing || image == nil)) { time in
            let phase = time.date.timeIntervalSinceReferenceDate * 1.52
            let drift = reduced || !drifting || !playing || image == nil ? 0.0 : 0.55 + 0.9*p
            Cover(image:image,size:small+(style.art-small)*p)
                .modifier(PulseArt(playing:playing && image != nil))
                .rotationEffect(.degrees(-4*bend + drift*sin(phase*0.7)))
                .offset(x:x+drift*cos(phase),y:y+drift*sin(phase*1.3))
                .opacity(compact ? 1 : max(0,min(1,p*1.5)))
        }.frame(width:0,height:0)
        .allowsHitTesting(false)
    }
}

// A continuation of the notch's bottom edge, in the same window and drag region.
struct DropLobe:Shape {
    let bar:CGFloat
    func path(in rect:CGRect) -> Path {
        let w = rect.width, h = rect.height
        var path = Path()
        path.move(to:.zero)
        path.addLine(to:CGPoint(x:w,y:0))
        path.addQuadCurve(to:CGPoint(x:w-10,y:10),control:CGPoint(x:w-10,y:0))
        path.addLine(to:CGPoint(x:w-10,y:h-22))
        path.addCurve(to:CGPoint(x:w-33,y:h),control1:CGPoint(x:w-10,y:h-8),control2:CGPoint(x:w-19,y:h))
        path.addLine(to:CGPoint(x:52,y:h))
        path.addCurve(to:CGPoint(x:0,y:bar),control1:CGPoint(x:29,y:h),control2:CGPoint(x:33,y:bar))
        path.closeSubpath()
        return path
    }
}
