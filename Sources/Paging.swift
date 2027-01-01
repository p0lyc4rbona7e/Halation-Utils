import SwiftUI

extension Drawer {
    var index:Int { Self.allCases.firstIndex(of:self)! }
}

// Each gesture belongs to either the row or the pager until the fingers lift.
// Momentum from the same gesture must never turn a second page.
final class PaneSwipe:ObservableObject {
    static let shared = PaneSwipe(activity:.shared,vertical:UserDefaults.standard.bool(forKey:"verticalPanes"))
    let activity:Activity
    enum Route { case undecided, native, pages }
    private var route:Route = .undecided
    private var start:Drawer?
    private var travel:CGFloat = 0
    private var cross:CGFloat = 0
    private var velocity:CGFloat = 0
    private var last:TimeInterval = 0
    private var swallowMomentum = false
    private var timeout:DispatchWorkItem?
    @Published private(set) var offset:CGFloat = 0
    var tracking:Bool { route == .pages }
    @Published var vertical:Bool {
        willSet { if start != nil { finish(time:last,cancelled:true) } }
    }
    init(activity:Activity,vertical:Bool = false) {
        self.activity = activity
        self.vertical = vertical
    }

    @discardableResult
    func change(x:CGFloat,y:CGFloat,time:TimeInterval,canScroll:(CGFloat)->Bool) -> Bool {
        if start == nil {
            start = activity.drawer
            swallowMomentum = false
        }
        if route == .native { return false }
        // Normalize the shorter vertical travel to the same commit and flick thresholds.
        let scale:CGFloat = vertical ? 284/112 : 1
        let delta = (vertical ? y : x)*scale
        travel += delta
        cross += (vertical ? x : y)*scale
        if route == .undecided {
            guard max(abs(travel),abs(cross)) >= 3 else { return abs(travel) > abs(cross) }
            guard abs(travel) > abs(cross)*1.2, !canScroll(travel) else {
                route = .native
                return false
            }
            route = .pages
        }
        guard let start else { return false }
        let dt = time-last
        if dt > 0 && dt < 0.09 { velocity = 0.65*velocity + 0.35*delta/max(0.006,dt) }
        else { velocity = 0 }
        last = time
        let blocked = (start == activity.panes.first && travel > 0) || (start == .downloads && travel < 0)
        let fraction = travel/284
        offset = blocked ? 0.115*tanh(fraction*2) : min(1,max(-1,fraction))
        return true
    }
    @discardableResult
    func finish(time:TimeInterval,cancelled:Bool = false) -> Bool {
        timeout?.cancel()
        let handled = tracking
        if handled,let start {
            let projected = travel + (time-last < 0.1 ? velocity*0.075 : 0)
            let commit = !cancelled && activity.drawer == start && abs(travel) >= 20 &&
                (abs(travel) >= 84 || (abs(projected) >= 78 && travel*projected > 0))
            let next = start.index + (travel < 0 ? 1 : -1)
            let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            withAnimation(reduce ? .easeOut(duration:0.14) : .spring(response:0.32,dampingFraction:0.89)) {
                if commit && Drawer.allCases.indices.contains(next) && activity.panes.contains(Drawer.allCases[next]) {
                    activity.select(Drawer.allCases[next])
                }
                offset = 0
            }
        }
        swallowMomentum = handled
        start = nil
        route = .undecided
        travel = 0; cross = 0; velocity = 0; last = 0
        return handled
    }
    func consume(_ event:NSEvent,in window:NSWindow) -> Bool {
        guard event.hasPreciseScrollingDeltas, event.modifierFlags.intersection([.command,.option,.control,.shift]).isEmpty else { return false }
        if !event.momentumPhase.isEmpty {
            if start != nil { finish(time:event.timestamp) }
            return swallowMomentum
        }
        if event.phase.contains(.mayBegin) { return false }
        if event.phase.contains(.began) && start != nil { finish(time:event.timestamp,cancelled:true) }
        if event.phase.contains(.cancelled) { return finish(time:event.timestamp,cancelled:true) }
        if event.phase.contains(.ended) { return finish(time:event.timestamp) }
        if start == nil {
            guard let host = window.contentView as? DropHost,host.rootView.layout.expanded,
                  !host.rootView.layout.targeting, NSEvent.pressedMouseButtons == 0 else { return false }
            let point = event.locationInWindow
            guard abs(point.x-window.frame.width/2) < host.rootView.layout.openWidth/2-10,
                  window.frame.height-point.y < host.rootView.layout.height else { return false }
        }
        let handled = change(x:event.scrollingDeltaX,y:event.scrollingDeltaY,time:event.timestamp) { delta in
            guard let view = window.contentView?.hitTest(event.locationInWindow) else { return false }
            if self.vertical { return view is VolumeArea }
            guard let scroll = (view as? NSScrollView) ?? view.enclosingScrollView,
                  let document = scroll.documentView else { return false }
            let visible = scroll.documentVisibleRect
            return delta < 0 ? visible.maxX < document.bounds.maxX-1 : visible.minX > document.bounds.minX+1
        }
        timeout?.cancel()
        // A gesture can lose its end event when another window takes focus.
        let phased = !event.phase.isEmpty
        let timestamp = event.timestamp
        let job = DispatchWorkItem { [weak self] in self?.finish(time:timestamp+0.1,cancelled:phased) }
        timeout = job
        DispatchQueue.main.asyncAfter(deadline:.now()+(phased ? 1.2 : 0.12),execute:job)
        return handled
    }
}

struct PaneStrip<Files:View>:View {
    @ObservedObject var activity:Activity
    @ObservedObject var shelf:Shelf
    @ObservedObject var layout:Layout
    @ObservedObject var player:Player
    @ObservedObject var swipe = PaneSwipe.shared
    @Environment(\.accessibilityReduceMotion) private var reduced
    let tint:Color
    @ViewBuilder let files:() -> Files
    var body:some View {
        let selected = layout.targeting ? Drawer.files : activity.drawer
        GeometryReader { area in
            ZStack {
                ForEach(activity.panes,id:\.self) { pane in
                    let distance = CGFloat(pane.index-selected.index) + swipe.offset
                    Group {
                        if pane == .music {
                            InlinePlayer(player:player,tint:tint,style:.mini).padding(.horizontal,10)
                        } else if pane == .files {
                            files()
                        } else {
                            ToolsRow(activity:activity,shelf:shelf,tint:tint,pane:pane,narrow:layout.style == .side)
                        }
                    }
                    .padding(.leading,6)
                    .frame(width:area.size.width,height:area.size.height)
                    .opacity(reduced ? (pane == selected ? 1 : 0) : 1)
                    .offset(x:reduced || swipe.vertical ? 0 : distance*(area.size.width+10),
                            y:reduced || !swipe.vertical ? 0 : distance*(area.size.height+8))
                    .allowsHitTesting(pane == selected && swipe.offset == 0)
                    .accessibilityHidden(pane != selected)
                }
            }
            .frame(width:area.size.width,height:area.size.height)
        }
        .frame(height:78)
        .clipShape(RoundedRectangle(cornerRadius:21,style:.continuous))
        .contentShape(Rectangle())
        .onDisappear { if swipe.tracking { swipe.finish(time:0,cancelled:true) } }
    }
}
