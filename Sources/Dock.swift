import Cocoa
import SwiftUI
import ScreenCaptureKit

func attr(_ item: AXUIElement, _ key: String) -> CFTypeRef? {
    var result: CFTypeRef?
    AXUIElementCopyAttributeValue(item, key as CFString, &result)
    return result
}
func rect(_ item: AXUIElement) -> CGRect? {
    guard let p = attr(item,"AXPosition"), let s = attr(item,"AXSize") else { return nil }
    var point = CGPoint.zero, size = CGSize.zero
    guard AXValueGetValue(p as! AXValue,.cgPoint,&point), AXValueGetValue(s as! AXValue,.cgSize,&size) else {return nil}
    return CGRect(origin:point,size:size)
}
struct Target {
    var url: URL
    var app: NSRunningApplication? {
        NSWorkspace.shared.runningApplications.first { $0.bundleURL == url }
    }
    var name: String { app?.localizedName ?? url.deletingPathExtension().lastPathComponent }
    var icon: NSImage { app?.icon ?? NSWorkspace.shared.icon(forFile:url.path) }
}
struct Shot: Identifiable {
    let id: CGWindowID
    var image: NSImage?
    let offscreen: Bool
    let frame: CGRect
    let title: String
    var element:AXUIElement?=nil
    var fullscreen=false
    var sample=false
}
class StateModel: ObservableObject {
    @Published var target = Target(url:URL(fileURLWithPath:"/System/Library/CoreServices/Finder.app"))
    @Published var rim:CGImage?
    @Published var shots = [Shot]()
    @Published var size = min(2,max(0,UserDefaults.standard.integer(forKey:"previewSize")))
    @Published var limit:CGFloat=900
    var height: CGFloat { [96,126,162][size] }
    func tile(_ shot:Shot)->CGFloat {
        ceil(height * min(2.35,max(0.82,shot.frame.width/max(1,shot.frame.height)))) + 10
    }
    var total:CGFloat {shots.reduce(0){$0+tile($1)} + CGFloat(max(0,shots.count-1))*4}
    var width:CGFloat {min(limit,total)+20}
}
struct DockGlass:ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var solid
    let image:CGImage?
    @AppStorage("dockRefraction") private var enabled=false
    private let rim=RoundedRectangle(cornerRadius:DockLens.radius,style:.circular)

    @ViewBuilder func body(content:Content)->some View {
        if solid {
            content.background(Color(nsColor:.windowBackgroundColor),in:rim)
                .overlay(rim.strokeBorder(.primary.opacity(0.12),lineWidth:1))
        } else {
            content.glassEffect(.clear,in:rim)
                .overlay {
                    if enabled,let image {
                        Image(decorative:image,scale:1).resizable().padding(-DockLens.inset)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
        }
    }
}
struct DockCard: View {
    @ObservedObject var model:StateModel
    let owner:DockController
    @AppStorage("dockTitles") var titles=true
    var demo=false
    var sampleRim:CGImage?=nil
    var maxWidth:CGFloat?=nil
    var viewport:CGFloat {min(model.limit,model.total,maxWidth ?? .infinity)}
    @State var hovered:CGWindowID?
    var body:some View {
        if !model.shots.isEmpty {
            ScrollView(.horizontal,showsIndicators:model.total>viewport) {
                HStack(spacing:4) {
                    ForEach(model.shots) { shot in
                        let focus=hovered==shot.id
                        Button {if !demo {owner.showApp(shot)}} label:{
                            VStack(alignment:.leading,spacing:4) {
                                if titles {HStack(spacing:5) {
                                    Image(nsImage:model.target.icon).resizable().frame(width:16,height:16)
                                    Text(shot.title).font(.system(size:11,weight:.medium)).lineLimit(1).truncationMode(.middle)
                                    Spacer(minLength:0)
                                }.frame(height:18).padding(.horizontal,3)}
                                Group {
                                    if shot.sample {
                                        SampleDesktop()
                                    } else if let image=shot.image {
                                        Image(nsImage:image).resizable().scaledToFit()
                                    } else {
                                        HaloPlaceholder(fullscreen:shot.fullscreen,seed:shot.id)
                                    }
                                }.frame(width:model.tile(shot)-10,height:model.height)
                                 .clipShape(RoundedRectangle(cornerRadius:11,style:.continuous))
                            }.padding(5).frame(width:model.tile(shot))
                            .background(Color.accentColor.opacity(focus ? 0.08:0),in:RoundedRectangle(cornerRadius:17,style:.continuous))
                            .overlay {
                                if focus {RoundedRectangle(cornerRadius:17,style:.continuous).strokeBorder(Color.accentColor,lineWidth:2.5)}
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).onHover { inside in
                            withAnimation(.easeOut(duration:0.11)) {
                                if inside {hovered=shot.id} else if hovered==shot.id {hovered=nil}
                            }
                        }.accessibilityLabel(shot.title)
                    }
                }
            }.scrollDisabled(model.total<=viewport).frame(width:viewport,height:model.height+(titles ? 32:10))
            .padding(10)
            .modifier(DockGlass(image:demo ? sampleRim:model.rim))
            .padding(8)
        }
    }
}
class DockController: NSObject, ObservableObject {
    let model = StateModel()
    let panel = NSPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    @Published var accessibility=false
    @Published var recording=false
    var wait:Double {UserDefaults.standard.double(forKey:"dockDelay")}
    var active = false, pictures = false, busy = false
    var candidate: URL?
    var since = Date(), last = Date(), next = Date()
    var blocked: CGRect?
    var iconFrame = CGRect.zero
    var anchorScreen: NSScreen?

    var rimBusy=false
    var generation=0
    var fullscreenWindows=[pid_t:[AXUIElement]]()
    var known=[CGWindowID:SCWindow]()

    var bridge = CGRect.zero
    func start(_ enabled:Bool) {
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.level = .floating; panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.transient]
        panel.contentView = NSHostingView(rootView:DockCard(model:model,owner:self))
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(indexSpace),name:NSWorkspace.activeSpaceDidChangeNotification,object:nil)
        setEnabled(enabled)
        Timer.scheduledTimer(withTimeInterval:1,repeats:true) { [weak self] _ in
            guard let self,self.active else{return}
            self.updateAccess()
        }
        Timer.scheduledTimer(withTimeInterval:0.065,repeats:true) { [weak self] _ in self?.tick() }
        NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown]) { [weak self] event in
            guard let self else{return}
            guard self.active else{return}
            do {
                let p=NSEvent.mouseLocation
                self.blocked=self.iconFrame.contains(p) ? self.iconFrame.insetBy(dx:-5,dy:-5) : CGRect(x:p.x-36,y:p.y-36,width:72,height:72)

            }
            self.dismiss()
        }
    }
    func updateAccess(){
        let ax=AXIsProcessTrusted(),sc=CGPreflightScreenCaptureAccess()
        guard ax != accessibility || sc != recording else{return}
        accessibility=ax; recording=sc; pictures=sc
        indexSpace()
    }
    func setEnabled(_ enabled:Bool) {
        active=enabled; fullscreenWindows.removeAll();known.removeAll();dismiss()
        if enabled {updateAccess();indexSpace()}
    }
    func resize(_ size:Int){
        model.size=size; UserDefaults.standard.set(size,forKey:"previewSize");dismiss()
    }
    @objc func indexSpace(){
        dismiss()
        guard active,accessibility,UserDefaults.standard.bool(forKey:"dockOtherSpaces") else{known.removeAll();fullscreenWindows.removeAll();return}
        fullscreenWindows=fullscreenWindows.filter{NSRunningApplication(processIdentifier:$0.key) != nil}
        if let pid=NSWorkspace.shared.frontmostApplication?.processIdentifier {
            let app=AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app,0.15)
            let focused=attr(app,"AXFocusedWindow")
            if let focused,CFGetTypeID(focused)==AXUIElementGetTypeID() {
                let window=focused as! AXUIElement
                if attr(window,"AXFullScreen") as? Bool == true {
                    var saved=fullscreenWindows[pid] ?? []
                    saved.removeAll{CFEqual($0,window) || attr($0,"AXFullScreen") as? Bool != true}
                    saved.append(window)
                    fullscreenWindows[pid]=saved
                }
            }
        }
        guard pictures else{return}
        // Remember window handles only. Pixels are requested exclusively on hover.
        Task { @MainActor in
            guard let content=try? await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true),active else{return}
            known=known.filter { _,w in w.owningApplication.flatMap{NSRunningApplication(processIdentifier:$0.processID)} != nil }
            for w in content.windows where w.windowLayer==0 && w.frame.width>90 && w.frame.height>60 {known[w.windowID]=w}
            if known.count>256 {known.removeAll()}
        }
    }
    func dismiss(){generation+=1;panel.orderOut(nil);model.rim=nil;model.shots=[];candidate=nil;bridge = .zero;next = .distantPast}
    func select(_ t:Target){if model.target.url != t.url {generation+=1;panel.orderOut(nil);model.rim=nil;model.shots=[];model.target=t;next = .distantPast}}
    func present(_ frame:CGRect){
        let visible=panel.isVisible
        model.rim=nil
        panel.setFrame(frame,display:true)
        if !visible {
            panel.alphaValue=0;panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { c in c.duration=0.14;panel.animator().alphaValue=1 }
        }
    }
    func requestAccess(_ screen:Bool) {
        if screen {
            // Request the same ScreenCaptureKit service used for Dock thumbnails.
            Task { @MainActor in
                _ = try? await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
                updateAccess()
                if !recording {openRecordingSettings()}
            }
            return
        }
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt":true] as CFDictionary)
        updateAccess()
        if !accessibility {
            let page="Privacy_Accessibility"
            if let url=URL(string:"x-apple.systempreferences:com.apple.preference.security?"+page) {NSWorkspace.shared.open(url)}
        }
    }
    func openRecordingSettings(){
        if let url=URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
    func showApp(_ shot:Shot?){
        let target=model.target
        dismiss()
        guard let app=target.app else {NSWorkspace.shared.open(target.url);return}
        app.unhide();app.activate(options:[])
        if let shot,AXIsProcessTrusted() {
            let ax=AXUIElementCreateApplication(app.processIdentifier)
            let windows=attr(ax,"AXWindows") as? [AXUIElement] ?? []
            let titled=windows.filter{!shot.title.isEmpty && (attr($0,"AXTitle") as? String)==shot.title}
            let matching=windows.filter{rect($0)==shot.frame}
            if let w=shot.element ?? titled.first(where:{rect($0)==shot.frame}) ?? (titled.count==1 ? titled.first : nil) ?? (matching.count==1 ? matching.first : nil) {
                if attr(w,"AXMinimized") as? Bool == true {
                    AXUIElementSetAttributeValue(w,"AXMinimized" as CFString,kCFBooleanFalse)
                }
                AXUIElementSetAttributeValue(w,"AXMain" as CFString,kCFBooleanTrue)
                AXUIElementPerformAction(w,"AXRaise" as CFString)
            }
        }
    }
    func tick(){
        guard active,accessibility,let top=NSScreen.screens.first?.frame.maxY else{return}

        let p=NSEvent.mouseLocation
        guard let screen=NSScreen.screens.first(where:{$0.frame.contains(p)}) else{return}
        let f=screen.frame
        if let area=blocked {
            if area.contains(p) {return}
            blocked=nil
        }
        if NSEvent.pressedMouseButtons != 0 && !panel.frame.contains(p) {
            dismiss();return
        }
        if panel.isVisible && panel.frame.contains(p) {last=Date();refresh();return}
        if min(p.y-f.minY,p.x-f.minX,f.maxX-p.x)<135, NSEvent.pressedMouseButtons==0 {
            var item:AXUIElement?
            AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(),Float(p.x),Float(top-p.y),&item)
            if let item,attr(item,"AXSubrole") as? String == "AXApplicationDockItem",
               let url=attr(item,"AXURL") as? URL,let r=rect(item) {
                last=Date()
                if candidate != url {candidate=url;since=Date();generation+=1;return}
                guard Date().timeIntervalSince(since)>(panel.isVisible ? min(0.1,wait) : wait) else{return}
                select(Target(url:url))
                if model.target.app==nil {if panel.isVisible {dismiss()};return}
                if model.limit != f.width-64 {model.limit=f.width-64}
                let icon=CGRect(x:r.minX,y:top-r.maxY,width:r.width,height:r.height)
                iconFrame=icon;anchorScreen=screen
                position()
                refresh();return
            }
        }
        candidate=nil
        if panel.isVisible && !bridge.contains(p) && Date().timeIntervalSince(last)>0.32 {dismiss()}
    }
    func position(){
        guard !model.shots.isEmpty,let screen=anchorScreen else{return}
        let f=screen.frame,icon=iconFrame
        let h:CGFloat=model.height+(UserDefaults.standard.object(forKey:"dockTitles") as? Bool == false ? 46:68)
        let width=model.width+16
        var x=icon.midX-width/2,y=icon.maxY+28
        if icon.minY>f.minY+10 && (icon.minX<f.minX+10 || icon.maxX>f.maxX-10) {
            x=icon.midX<f.midX ? icon.maxX+28 : icon.minX-width-28;y=icon.midY-h/2
        }
        let frame=CGRect(x:max(f.minX,min(x,f.maxX-width)),y:max(f.minY,min(y,screen.visibleFrame.maxY-h)),width:width,height:h).integral
        bridge=icon.union(frame).intersection(icon.insetBy(dx:-24,dy:-36))
        if !panel.isVisible || panel.frame != frame {present(frame)}
    }
    private func isEmptyFrame(_ image:CGImage)->Bool {
        var bytes=[UInt8](repeating:0,count:256)
        return bytes.withUnsafeMutableBytes { buffer in
            guard let ctx=CGContext(data:buffer.baseAddress,width:8,height:8,bitsPerComponent:8,bytesPerRow:32,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{return false}
            ctx.draw(image,in:CGRect(x:0,y:0,width:8,height:8))
            return !buffer.indices.contains{$0%4 != 3 && buffer[$0]>3}
        }
    }
    func refresh(){
        guard !busy,Date()>next,let pid=model.target.app?.processIdentifier else{return}
        let token=generation
        let cadence=UserDefaults.standard.double(forKey:"dockCadence")
        busy=true; next=Date().addingTimeInterval(cadence>0 ? max(0.5,cadence) : 1)
        Task { @MainActor in
            defer {busy=false}
            do {
                let result=pictures ? try? await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:false) : nil
                let content=result?.windows ?? []
                var shots=[Shot]()
                @MainActor func valid()->Bool {
                    active && generation==token && model.target.app?.processIdentifier==pid &&
                    (candidate==model.target.url || panel.isVisible)
                }
                guard valid() else{return}
                let ax=AXUIElementCreateApplication(pid)
                AXUIElementSetMessagingTimeout(ax,0.15)
                let listed=attr(ax,"AXWindows") as? [AXUIElement]
                var accessible=listed ?? []
                for window in fullscreenWindows[pid] ?? [] where !accessible.contains(where:{CFEqual($0,window)}) && attr(window,"AXFullScreen") as? Bool == true {
                    accessible.append(window)
                }
                let windows=accessible.filter { w in
                    if attr(w,"AXFullScreen") as? Bool == true {return true}
                    guard let r=rect(w),r.width>90,r.height>60 else{return false}
                    let kind=attr(w,"AXSubrole") as? String
                    return kind=="AXStandardWindow" || kind=="AXDialog" || attr(w,"AXFullScreen") as? Bool == true
                }
                let otherSpaces=UserDefaults.standard.bool(forKey:"dockOtherSpaces")
                var pool=SpaceWindow.catalog(pids:[pid],shared:content,otherSpaces:otherSpaces)[pid] ?? []
                for w in content where w.owningApplication?.processID==pid && w.windowLayer==0 {
                    known[w.windowID]=w
                }
                var pairs=[(AXUIElement?,SpaceWindow?,CGRect,String)]()
                for element in windows {
                    guard let frame=rect(element) ?? anchorScreen?.frame else{continue}
                    let title=attr(element,"AXTitle") as? String ?? ""
                    let index=SpaceWindow.match(in:pool,title:title,frame:frame)
                    let item=index.map{pool.remove(at:$0)}
                    guard otherSpaces || item?.visible==true else{continue}
                    pairs.append((element,item,frame,title.isEmpty ? (item?.title ?? model.target.name):title))
                }
                // An off-Space window may have neither an AX handle nor an SCWindow.
                // Keep the WindowServer ID so it still gets a stable placeholder card.
                for item in pool where item.include(otherSpaces:otherSpaces,identified:false) {
                    if item.visible && !windows.isEmpty {continue}
                    pairs.append((nil,item,item.frame,item.title))
                }
                var captures=[(Int,SCWindow)]()
                for (element,item,frame,title) in pairs {
                    let id=item?.id ?? (0x80000000 | UInt32(truncatingIfNeeded:CFHash(element)))
                    let full=item?.full==true || (element.map{attr($0,"AXFullScreen") as? Bool == true} ?? false)
                    let previous=pictures ? model.shots.first{$0.id==id && $0.title==title} : nil
                    if pictures,let source=known[id],source.owningApplication?.processID==pid {
                        captures.append((shots.count,source))
                    }
                    shots.append(Shot(id:id,image:previous?.image,offscreen:item?.visible != true,frame:frame,title:title.isEmpty ? model.target.name:title,element:element,fullscreen:full))
                }
                guard valid() else{return}
                let prior=model.shots.map(\.id)
                func ordered(_ items:[Shot])->[Shot] {
                    items.sorted{(prior.firstIndex(of:$0.id) ?? Int.max) < (prior.firstIndex(of:$1.id) ?? Int.max)}
                }
                if shots.isEmpty {panel.orderOut(nil); model.rim=nil; model.shots=[];return}
                // Publish discovery before capture so a slow Space cannot stall the strip.
                model.shots=ordered(shots)
                position()
                updateRim(result,token:token)
                for (index,w) in captures {
                    guard valid() else{return}
                    if pictures {
                        let frame=shots[index].frame
                        let config=SCStreamConfiguration()
                        config.width=Int(min(640,360*frame.width/frame.height))
                        config.height=max(1,Int(CGFloat(config.width)*frame.height/frame.width))
                        config.showsCursor=false;config.ignoreShadowsSingleWindow=true
                        if let image=try? await SCScreenshotManager.captureImage(contentFilter:SCContentFilter(desktopIndependentWindow:w),configuration:config){
                            if !isEmptyFrame(image) {shots[index].image=NSImage(cgImage:image,size:.zero)}
                        }
                    }
                    guard valid() else{return}
                    model.shots=ordered(shots)
                }
            }
        }
    }
}
