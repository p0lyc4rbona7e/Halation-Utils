import SwiftUI

struct PulseArt:ViewModifier {
    let playing:Bool
    @ObservedObject private var meter = Meter.shared
    @AppStorage("artPulse") private var sync = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    static func factor(_ levels:[Double]) -> Double {
        guard let latest = levels.last else { return 1 }
        let previous = levels.dropLast().last ?? latest
        let energy = min(1,max(0,0.72*latest + 0.28*previous))
        return 1 + 0.03*energy*energy
    }
    func body(content:Content) -> some View {
        let amount = playing && sync && !reduced ? Self.factor(meter.values) : 1
        content.scaleEffect(amount).animation(reduced ? nil : .easeOut(duration:0.115),value:amount)
    }
}

// A decorative waveform when the audio meter is off. Only recent amplitude
// values modulate the envelope. It does not require access to the song file.
struct WaveTrack:View {
    let tint:Color
    let progress:Double
    let playing:Bool
    let active:Bool
    @ObservedObject private var meter = Meter.shared
    @AppStorage("audioMeter") private var reactive = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body:some View {
        let level = reactive && playing && !reduced ? meter.values.last ?? 0 : 0
        Canvas { context,size in
            let count = max(1,Int(size.width/3.3))
            let spacing = size.width/CGFloat(count)
            var path = Path()
            for i in 0..<count {
                let n = Double(i)
                let envelope = 0.48 + 0.27*cos(0.27*n) + 0.18*sin(n*0.71) + 0.07*cos(n*0.12)
                let ripple = 0.55 + 0.45*abs(sin(n*13.147))
                let h = min(size.height,2.2 + (active ? 13 : 8)*envelope*ripple + 2.7*level*ripple)
                let rect = CGRect(x:(n+0.5)*spacing-1,y:(size.height-h)/2,width:2,height:h)
                path.addRoundedRect(in:rect,cornerSize:CGSize(width:1,height:1))
            }
            context.fill(path,with:.color(.white.opacity(0.27)))
            context.clip(to:Path(CGRect(x:0,y:0,width:progress*size.width,height:size.height)))
            context.fill(path,with:.color(tint))
        }.frame(height:18)
    }
}
