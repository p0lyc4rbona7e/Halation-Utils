import SwiftUI

@MainActor
func checkShelfExtras(_ sample:URL,player:Player) {
    let folder = URL(fileURLWithPath:"build").appendingPathComponent(UUID().uuidString,isDirectory:true)
    try! FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    let name = UUID().uuidString
    let prefs = UserDefaults(suiteName:name)!
    let shelf = Shelf(prefs)
    let watcher = ScreenshotWatcher()
    defer {
        watcher.stop()
        try? FileManager.default.removeItem(at:folder)
        prefs.removePersistentDomain(forName:name)
    }
    let data = try! Data(contentsOf:sample)
    try! data.write(to:folder.appendingPathComponent("Screenshot 2026-01-01 at 11.23.45.png"))
    var received = [URL]()
    watcher.receive = { received.append($0); shelf.add([$0]) }
    RunLoop.main.run(until:Date().addingTimeInterval(0.05))
    watcher.configure(true,directory:folder)
    RunLoop.main.run(until:Date().addingTimeInterval(0.3))
    let url = folder.appendingPathComponent("Screenshot 2026-01-01 at 12.34.56.png")
    try! data.write(to:url,options:.atomic)
    try! data.write(to:folder.appendingPathComponent("photo.png"))
    RunLoop.main.run(until:Date().addingTimeInterval(0.8))
    precondition(received.map(\.lastPathComponent) == [url.lastPathComponent],watcher.note)
    watcher.configure(false)
    try! data.write(to:folder.appendingPathComponent("Screenshot 2026-01-01 at 12.34.57.png"))
    RunLoop.main.run(until:Date().addingTimeInterval(0.4))
    precondition(received.count == 1)
    shelf.togglePin(received[0])
    var shake = DragShake()
    for i in 0...12 {
        precondition(!shake.sample(CGPoint(x:i*40,y:i%2*6),Double(i)*0.05))
    }
    shake = DragShake()
    for i in 0...4 {
        precondition(shake.sample(CGPoint(x:12,y:i%2*62),Double(i)*0.11) == (i == 4))
    }
    let floating = FloatingShelf(shelf:shelf,player:player)
    floating.checkDrop(sample)
    precondition(shelf.files.count == 2 && Shelf(prefs).pinned(received[0]))
    let testFrame = CGRect(x:-1920,y:80,width:1920,height:1080)
    precondition(testFrame.containsPointer(CGPoint(x:-960,y:1160)))
    precondition(ExternalNotch.atEdge(CGPoint(x:-960,y:1148),frame:testFrame))
    precondition(ExternalNotch.atEdge(CGPoint(x:-960,y:1159),frame:testFrame))
    precondition(!ExternalNotch.atEdge(CGPoint(x:-960,y:1140),frame:testFrame))
    precondition(!ExternalNotch.atEdge(CGPoint(x:-1100,y:1159),frame:testFrame))
    let external = ExternalNotch(shelf:shelf,player:player)
    let screen = NSScreen.screens.last!
    let flight = ScreenshotFlight()
    flight.fly(url,on:screen,to:CGPoint(x:screen.frame.midX,y:screen.frame.maxY-16))
    RunLoop.main.run(until:Date().addingTimeInterval(0.19))
    precondition(flight.active || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    external.show(screen,primary:Layout())
    RunLoop.main.run(until:Date().addingTimeInterval(0.38))
    precondition(external.visible && external.layout.expanded && external.layout.slide == 0)
    if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
        external.hide(manual:false)
        RunLoop.main.run(until:Date().addingTimeInterval(0.08))
        external.tick(CGPoint(x:screen.frame.midX,y:screen.frame.maxY),screen:screen,primary:Layout(),now:10)
        RunLoop.main.run(until:Date().addingTimeInterval(0.32))
        precondition(external.visible && external.layout.slide == 0)
    }
    external.hide()
    RunLoop.main.run(until:Date().addingTimeInterval(0.34))
    precondition(!external.visible && external.layout.expanded && !flight.active)
    print("Screenshot watch, shake, floating drops, shared pins and slide checks passed. Displays:",NSScreen.screens.count)
}
