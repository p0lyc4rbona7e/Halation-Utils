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
    @Environment(\.accessibilityReduceMotion) var reduced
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
                LinearGradient(colors:[.cyan.opacity(0.21),.indigo.opacity(0.17),.pink.opacity(0.16)],startPoint:.topLeading,endPoint:.bottomTrailing)
                DockCard(model:showingLive ? live:samples,owner:dock,demo:true,maxWidth:450)
                    .scaleEffect(0.78)
                    .frame(width:392,height:180)
            }.frame(height:182).clipShape(RoundedRectangle(cornerRadius:19,style:.continuous))
            HStack(spacing:5) {
                Image(systemName:showingLive ? "rectangle.on.rectangle":"cursorarrow")
                Text(showingLive ? "Live preview · "+live.target.name : "Sample windows · Hover over an app in your Dock for a live preview.")
                    .lineLimit(1).minimumScaleFactor(0.85)
            }.font(.caption).foregroundStyle(.secondary)
        }.onAppear(perform:configure)
         .onChange(of:live.size){configure()}
         .onChange(of:spaces){configure()}
    }
}
