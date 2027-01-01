import Cocoa

let state = StateModel()
state.limit = 800
for size in 0...2 {
    state.size = size
    state.shots = []
    precondition(state.total == 0)
    for count in 1...20 {
        let old = state.width
        let frame = CGRect(x:0,y:0,width:count.isMultiple(of:2) ? 900:1600,height:1000)
        state.shots.append(Shot(id:UInt32(count),image:nil,offscreen:true,frame:frame,title:"Sample",fullscreen:true))
        precondition(state.width > old || state.width == state.limit+20)
        precondition(state.width <= state.limit+20)
        if count == 2 {precondition(state.tile(state.shots[0]) > state.tile(state.shots[1]))}
    }
}
print("Dock sizing checks passed")

let normal=CGRect(x:50,y:100,width:820,height:450)
let local=SpaceWindow(id:1,frame:normal,title:"First",visible:true,remote:false,full:false)
let remote=SpaceWindow(id:2,frame:normal,title:"Second",visible:false,remote:true,full:false)
let untitled=SpaceWindow(id:3,frame:normal,title:"",visible:false,remote:true,full:true)
let hidden=SpaceWindow(id:4,frame:normal,title:"",visible:false,remote:false,full:false)
precondition(SpaceWindow.match(in:[local,remote],title:"Second",frame:normal)==1)
precondition(remote.include(otherSpaces:true,identified:false))
precondition(untitled.include(otherSpaces:true,identified:false))
precondition(!hidden.include(otherSpaces:true,identified:false))
precondition(!remote.include(otherSpaces:false,identified:true))
precondition(local.include(otherSpaces:false,identified:true))
print("Cross-Space matching and visibility checks passed")

let layout:[String:Any]=["fs_wid":999,"TileLayoutManager":["TileSpaces":[["TileWindowID":74],["TileWindowID":92]]]]
precondition(SpaceWindow.Membership.tiles(layout)==Set([74,92]))
precondition(SpaceWindow.Membership.tiles([:]).isEmpty)
let mixed=[74,75,78,7785,92].map{ id in
    SpaceWindow(id:UInt32(id),frame:normal,title:"Same title",visible:false,remote:true,full:true,isTile:[74,92].contains(id))
}
precondition(mixed.filter{$0.include(otherSpaces:true,identified:false)}.map(\.id)==[74,92])
precondition(mixed.filter{$0.include(otherSpaces:false,identified:false)}.isEmpty)
print("Full-screen helper and Split View checks passed")

if CommandLine.arguments.contains("--live") {
    let pids=Set(NSWorkspace.shared.runningApplications.filter{$0.activationPolicy == .regular}.map(\.processIdentifier))
    let list=SpaceWindow.catalog(pids:pids,shared:[],otherSpaces:true).values.flatMap{$0}
    print("WindowServer inventory:",list.count,"visible:",list.filter(\.visible).count,"remote:",list.filter(\.remote).count,"full-screen remote:",list.filter{$0.remote && $0.full}.count)
}

// Run the actual hover model without showing a panel or requesting a screenshot.
if CommandLine.arguments.contains("--live") {
    UserDefaults.standard.register(defaults:["dockOtherSpaces":true])
    let _=NSApplication.shared
    let apps=NSWorkspace.shared.runningApplications.filter{$0.activationPolicy == .regular}
    let catalog=SpaceWindow.catalog(pids:Set(apps.map(\.processIdentifier)),shared:[],otherSpaces:true)
    let controller=DockController()
    controller.active=true
    controller.pictures=false
    var checked=0
    for app in apps {
        let expected=Set((catalog[app.processIdentifier] ?? []).filter(\.remote).map(\.id))
        guard !expected.isEmpty,let url=app.bundleURL else{continue}
        controller.select(Target(url:url))
        controller.candidate=url
        controller.refresh()
        let deadline=Date().addingTimeInterval(3)
        while controller.busy && Date()<deadline {RunLoop.main.run(until:Date().addingTimeInterval(0.02))}
        let cards=Set(controller.model.shots.map(\.id))
        guard expected.isSubset(of:cards) else{print("Missing cards:",expected.subtracting(cards).count);exit(1)}
        if app.bundleIdentifier=="com.apple.Safari" {print("Safari cards:",cards.count,"remote:",expected.count)}
        checked+=expected.count
    }
    print("Off-Space IDs represented in the Dock card model with capture disabled:",checked)
}

// A stripe crossing the lens must shift near the rim, never across the center.
let lensSize=CGSize(width:264,height:164)
let pattern=CGContext(data:nil,width:528,height:328,bitsPerComponent:8,bytesPerRow:528*4,space:DockLens.colorSpace,bitmapInfo:DockLens.format)!
pattern.scaleBy(x:2,y:2)
for i in 0..<40 {
    pattern.setFillColor(i%2==0 ? NSColor.systemTeal.cgColor:NSColor.systemIndigo.cgColor)
    pattern.fill(CGRect(x:i*8,y:0,width:8,height:164))
}
pattern.setFillColor(NSColor.white.cgColor)
for i in 0..<12 {pattern.fill(CGRect(x:0,y:i*14,width:264,height:2))}
let original=pattern.makeImage()!
let edge=DockLens.render(original,points:lensSize)!
let bytes=edge.dataProvider!.data!
let ptr=CFDataGetBytePtr(bytes)!
func alpha(_ x:Int,_ y:Int)->UInt8 {ptr[y*edge.bytesPerRow+x*4+3]}
precondition(alpha(0,0)==0 && alpha(264,164)==0 && alpha(16,16)==0)
precondition(alpha(20,160)>150 && alpha(160,20)>150 && alpha(34,34)>100)
precondition(DockLens.crop(frame:CGRect(x:-900,y:50,width:300,height:140),screen:CGRect(x:-1440,y:-100,width:1440,height:900))==CGRect(x:540,y:610,width:300,height:140))
let from=original.dataProvider!.data!
let source=CFDataGetBytePtr(from)!
let testOffset=164*edge.bytesPerRow+20*4
precondition(abs(Int(ptr[testOffset+1])*255/Int(ptr[testOffset+3])-Int(source[testOffset+1]))>25)
pattern.draw(edge,in:CGRect(origin:.zero,size:lensSize))
try! NSBitmapImageRep(cgImage:pattern.makeImage()!).representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"build/lens-test.png"))
print("Refraction displacement, transparent center, corners and display coordinates passed")
