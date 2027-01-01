import AppKit
import SwiftUI

// The visible notch lives on a private display layer. While Finder is dragging,
// use a regular AppKit window for drag delivery in the current desktop.
final class FileDropView:NSView {
    static let legacy = NSPasteboard.PasteboardType("NSFilenamesPboardType")
    static let types:[NSPasteboard.PasteboardType] = [.fileURL,legacy,.URL]
    static func accepts(_ board:NSPasteboard) -> Bool {
        board.availableType(from:[.fileURL,legacy]) != nil ||
            board.canReadObject(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true])
    }
    static func files(_ board:NSPasteboard) -> [URL] {
        let files = board.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL] ?? []
        if !files.isEmpty { return files.filter(\.isFileURL) }
        if let paths = board.propertyList(forType:legacy) as? [String] {
            return paths.filter { $0.hasPrefix("/") }.map { URL(fileURLWithPath:$0) }
        }
        return (board.pasteboardItems ?? []).compactMap { item in
            guard let path = item.string(forType:.fileURL) ?? item.string(forType:.URL),
                  let file = URL(string:path),file.isFileURL else { return nil }
            return file
        }
    }
    let layout:Layout
    let player:Player
    let shelf:Shelf
    var onAirDrop:([URL])->Void = { urls in
        DispatchQueue.main.async { PreviewController.shared.airDrop(urls) }
    }
    var entireShelf = false
    var activate:(()->Void)?
    private var prepared:(sequence:Int,target:Destination,files:[URL])?
    init(layout:Layout,player:Player,shelf:Shelf) {
        self.layout = layout
        self.player = player
        self.shelf = shelf
        super.init(frame:.zero)
        registerForDraggedTypes(Self.types)
    }
    required init?(coder:NSCoder) { fatalError() }
    override func draw(_ dirtyRect:NSRect) {
        NSColor.black.withAlphaComponent(0.012).setFill()
        dirtyRect.fill()
    }
    func reset() {
        prepared = nil
        layout.targeting = false
        layout.airTarget = false
    }
    private func operation(_ sender:NSDraggingInfo) -> NSDragOperation {
        let allowed = sender.draggingSourceOperationMask
        if allowed.contains(.copy) { return .copy }
        if allowed.contains(.link) { return .link }
        if allowed.contains(.generic) { return .generic }
        return []
    }
    func route(_ sender:NSDraggingInfo) -> Destination? {
        guard !(sender.draggingSource is FileSource), !operation(sender).isEmpty,
              let window = sender.draggingDestinationWindow else { return nil }
        let p = sender.draggingLocation
        if entireShelf { return bounds.contains(convert(p,from:nil)) ? .shelf : nil }
        let point = CGPoint(x:p.x-window.frame.width/2,y:window.frame.height-p.y)
        let frame = layout.bounds(music:player.compactMusic,files:min(shelf.files.count,Preferences.compactLimit))
        return layout.destination(point,frame:frame)
    }
    override func draggingEntered(_ sender:NSDraggingInfo) -> NSDragOperation {
        guard !(sender.draggingSource is FileSource),Self.accepts(sender.draggingPasteboard) else { return [] }
        prepared = nil
        activate?()
        return draggingUpdated(sender)
    }
    override func draggingUpdated(_ sender:NSDraggingInfo) -> NSDragOperation {
        let target = route(sender)
        if layout.targeting != (target != nil) { layout.targeting = target != nil }
        if layout.airTarget != (target == .airDrop) { layout.airTarget = target == .airDrop }
        return target == nil ? [] : operation(sender)
    }
    override func draggingExited(_ sender:NSDraggingInfo?) { reset() }
    override func draggingEnded(_ sender:NSDraggingInfo) { reset() }
    override func prepareForDragOperation(_ sender:NSDraggingInfo) -> Bool {
        guard let target = route(sender) else { return false }
        let files = Self.files(sender.draggingPasteboard)
        guard !files.isEmpty else { return false }
        prepared = (sender.draggingSequenceNumber,target,files)
        return true
    }
    override func performDragOperation(_ sender:NSDraggingInfo) -> Bool {
        if prepared?.sequence != sender.draggingSequenceNumber && !prepareForDragOperation(sender) { return false }
        guard let drop = prepared else { return false }
        reset()
        switch drop.target {
        case .airDrop: onAirDrop(drop.files)
        case .shelf: shelf.add(drop.files)
        }
        if !CommandLine.arguments.contains("--test") { feedback() }
        return true
    }
}

final class DropHost:NSHostingView<Notch> {
    weak var receiver:FileDropView?
    override func draggingEntered(_ sender:NSDraggingInfo) -> NSDragOperation { receiver?.draggingEntered(sender) ?? [] }
    override func draggingUpdated(_ sender:NSDraggingInfo) -> NSDragOperation { receiver?.draggingUpdated(sender) ?? [] }
    override func draggingExited(_ sender:NSDraggingInfo?) { receiver?.draggingExited(sender) }
    override func draggingEnded(_ sender:NSDraggingInfo) { receiver?.draggingEnded(sender) }
    override func prepareForDragOperation(_ sender:NSDraggingInfo) -> Bool { receiver?.prepareForDragOperation(sender) ?? false }
    override func performDragOperation(_ sender:NSDraggingInfo) -> Bool { receiver?.performDragOperation(sender) ?? false }
}
