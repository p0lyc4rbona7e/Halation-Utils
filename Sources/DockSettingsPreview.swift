import SwiftUI

/// A miniature landscape for the idle sample. Live cards use the hover model
/// directly, with no additional screen access or stored thumbnails.
struct SampleDesktop:View {
    @Environment(\.colorScheme) private var scheme
    var body:some View {
        Canvas { ctx,size in
            let dark=scheme == .dark
            let w=size.width,h=size.height
            let sky:[Color]=dark ? [.indigo,.purple,.orange] : [.cyan,.mint,.yellow]
            ctx.fill(Path(CGRect(origin:.zero,size:size)),with:.linearGradient(Gradient(colors:sky),startPoint:.zero,endPoint:CGPoint(x:0,y:h)))
            ctx.fill(Path(ellipseIn:CGRect(x:w*0.63,y:h*0.20,width:h*0.25,height:h*0.25)),with:.color(.white.opacity(0.86)))
            for k in 0..<4 {
                let i=CGFloat(k)
                var ridge=Path()
                ridge.move(to:CGPoint(x:0,y:h))
                for x in 0...80 {
                    let t=CGFloat(x)/80
                    let y=0.47+i*0.115+0.08*sin(6*t+i*2)+0.03*cos(13*t+i)
                    ridge.addLine(to:CGPoint(x:t*w,y:h*y))
                }
                ridge.addLine(to:CGPoint(x:w,y:h));ridge.closeSubpath()
                let color=Color(hue:dark ? 0.69:0.54,saturation:0.36+Double(k)*0.13,brightness:(dark ? 0.55:0.83)-Double(k)*0.12)
                ctx.fill(ridge,with:.color(color))
            }
        }
    }
}

struct DockSettingsPreview:View {
    @ObservedObject var live:StateModel
    let dock:DockController
    @StateObject private var samples=StateModel()
    @AppStorage("dockOtherSpaces") var spaces=true
    @Environment(\.colorScheme) var scheme
    @AppStorage("dockTitles") var titles=true
    @AppStorage("dockRefraction") var refract=false
    @State private var edge:CGImage?
    private var current:StateModel {showingLive ? live:samples}
    private var panelSize:CGSize {CGSize(width:min(450,current.total)+36,height:current.height+(titles ? 68:46))}
    private var wallpaper:some View {LensWallpaper(dark:scheme == .dark).frame(width:500,height:182)}
    @MainActor private func renderSample() {
        guard refract else{edge=nil;return}
        let view=ImageRenderer(content:wallpaper)
        view.scale=2
        let rect=CGRect(x:500-panelSize.width*0.78,y:182-panelSize.height*0.78,width:panelSize.width*1.56,height:panelSize.height*1.56)
        if let image=view.cgImage?.cropping(to:rect.integral) {
            edge=DockLens.render(image,points:panelSize)
        }
    }
    private var showingLive:Bool {!live.shots.isEmpty}
    private func configure(){
        samples.size=live.size
        samples.shots=[Shot(id:1,image:nil,offscreen:false,frame:CGRect(x:0,y:0,width:1400,height:1000),title:"Coast",sample:true)]
        if spaces {
            samples.shots.append(Shot(id:2,image:nil,offscreen:true,frame:CGRect(x:0,y:0,width:1280,height:1000),title:"Other Space",fullscreen:true))
        }
    }
    var body:some View {
        VStack(spacing:6) {
            ZStack {
                wallpaper
                DockCard(model:showingLive ? live:samples,owner:dock,demo:true,sampleRim:edge,maxWidth:450)
                    .scaleEffect(0.78)
                    .frame(width:392,height:180)
            }.frame(height:182).clipShape(RoundedRectangle(cornerRadius:19,style:.continuous))
            HStack(spacing:5) {
                Image(systemName:showingLive ? "rectangle.on.rectangle":"cursorarrow")
                Text(showingLive ? "Live preview · "+live.target.name : "Sample windows · Hover over an app in your Dock for a live preview.")
                    .lineLimit(1).minimumScaleFactor(0.85)
            }.font(.caption).foregroundStyle(.secondary)
        }.onAppear {configure();renderSample()}
         .onChange(of:panelSize){renderSample()}
         .onChange(of:scheme){renderSample()}
         .onChange(of:refract){renderSample()}
         .onChange(of:live.size){configure()}
         .onChange(of:spaces){configure()}
    }
}

/// Decorative desktop for the Settings sample. Both the background and the
/// rim are drawn from this local artwork, never from the user's display.
private struct LensWallpaper:View {
    let dark:Bool
    var body:some View {
        Canvas { ctx,size in
            let w=size.width,h=size.height
            let base:[Color]=dark ? [Color(red:0.08,green:0.16,blue:0.26),.indigo.opacity(0.55),.purple.opacity(0.32)] : [Color(red:0.70,green:0.90,blue:0.99),Color(red:0.84,green:0.84,blue:1),Color(red:1,green:0.81,blue:0.86)]
            ctx.fill(Path(CGRect(origin:.zero,size:size)),with:.color(dark ? .black:.white))
            ctx.fill(Path(CGRect(origin:.zero,size:size)),with:.linearGradient(Gradient(colors:base),startPoint:.zero,endPoint:CGPoint(x:w,y:h)))
            for i in 0..<4 {
                let offset=CGFloat(i)*h*0.19
                var line=Path()
                line.move(to:CGPoint(x:-12,y:h*0.46+offset))
                line.addCurve(to:CGPoint(x:w+15,y:h*0.68-offset),control1:CGPoint(x:w*0.25,y:-h*0.96+offset),control2:CGPoint(x:w*0.63,y:h*1.95-offset))
                ctx.stroke(line,with:.color(.indigo.opacity(0.18)),lineWidth:13)
                ctx.stroke(line,with:.color(.white.opacity(dark ? 0.18:0.34)),lineWidth:11)
            }
        }
    }
}
