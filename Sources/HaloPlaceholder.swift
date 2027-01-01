import SwiftUI

/// Soft tints over the panel, without a contrasting background or a loading spinner.
struct HaloPlaceholder:View {
    let fullscreen:Bool
    let seed:UInt32
    @AppStorage("dockMotion") var motion=true
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    var body:some View {
        let dark=scheme == .dark
        let base=dark ? Color(red:0.145,green:0.15,blue:0.175) : Color(red:0.94,green:0.95,blue:0.965)
        let colors:[Color]=[Color(red:0.45,green:0.74,blue:0.85),
                            Color(red:0.64,green:0.54,blue:0.89),
                            Color(red:0.90,green:0.62,blue:0.69)]
        TimelineView(.animation(minimumInterval:1.0/20,paused:reduced || !motion)) { context in
            let time=((reduced || !motion) ? 0 : context.date.timeIntervalSinceReferenceDate*0.26)+Double(seed%13)
            Canvas { canvas,size in
                let box=Path(CGRect(origin:.zero,size:size))
                canvas.fill(box,with:.color(base))
                for i in colors.indices {
                    let phase=time+Double(i)*2.0944
                    let center=CGPoint(x:size.width*(0.5+0.38*cos(phase)),y:size.height*(0.5+0.35*sin(phase)))
                    let gradient=Gradient(colors:[colors[i].opacity(dark ? 0.18:0.26),colors[i].opacity(0)])
                    canvas.fill(box,with:.radialGradient(gradient,center:center,startRadius:0,endRadius:max(size.width*0.72,size.height)))
                }
            }
        }.overlay {
            Image(systemName:fullscreen ? "arrow.up.left.and.arrow.down.right":"macwindow")
                .font(.system(size:15,weight:.medium))
                .foregroundStyle(Color.primary.opacity(contrast == .increased ? 0.9:0.53))
        }.accessibilityLabel(fullscreen ? "Show full-screen window":"Show window")
    }
}
