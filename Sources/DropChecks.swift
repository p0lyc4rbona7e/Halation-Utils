import AppKit

// Exercise the real NSDraggingDestination callbacks without using Finder,
// the user's clipboard, or transmitting anything to a sharing service.
@MainActor
final class TestFileDrag:NSObject,@preconcurrency NSDraggingInfo {
    var draggingDestinationWindow:NSWindow?
    var draggingSourceOperationMask:NSDragOperation = .copy
    var draggingLocation:NSPoint = .zero
    var draggedImageLocation:NSPoint = .zero
    var draggedImage:NSImage? { nil }
    let draggingPasteboard = NSPasteboard.withUniqueName()
    var draggingSource:Any? { nil }
    var draggingSequenceNumber:Int = 1
    var draggingFormation:NSDraggingFormation = .none
    var animatesToDestination = false
    var numberOfValidItemsForDrop:Int = 0
    var springLoadingHighlight:NSSpringLoadingHighlight = .none
    func resetSpringLoading() {}
    func slideDraggedImage(to screenPoint:NSPoint) {}
    func enumerateDraggingItems(options enumOpts:NSDraggingItemEnumerationOptions = [],for view:NSView?,classes classArray:[AnyClass],searchOptions:[NSPasteboard.ReadingOptionKey:Any] = [:],using block:(NSDraggingItem,Int,UnsafeMutablePointer<ObjCBool>)->Void) {}
    func check(receiver:FileDropView,panel:NSPanel,files:[URL]) {
        draggingDestinationWindow = panel
        let layout = receiver.layout
        let frame = layout.bounds(music:receiver.player.compactMusic,files:0)
        let name = UUID().uuidString
        let prefs = UserDefaults(suiteName:name)!
        let local = FileDropView(layout:layout,player:receiver.player,shelf:Shelf(prefs))
        defer { prefs.removePersistentDomain(forName:name); draggingPasteboard.releaseGlobally() }
        var air:[URL] = []
        local.onAirDrop = { air = $0 }
        precondition(draggingPasteboard.writeObjects(files.map { $0.absoluteURL as NSURL }))
        precondition(FileDropView.accepts(draggingPasteboard))
        precondition(panel.isVisible && receiver.registeredDraggedTypes.contains(.fileURL))
        for left in [true,false] {
            let point = NSPoint(x:panel.frame.width/2+(left ? frame.minX-24 : frame.maxX+24),y:panel.frame.height-24)
            draggingLocation = point
            precondition(receiver.hitTest(point) === receiver)
            precondition(local.draggingEntered(self) == .copy)
            precondition(layout.airTarget == left)
            precondition(local.prepareForDragOperation(self))
            layout.dropping = false
            precondition(local.performDragOperation(self))
            precondition(air.map(\.path) == files.map(\.path),"Air: \(air) expected \(files)")
            precondition(local.shelf.files.map(\.path) == (left ? [] : files.map(\.path)))
            layout.dropping = true
            draggingSequenceNumber += 1
        }
        print("Native drop callbacks passed, AirDrop service available:",NSSharingService(named:.sendViaAirDrop)?.canPerform(withItems:files) == true)
    }
}
