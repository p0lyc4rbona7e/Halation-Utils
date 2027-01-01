import SwiftUI

struct RemovalEffect: Identifiable {
    let id = UUID()
    let start = Date()
    let center: CGPoint
    let image: NSImage
    let photo: Bool
    let fold:Bool
    static let duration = 0.46

    init(file: URL, center: CGPoint, fold:Bool = false) {
        self.fold = fold
        self.center = center
        let preview = UserDefaults.standard.bool(forKey:"filePreviews") ? Thumbnails.cache.object(forKey:file as NSURL) : nil
        image = preview ?? NSWorkspace.shared.icon(forFile:file.path)
        photo = preview != nil
    }

    // Clip the same preview into pieces so each fragment keeps its original pixels.
    func draw(in context: GraphicsContext, elapsed: Double) {
        let progress = min(1, max(0,elapsed / Self.duration))
        let source = context.resolve(Image(nsImage:image))
        let side:CGFloat = 36
        let scale = side / max(1,min(image.size.width,image.size.height))
        let width = image.size.width * scale, height = image.size.height * scale
        let bounds = CGRect(x:-width/2,y:-height/2,width:width,height:height)
        let mask = Path(roundedRect:CGRect(x:-18,y:-18,width:36,height:36),cornerRadius:photo ? 7 : 0)
        if fold {
            crumple(context,source,bounds,mask,progress)
            return
        }
        for row in 0..<8 {
            for col in 0..<8 {
                let seed = Double(1 + row*8 + col)
                func noise(_ n:Double) -> Double {
                    let v = sin(seed * 41.79 + n * 23.14) * 7583.47
                    return v - floor(v)
                }
                let delay = Double(7-row)*0.026 + noise(1)*0.12
                let t = min(1,max(0,(progress-delay)/(1-delay)))
                let x = (Double(col)-3.5)*4.5, y = (Double(row)-3.5)*4.5
                let dx = (x*0.65 + (noise(2)-0.5)*30)*t
                let dy = (29+noise(3)*25)*t*t - (4+noise(4)*16)*t
                var fragment = context
                fragment.opacity = 1 - t*t
                fragment.translateBy(x:center.x+x+dx,y:center.y+y+dy)
                fragment.rotate(by:.radians((noise(5)-0.5)*4*t))
                fragment.scaleBy(x:1-t*t,y:1-t*t)
                fragment.translateBy(x:-x,y:-y)
                fragment.clip(to:Path(CGRect(x:x-2.25,y:y-2.25,width:4.55,height:4.55)))
                fragment.clip(to:mask)
                fragment.draw(source,in:bounds)
            }
        }
    }
    // Adjacent triangular facets share their corners throughout the fold.
    private func crumple(_ context:GraphicsContext,_ source:GraphicsContext.ResolvedImage,
                          _ bounds:CGRect,_ mask:Path,_ t:Double) {
        guard t < 1 else { return }
        func smooth(_ x:Double) -> Double {
            let u = min(1,max(0,x))
            return u*u*(3-2*u)
        }
        let crease = smooth(t/0.58)
        let finish = smooth((t-0.58)/0.42)
        var paper = context
        paper.translateBy(x:center.x,y:center.y - 5*sin(t * .pi) + 12*finish)
        paper.rotate(by:.radians(-0.17*crease + 0.55*finish))
        let size = (1-0.55*crease)*(1-0.96*finish)
        paper.scaleBy(x:size,y:size)
        paper.opacity = 1-finish*finish
        let step = 7.2
        func vertex(_ i:Int,_ j:Int) -> CGPoint {
            let x = Double(i)*step-18, y = Double(j)*step-18
            let seed = Double(i*17+j*37)
            let tuck = crease*abs(x*y)/324
            return CGPoint(x:x*(1-0.30*tuck)+crease*2.9*sin(seed),
                           y:y*(1-0.30*tuck)+crease*2.9*cos(seed*1.4))
        }
        for j in 0..<5 {
            for i in 0..<5 {
                let x = Double(i)*step-18, y = Double(j)*step-18
                let a = vertex(i,j), b = vertex(i+1,j)
                let c = vertex(i,j+1), d = vertex(i+1,j+1)
                for lower in [false,true] {
                    let origin = lower ? d : a
                    let horizontal = lower ? c : b, vertical = lower ? b : c
                    let span = lower ? -step : step
                    let sx = lower ? x+step : x, sy = lower ? y+step : y
                    let transform = CGAffineTransform(a:(horizontal.x-origin.x)/span,b:(horizontal.y-origin.y)/span,
                                                      c:(vertical.x-origin.x)/span,d:(vertical.y-origin.y)/span,
                                                      tx:origin.x,ty:origin.y)
                    var facet = paper
                    facet.concatenate(transform)
                    facet.translateBy(x:-sx,y:-sy)
                    let triangle = Path { path in
                        path.move(to:CGPoint(x:sx,y:sy))
                        path.addLine(to:CGPoint(x:sx+span,y:sy))
                        path.addLine(to:CGPoint(x:sx,y:sy+span))
                        path.closeSubpath()
                    }
                    facet.clip(to:triangle,style:FillStyle(antialiased:false))
                    facet.clip(to:mask)
                    let light = sin(Double(i*7+j*11)) * (lower ? -1.0 : 1.0)
                    facet.addFilter(.brightness(crease*0.24*light))
                    facet.draw(source,in:bounds)
                }
            }
        }
    }

}

struct RemovalLayer:View {
    let effects:[RemovalEffect]
    var body:some View {
        TimelineView(.animation(minimumInterval:1/60,paused:effects.isEmpty)) { time in
            Canvas { context,_ in
                for effect in effects {
                    let elapsed = time.date.timeIntervalSince(effect.start)
                    if elapsed < RemovalEffect.duration { effect.draw(in:context,elapsed:elapsed) }
                }
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
