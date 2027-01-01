import SwiftUI

// Count sustained reversals along either axis, ignoring small pointer jitter.
struct DragShake {
    private struct Axis {
        var peak:CGFloat?
        var direction:CGFloat = 0
        var turns = [TimeInterval]()
        mutating func sample(_ value:CGFloat,_ now:TimeInterval) -> Bool {
            guard let previous = peak else { peak = value; return false }
            let delta = value-previous
            if direction*delta > 0 { peak = value; return false }
            guard abs(delta) >= 28 else { return false }
            turns.removeAll { now-$0 > 0.72 }
            if direction != 0 { turns.append(now) }
            direction = delta.sign == .minus ? -1 : 1
            peak = value
            return turns.count >= 3
        }
    }
    private var horizontal = Axis(), vertical = Axis()
    mutating func sample(_ point:CGPoint,_ now:TimeInterval) -> Bool {
        horizontal.sample(point.x,now) || vertical.sample(point.y,now)
    }
}

struct FloatingShelfView:View {
    @ObservedObject var shelf:Shelf
    @ObservedObject var player:Player
    @ObservedObject var target:Layout
    let close:()->Void
    var theme = Theme()
    @State var effects:[RemovalEffect] = []
    @Environment(\.accessibilityReduceMotion) var reduced
    @AppStorage("crumble") var animate = true
    @AppStorage("foldOnRemoval") var fold = false
    private func remove(_ file:URL,_ center:CGPoint) {
        if animate && !reduced {
            let effect = RemovalEffect(file:file,center:center,fold:fold)
            effects.append(effect)
            DispatchQueue.main.asyncAfter(deadline:.now()+RemovalEffect.duration) {
                effects.removeAll { $0.id == effect.id }
            }
        }
        shelf.remove(file)
    }
    var body:some View {
        let tint = theme.accent(player)
        VStack(spacing:7) {
            HStack(spacing:8) {
                Image(systemName:target.targeting ? "tray.and.arrow.down.fill" : "tray.fill").foregroundStyle(tint)
                Text(target.targeting ? "Release to add" : "File Shelf").font(.headline)
                Text(String(shelf.files.count)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Spacer()
                Button(action:close) {
                    Image(systemName:"xmark.circle.fill").font(.system(size:17)).foregroundStyle(.secondary)
                }.buttonStyle(.plain).help("Close shelf")
            }.padding(.horizontal,8)
            Group {
                if shelf.files.isEmpty {
                    Label("Drop files here",systemImage:"plus.circle").foregroundStyle(tint)
                } else {
                    FileFan(shelf:shelf,tint:tint,dismiss:remove).padding(.horizontal,6)
                }
            }.frame(maxWidth:.infinity).frame(height:78)
            .background(tint.opacity(target.targeting ? 0.17 : 0.06),in:RoundedRectangle(cornerRadius:17))
        }.padding(12).frame(width:316,height:132)
        .coordinateSpace(name:"shelfPanel")
        .background(.black.opacity(0.94),in:RoundedRectangle(cornerRadius:26))
        .overlay(RoundedRectangle(cornerRadius:26).strokeBorder(target.targeting ? tint : .white.opacity(0.17),lineWidth:1.2))
        .overlay { if !effects.isEmpty { RemovalLayer(effects:effects) } }
        .animation(reduced ? nil : .easeOut(duration:0.14),value:target.targeting)
        .environment(\.colorScheme,.dark)
    }
}

final class FloatingShelf {
    private let panel = NSPanel(contentRect:NSRect(x:0,y:0,width:316,height:132),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    private let receiver:FileDropView
    private var shake = DragShake()
    private var tracking = false
    private var released:TimeInterval?
    private var outside:TimeInterval?
    private var idleDeadline:TimeInterval?
    private var lastPoint:CGPoint?
    private var fading = false
    private var revision = 0
    private var triggered = false
    private var startedInside = false
    private var down = false
    init(shelf:Shelf,player:Player) {
        let target = Layout()
        receiver = FileDropView(layout:target,player:player,shelf:shelf)
        receiver.entireShelf = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.level = .popUpMenu
        panel.hasShadow = true
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
        let host = NSHostingView(rootView:FloatingShelfView(shelf:shelf,player:player,target:target) { [weak self] in self?.close() })
        host.sizingOptions = []
        let container = NSView(frame:NSRect(origin:.zero,size:panel.frame.size))
        panel.contentView = container
        host.frame = container.bounds
        host.autoresizingMask = [.width,.height]
        container.addSubview(host)
        receiver.frame = container.bounds
        receiver.autoresizingMask = [.width,.height]
        container.addSubview(receiver,positioned:.above,relativeTo:host)
    }
    private func show(_ point:CGPoint) {
        guard let screen = NSScreen.screens.first(where:{ $0.frame.contains(point) }) else { return }
        let frame = screen.visibleFrame.insetBy(dx:8,dy:8)
        let size = panel.frame.size
        let x = min(frame.maxX-size.width,max(frame.minX,point.x-size.width/2))
        let y = min(frame.maxY-size.height,max(frame.minY,point.y-52))
        revision += 1
        fading = false
        outside = nil
        idleDeadline = nil
        lastPoint = nil
        panel.ignoresMouseEvents = false
        panel.setFrameOrigin(NSPoint(x:x,y:y))
        panel.alphaValue = 0.12
        receiver.isHidden = false
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.13
            panel.animator().alphaValue = 1
        }
        if !CommandLine.arguments.contains("--test") { feedback() }
    }
    private func dismiss() {
        guard !fading else { return }
        fading = true
        let token = revision
        panel.ignoresMouseEvents = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            guard let self,self.revision == token else { return }
            self.close()
        }
    }
    func close() {
        revision += 1
        fading = false
        tracking = false
        released = nil
        panel.orderOut(nil)
        receiver.reset()
        outside = nil
    }
    func tick(_ point:CGPoint,pressed:Bool,now:TimeInterval) {
        if fading { return }
        if pressed && !down { startedInside = panel.isVisible && panel.frame.contains(point) }
        down = pressed
        if pressed && !FileSource.dragging && !startedInside {
            released = nil
            if !triggered && shake.sample(point,now) && FileDropView.accepts(NSPasteboard(name:.drag)) {
                triggered = true
                show(point)
            }
            if panel.isVisible && !tracking && FileDropView.accepts(NSPasteboard(name:.drag)) {
                tracking = true
                receiver.isHidden = false
            }
        } else {
            if triggered { triggered = false }
            shake = DragShake()
            if tracking {
                if released == nil { released = now }
                if now-(released ?? now) < 0.2 { return }
                tracking = false
                idleDeadline = now+1.0
                lastPoint = point
                receiver.reset()
                receiver.isHidden = true
            }
        }
        guard panel.isVisible else { return }
        let inside = panel.frame.insetBy(dx:-8,dy:-8).contains(point)
        if FileSource.trackingMenu || FileSource.dragging || (inside && pressed) {
            outside = nil
            lastPoint = point
            idleDeadline = now+1.6
        } else if !inside {
            if let outside {
                if now-outside > (pressed ? 3.0 : 0.45) { dismiss() }
            } else { outside = now }
        } else {
            outside = nil
            if let lastPoint, hypot(point.x-lastPoint.x,point.y-lastPoint.y) < 3 {
                if let idleDeadline,now >= idleDeadline { dismiss() }
            } else {
                lastPoint = point
                idleDeadline = now+2.4
            }
        }
    }
}

