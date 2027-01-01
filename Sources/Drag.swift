import AppKit
import SwiftUI

// Advertise a real file URL and only allow copies, even on the same volume.
final class FileSource: NSView, NSDraggingSource, NSMenuDelegate {
    static var trackingMenu = false
    static var dragging = false
    func draggingSession(_ session:NSDraggingSession,endedAt screenPoint:NSPoint,operation:NSDragOperation) {
        Self.dragging = false
    }
    func menuWillOpen(_ menu:NSMenu) { Self.trackingMenu = true }
    func menuDidClose(_ menu:NSMenu) { Self.trackingMenu = false }
    var file: URL?
    weak var shelf:Shelf?
    var remove: () -> Void = {}
    var start: NSPoint?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { start = event.locationInWindow }
    override func mouseUp(with event: NSEvent) {
        defer { start = nil }
        if start != nil, let file { NSWorkspace.shared.activateFileViewerSelecting([file]) }
    }
    override func mouseDragged(with event: NSEvent) {
        guard let origin = start, let file else { return }
        let p = event.locationInWindow
        guard hypot(p.x-origin.x,p.y-origin.y) > 3 else { return }
        start = nil
        guard FileManager.default.fileExists(atPath:file.path) else { return }
        let item = NSDraggingItem(pasteboardWriter:file as NSURL)
        let point = convert(p,from:nil)
        item.setDraggingFrame(NSRect(x:point.x-22,y:point.y-22,width:44,height:44),contents:Thumbnails.cache.object(forKey:file as NSURL) ?? NSWorkspace.shared.icon(forFile:file.path))
        Self.dragging = true
        beginDraggingSession(with:[item],event:event,source:self)
    }
    func draggingSession(_ session:NSDraggingSession,sourceOperationMaskFor context:NSDraggingContext) -> NSDragOperation { .copy }
    override func menu(for event:NSEvent) -> NSMenu? {
        let menu = NSMenu()
        menu.delegate = self
        let pinned = file.map { shelf?.pinned($0) ?? false } ?? false
        for (label,action) in [("Quick Look",#selector(previewFile)),("Open",#selector(openFile)),("Show in Finder",#selector(revealFile)),("AirDrop…",#selector(airDrop))] {
            menu.addItem(withTitle:label,action:action,keyEquivalent:"").target = self
        }
        if shelf != nil {
            menu.addItem(.separator())
            menu.addItem(withTitle:pinned ? "Unpin" : "Pin to Shelf",action:#selector(togglePin),keyEquivalent:"").target = self
            menu.addItem(withTitle:"Remove from Shelf",action:#selector(removeFile),keyEquivalent:"").target = self
        }
        return menu
    }
    @objc func togglePin() { if let file { shelf?.togglePin(file) } }
    @objc func previewFile() { if let file { PreviewController.shared.show(file) } }
    @objc func airDrop() { if let file { PreviewController.shared.airDrop([file]) } }
    @objc func openFile() { if let file { NSWorkspace.shared.open(file) } }
    @objc func revealFile() { if let file { NSWorkspace.shared.activateFileViewerSelecting([file]) } }
    @objc func removeFile() { remove() }
}
struct NativeDrag: NSViewRepresentable {
    let file: URL
    var shelf:Shelf? = nil
    let remove: () -> Void
    func makeNSView(context:Context) -> FileSource { FileSource() }
    func updateNSView(_ view:FileSource,context:Context) {
        view.file = file
        view.shelf = shelf
        view.toolTip = file.path
        view.remove = remove
    }
}
