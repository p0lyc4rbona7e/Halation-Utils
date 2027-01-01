import SwiftUI

enum Destination { case airDrop, shelf }

struct TargetMotion:Equatable {
    var scale:CGFloat = 1
    var offset:CGSize = .zero
    var strength:CGFloat = 0
    init() {}
    init(point:CGPoint,center:CGPoint,active:Bool,magnet:Bool,reduced:Bool) {
        let dx = point.x-center.x, dy = point.y-center.y
        let distance = hypot(dx,dy)
        let proximity = max(0,1-distance/77)
        strength = active ? 1 : proximity*proximity
        guard !reduced else { return }
        scale = 1 + (active ? 0.15 : 0.10*strength)
        if magnet && distance > 0 {
            let gain = min(0.19,4/distance)*proximity
            offset = CGSize(width:dx*gain,height:dy*gain)
        }
    }
}

struct DropIcon:View {
    let air:Bool
    let tint:Color
    var active = false
    var strength:CGFloat = 0
    var body:some View {
        Group {
            if air {
                ZStack {
                    ForEach([8.0,13.0,18.0],id:\.self) { diameter in
                        Circle().trim(from:0.115,to:0.885)
                            .stroke(style:StrokeStyle(lineWidth:1.45,lineCap:.round)).rotationEffect(.degrees(90))
                            .frame(width:diameter,height:diameter)
                    }
                    Image(systemName:"triangle.fill").font(.system(size:7)).offset(y:6)
                }
            } else { Image(systemName:"plus").font(.system(size:16,weight:.semibold)) }
        }
        .foregroundStyle(active ? NotchColor.ink(tint) : tint)
        .frame(width:30,height:30)
        .background(active ? tint : tint.opacity(0.17+0.13*strength),in:Circle())
        .overlay(Circle().strokeBorder(tint.opacity(active ? 0.9 : 0.24),lineWidth:0.7))
        .shadow(color:tint.opacity(0.32*strength),radius:6)
    }
}

struct DropWing:View {
    @ObservedObject var layout:Layout
    let air:Bool
    let tint:Color
    @Environment(\.accessibilityReduceMotion) var reduced
    @AppStorage("magnet") var magnet = true
    var body:some View {
        let center = air ? layout.leftCenter : layout.rightCenter
        let active = layout.targeting && layout.airTarget == air
        let motion = TargetMotion(point:layout.dragPoint,center:center,active:active,magnet:magnet,reduced:reduced)
        let direction:CGFloat = air ? -1 : 1
        DropLobe(bar:layout.bar).fill(.black)
            .frame(width:90,height:layout.bar+17)
            .scaleEffect(x:direction,y:1)
            .overlay {
                DropIcon(air:air,tint:tint,active:active,strength:motion.strength)
                    .scaleEffect(motion.scale).offset(motion.offset)
                    .offset(x:direction*12)
            }
            .mask(DropLobe(bar:layout.bar).scaleEffect(x:direction,y:1))
            .scaleEffect(x:1+(reduced ? 0 : 0.035*motion.strength),y:1+(reduced ? 0 : 0.05*motion.strength),anchor:air ? .topTrailing : .topLeading)
            .animation(reduced ? nil : .interactiveSpring(response:0.2,dampingFraction:0.83),value:motion)
            .offset(x:direction*57)
            .transition(reduced ? .opacity : .scale(scale:0.02,anchor:UnitPoint(x:air ? 0.65 : 0.35,y:0)).combined(with:.opacity))
    }
}
