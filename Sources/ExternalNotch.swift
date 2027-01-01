import SwiftUI

enum NotchMotion {
    static var open:Animation? { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .spring(response:0.30,dampingFraction:0.88) }
    static var close:Animation? { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .spring(response:0.27,dampingFraction:0.98) }
    static let leaveDelay = 0.15
}

extension CGRect {
    // AppKit can report the pointer exactly at maxY when pushed against the bezel.
    func containsPointer(_ point:CGPoint) -> Bool {
        point.x >= minX && point.x < maxX && point.y >= minY && point.y <= maxY
    }
}

extension NSScreen {
    var supportsClosedNotch:Bool {
        guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return false }
        let id = number.uint32Value
        return CGDisplayIsBuiltin(id) != 0 && CGDisplayIsActive(id) != 0 && CGDisplayIsInMirrorSet(id) == 0
    }
}

// A separate, always-expanded view keeps the built-in notch in place.
final class ExternalNotch {
    let layout = Layout()
    private let panel = NotchPanel(contentRect:.zero,styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
    private let receiver:FileDropView
    private var entered:TimeInterval?
    private var left:TimeInterval?
    private weak var candidate:NSScreen?
    private var dismissed = false
    private var closing = false
    private var revision = 0
    var visible:Bool { panel.isVisible && !closing }
    init(shelf:Shelf,player:Player) {
        layout.expanded = true
        layout.gap = 16
        layout.bar = 29
        layout.slide = -300
        receiver = FileDropView(layout:layout,player:player,shelf:shelf)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.level = .statusBar + 1
        panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.stationary,.ignoresCycle]
        let host = DropHost(rootView:Notch(layout:layout,shelf:shelf,player:player))
        host.sizingOptions = []
        host.receiver = receiver
        host.registerForDraggedTypes(FileDropView.types)
        panel.contentView = host
        layout.close = { [weak self] in self?.hide() }
    }
    func sync(_ primary:Layout) {
        layout.style = primary.style
        layout.hidden = primary.hidden
        if visible,let screen = panel.screen { place(screen) }
    }
    private func place(_ screen:NSScreen) {
        let w = layout.openWidth+36, h = layout.height+22
        panel.setFrame(NSRect(x:screen.frame.midX-w/2,y:screen.frame.maxY-h,width:w,height:h),display:true)
    }
    func show(_ screen:NSScreen,primary:Layout) {
        revision += 1
        closing = false
        left = nil
        entered = nil
        sync(primary)
        layout.slide = -layout.height-22
        place(screen)
        panel.ignoresMouseEvents = false
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.orderFrontRegardless()
        panel.displayIfNeeded()
        let generation = revision
        DispatchQueue.main.async { [weak self] in
            guard let self,self.revision == generation else { return }
            withAnimation(NotchMotion.open) {
                self.layout.slide = 0
            }
        }
    }
    func hide(immediately:Bool = false,manual:Bool = true) {
        entered = nil
        guard panel.isVisible else { return }
        revision += 1
        let generation = revision
        closing = true
        dismissed = manual
        layout.pinned = false
        panel.ignoresMouseEvents = true
        receiver.reset()
        let fast = immediately || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(fast ? nil : NotchMotion.close) { layout.slide = -layout.height-22 }
        if fast { panel.orderOut(nil); closing = false; return }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.27) { [weak self] in
            guard let self,self.revision == generation else { return }
            self.panel.orderOut(nil)
            self.closing = false
        }
    }
    static func atEdge(_ point:CGPoint,frame:CGRect) -> Bool {
        abs(point.x-frame.midX) <= 84 && point.y >= frame.maxY-14 && point.y <= frame.maxY
    }
    func tick(_ point:CGPoint,screen:NSScreen?,primary:Layout,now:TimeInterval) {
        if closing {
            if !dismissed, let screen, screen == panel.screen, Self.atEdge(point,frame:screen.frame) {
                revision += 1
                closing = false
                left = nil
                panel.ignoresMouseEvents = false
                withAnimation(NotchMotion.open) { layout.slide = 0 }
            }
            return
        }
        if visible {
            if panel.frame.insetBy(dx:16,dy:0).containsPointer(point) && point.y >= panel.frame.maxY-layout.height-3 || layout.pinned || layout.targeting || FileSource.dragging {
                left = nil
            } else if let left {
                if now-left > NotchMotion.leaveDelay && NSEvent.pressedMouseButtons == 0 { hide(manual:false) }
            } else { left = now }
            return
        }
        guard let screen, !screen.supportsClosedNotch, Self.atEdge(point,frame:screen.frame) else {
            entered = nil
            dismissed = false
            return
        }
        let dragging = NSEvent.pressedMouseButtons & 1 != 0
        guard !dismissed, !FileSource.dragging,
              dragging ? FileDropView.accepts(NSPasteboard(name:.drag)) : UserDefaults.standard.bool(forKey:"expandOnHover") else { return }
        if candidate != screen { candidate = screen; entered = nil }
        if let entered {
            if now-entered >= UserDefaults.standard.double(forKey:"hoverTime") { show(screen,primary:primary) }
        } else { entered = now }
    }
}
