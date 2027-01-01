import SwiftUI
import Quartz

final class NotchPanel:NSPanel {
    override var canBecomeKey:Bool { true }
    override var canBecomeMain:Bool { false }
    override func sendEvent(_ event:NSEvent) {
        if event.type == .scrollWheel && PaneSwipe.shared.consume(event,in:self) { return }
        super.sendEvent(event)
    }
}
final class PreviewController:NSObject,NSWindowDelegate {
    static let shared = PreviewController()
    weak var panel:NSPanel?
    var file:URL?
    var preview:NSPanel?
    var monitor:Any?
    var sharing:NSSharingService?
    func install(_ panel:NSPanel) {
        self.panel = panel
        monitor = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
            guard let self,event.modifierFlags.intersection([.command,.option,.control,.shift]).isEmpty else { return event }
            if self.preview?.isKeyWindow == true && [49,53].contains(event.keyCode) {
                self.preview?.close()
                return nil
            }
            if event.window === self.panel, let file = self.file,event.keyCode == 49 {
                if !event.isARepeat { self.show(file) }
                return nil
            }
            return event
        }
    }
    func hover(_ url:URL,_ inside:Bool) {
        if inside {
            file = url
            panel?.makeKey()
        } else if file == url {
            file = nil
            if panel?.isKeyWindow == true { panel?.resignKey() }
        }
    }
    func show(_ url:URL) {
        guard FileManager.default.fileExists(atPath:url.path) else { return }
        preview?.close()
        let rect = NSRect(x:0,y:0,width:660,height:460)
        let window = NSPanel(contentRect:rect,styleMask:[.titled,.closable,.resizable,.utilityWindow],backing:.buffered,defer:false)
        guard let view = QLPreviewView(frame:rect,style:.normal) else { return }
        view.previewItem = url as NSURL
        window.contentView = view
        window.title = url.lastPathComponent
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.delegate = self
        window.center()
        preview = window
        NSApp.activate(ignoringOtherApps:true)
        window.makeKeyAndOrderFront(nil)
    }
    func windowWillClose(_ notification:Notification) {
        (preview?.contentView as? QLPreviewView)?.close()
        preview = nil
    }
    func airDrop(_ urls:[URL]) {
        guard let service = NSSharingService(named:.sendViaAirDrop),service.canPerform(withItems:urls) else {
            let alert = NSAlert()
            alert.messageText = "AirDrop is unavailable"
            alert.informativeText = "Check Wi-Fi and Bluetooth, then try sharing from Finder."
            alert.runModal()
            return
        }
        sharing = service
        NSApp.activate(ignoringOtherApps:true)
        service.perform(withItems:urls)
    }
}

final class VolumeArea:NSView {
    var change:((Int)->Void)?
    var accumulated:CGFloat = 0
    override func scrollWheel(with event:NSEvent) {
        guard event.momentumPhase.isEmpty else { return }
        let step = event.hasPreciseScrollingDeltas ? 5.0 : 1.0
        if event.phase == .began { accumulated = 0 }
        accumulated += event.scrollingDeltaY * (event.isDirectionInvertedFromDevice ? -1 : 1)
        guard abs(accumulated) >= step else { return }
        let amount = min(6,max(-6,Int(accumulated/step)))
        accumulated = 0
        change?(amount * (event.hasPreciseScrollingDeltas ? 2 : 4))
    }
}
struct VolumeGesture:NSViewRepresentable {
    let change:(Int)->Void
    func makeNSView(context:Context) -> VolumeArea { VolumeArea() }
    func updateNSView(_ view:VolumeArea,context:Context) {
        view.change = change
        view.toolTip = "Scroll to adjust player volume"
    }
}
