import SwiftUI

/// An unavailable image is an actionable window, not a loading indicator.
struct HaloPlaceholder:View {
    let fullscreen:Bool
    let seed:UInt32
    @Environment(\.accessibilityReduceMotion) var reduced
    var body:some View {
        TimelineView(.animation(minimumInterval:1.0/24,paused:reduced)) { context in
            let time=(reduced ? 0 : context.date.timeIntervalSinceReferenceDate*0.55)+Double(seed%13)
            Canvas { canvas,size in
                let box=CGRect(origin:.zero,size:size)
                canvas.fill(Path(box),with:.color(Color(red:0.08,green:0.06,blue:0.19)))
                let colors:[Color]=[.indigo,.cyan,.pink,.orange,.purple]
                for i in colors.indices {
                    let t=time+Double(i)*1.257
                    let x=size.width*(0.5+0.48*cos(t))
                    let y=size.height*(0.5+0.47*sin(t+0.4*sin(time)))
                    let radius=max(size.height,size.width*0.55)*(0.74+0.1*cos(2*t))
                    let gradient=Gradient(colors:[colors[i].opacity(0.87),colors[i].opacity(0)])
                    canvas.fill(Path(box),with:.radialGradient(gradient,center:CGPoint(x:x,y:y),startRadius:0,endRadius:radius))
                }
            }
        }
        .overlay {
            Image(systemName:fullscreen ? "arrow.up.left.and.arrow.down.right":"macwindow")
                .font(.system(size:15,weight:.semibold)).foregroundStyle(.white)
                .frame(width:35,height:35).background(.black.opacity(0.28),in:Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.4)))
        }.accessibilityLabel(fullscreen ? "Show full-screen window":"Show window")
    }
}