extension FloatingShelf {
    @MainActor func checkDrop(_ sample:URL) {
        let event = TestFileDrag()
        defer { event.draggingPasteboard.releaseGlobally(); close() }
        event.draggingDestinationWindow = panel
        event.draggingLocation = NSPoint(x:158,y:52)
        precondition(event.draggingPasteboard.writeObjects([sample.absoluteURL as NSURL]))
        show(NSEvent.mouseLocation)
        RunLoop.main.run(until:Date().addingTimeInterval(0.18))
        precondition(panel.contentView?.hitTest(event.draggingLocation) === receiver)
        precondition(receiver.draggingEntered(event) == .copy)
        precondition(receiver.prepareForDragOperation(event))
        precondition(receiver.performDragOperation(event))
        tracking = true
        let center = CGPoint(x:panel.frame.midX,y:panel.frame.midY)
        tick(center,pressed:false,now:1)
        tick(center,pressed:false,now:1.25)
        precondition(receiver.isHidden && panel.contentView?.hitTest(event.draggingLocation) !== receiver)
        RunLoop.main.run(until:Date().addingTimeInterval(0.38))
        let host = panel.contentView!
        host.layoutSubtreeIfNeeded()
        let snapshot = host.bitmapImageRepForCachingDisplay(in:host.bounds)!
        host.cacheDisplay(in:host.bounds,to:snapshot)
        try! snapshot.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"build/magic.png"))
        tick(center,pressed:false,now:2.3)
        RunLoop.main.run(until:Date().addingTimeInterval(0.24))
        precondition(!panel.isVisible)
        show(center)
        tick(center,pressed:false,now:3)
        let moved = CGPoint(x:center.x+16,y:center.y)
        tick(moved,pressed:false,now:5)
        tick(moved,pressed:false,now:5.6)
        precondition(panel.isVisible && !fading)
        let away = CGPoint(x:panel.frame.maxX+30,y:center.y)
        tick(away,pressed:false,now:6)
        tick(away,pressed:false,now:6.5)
        precondition(fading)
        print("Magic Shelf idle dismissal, continued interaction and pointer exit passed")
    }
}
