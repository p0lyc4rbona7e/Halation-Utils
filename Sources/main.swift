import SwiftUI
import ServiceManagement

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let dock=DockController()
    var notchEnabled=UserDefaults.standard.bool(forKey:"notchEnabled")
    var dockEnabled=UserDefaults.standard.bool(forKey:"dockEnabled")
    let layout = Layout(), shelf = Shelf(), player = Player()
    let panel = NotchPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    private lazy var receiver = FileDropView(layout:layout,player:player,shelf:shelf)
    private lazy var dropWindow:NSPanel = {
        let window = NSPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.hidesOnDeactivate = false
        window.animationBehavior = .none
        window.level = .popUpMenu + 1
        window.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.canJoinAllApplications,.stationary,.ignoresCycle]
        window.contentView = receiver
        return window
    }()
    private var nativeScreen:NSScreen?
    private var screens = [NSScreen]()
    private lazy var external = ExternalNotch(shelf:shelf,player:player)
    private var magic:FloatingShelf?
    private let flight = ScreenshotFlight()
    private var releaseTime:Date?
    private var receiving = false
    let status = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
    var anchor = NSPoint.zero
    var entered: Date?, left: Date?
    var dismissed = false, choosing = false
    private var hiddenForFullScreen = false
    private var previousWidth:CGFloat = 0
    private var settingsWindow:NSWindow?
    var overlay:DisplayOverlay?
    let login = SMAppService.mainApp
    var installed: Bool {
        let path = Bundle.main.bundlePath
        return path.hasPrefix("/Applications/") || path.hasPrefix(NSHomeDirectory()+"/Applications/")
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        Preferences.register()
        if CommandLine.arguments.contains("--login-status") {
            print("Open at login enabled:",login.status == .enabled,"Approval needed:",login.status == .requiresApproval)
            exit(0)
        }
        if CommandLine.arguments.contains("--overlay-test") {
            configureOverlay()
            position()
            guard nativeScreen != nil else { exit(0) }
            panel.orderFrontRegardless()
            overlay = DisplayOverlay(panel)
            RunLoop.main.run(until:Date().addingTimeInterval(0.3))
            print("Independent layer",overlay?.independent == true,"visible",panel.isVisible,"on screen",panel.occlusionState.contains(.visible))
            panel.orderOut(nil)
            overlay = nil
            exit(0)
        }
        if CommandLine.arguments.contains("--test") { test(); return }
        if NSRunningApplication.runningApplications(withBundleIdentifier:Bundle.main.bundleIdentifier ?? "").count > 1 {
            NSApp.terminate(nil); return
        }
        status.button?.image=Halo.symbol
        status.button?.toolTip="Halation Utils"
        dock.start(dockEnabled)
        let menu = NSMenu()
        menu.delegate = self
        status.menu = menu
        layout.restore()
        layout.changed = { [weak self] in
            guard let self else { return }
            self.resize()
            self.external.sync(self.layout)
        }
        external.layout.choose = { [weak self] in self?.pick() }
        layout.toggle = { [weak self] in self?.expand() }
        layout.close = { [weak self] in self?.collapse() }
        layout.choose = { [weak self] in self?.pick() }
        configureOverlay()
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(spaceChanged),name:NSWorkspace.activeSpaceDidChangeNotification,object:nil)
        let host = DropHost(rootView:Notch(layout:layout,shelf:shelf,player:player))
        host.sizingOptions = []
        host.receiver = receiver
        panel.contentView = host
        host.registerForDraggedTypes(FileDropView.types)
        receiver.activate = { [weak self] in
            guard let self,!self.receiving else { return }
            DispatchQueue.main.async {
                if NSEvent.pressedMouseButtons & 1 != 0 { self.beginReceiving() }
            }
        }
        PreviewController.shared.install(panel)
        position()
        ScreenshotWatcher.shared.receive = { [weak self] file in
            guard let self,self.notchEnabled,UserDefaults.standard.bool(forKey:"autoScreenshots") else { return }
            self.shelf.add([file])
            guard let screen = self.screens.first(where:{ $0.frame.containsPointer(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
            if screen == self.nativeScreen && self.hiddenForFullScreen { return }
            let frame = self.layout.bounds(music:self.player.compactMusic,files:min(self.shelf.files.count,Preferences.compactLimit))
            let compact = screen == self.nativeScreen && !self.layout.expanded && self.layout.shows(.files) && Preferences.compactLimit > 0
            let x = compact ? self.anchor.x+frame.maxX-26-14*CGFloat(max(0,min(self.shelf.files.count,Preferences.compactLimit)-1)) : screen.frame.midX
            self.flight.fly(file,on:screen,to:CGPoint(x:x,y:screen.frame.maxY-16))
        }
        if notchEnabled { ScreenshotWatcher.shared.configure(UserDefaults.standard.bool(forKey:"autoScreenshots")) }
        NotificationCenter.default.addObserver(self,selector:#selector(position),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        let timer = Timer(timeInterval:1.0/60.0,repeats:true) { [weak self] _ in self?.hover() }
        RunLoop.main.add(timer,forMode:.common)
        Timer.scheduledTimer(withTimeInterval:2,repeats:true) { [weak self] _ in if self?.notchEnabled == true {self?.player.tick()} }
        if notchEnabled {player.tick()}
        Timer.scheduledTimer(withTimeInterval:0.5,repeats:true) { [weak self] _ in self?.refreshActivities() }
        if notchEnabled {Meter.shared.configure()}
        let prefs = UserDefaults.standard
        if installed && CommandLine.arguments.contains("--transfer-login") && login.status != .enabled && login.status != .requiresApproval {setLogin(true)}
        if !prefs.bool(forKey:"welcomed") || CommandLine.arguments.contains("--settings") {
            prefs.set(true,forKey:"welcomed")
            DispatchQueue.main.async {self.openSettings()}
        }
        if installed {
            prefs.set(login.status.rawValue,forKey:"registrationState")
            prefs.set(login.status == .enabled,forKey:"loginEnabled")
        }
        if !installed && Bundle.main.bundlePath.hasPrefix("/Volumes/") {
            alert("Install Halation Utils","Drag Halation Utils into Applications, then open that copy to enable Open at Login.")
            NSApp.terminate(nil)
        }
    }
    private func configureOverlay() {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.canHide = false
        panel.isMovable = false
        panel.animationBehavior = .none
        // Keep the overlay above the transitioning desktops but below the screen saver.
        panel.level = .statusBar + 1
        panel.collectionBehavior = [.stationary, .ignoresCycle]
    }
    private func attachOverlay() {
        overlay = DisplayOverlay(panel)
        if overlay == nil {
            panel.collectionBehavior = [.stationary,.ignoresCycle,.canJoinAllSpaces,.canJoinAllApplications,.fullScreenAuxiliary]
            panel.orderFrontRegardless()
        }
        UserDefaults.standard.set(overlay?.independent == true,forKey:"independentOverlay")
    }
    func applicationWillTerminate(_ notification:Notification) {
        ScreenshotWatcher.shared.stop()
        flight.stop()
        Meter.shared.stop()
        panel.orderOut(nil)
        overlay = nil
    }
    private func refreshActivities() {
        guard notchEnabled else{return}
        let activity = Activity.shared
        activity.tick(shelf:shelf)
        if notchEnabled { ScreenshotWatcher.shared.configure(UserDefaults.standard.bool(forKey:"autoScreenshots")) }
        if previousWidth != layout.indicatorWidth {
            previousWidth = layout.indicatorWidth
            if !layout.expanded && !layout.dropping { resize() }
        }
        var hide = false
        if UserDefaults.standard.bool(forKey:"hideFullScreen"),
           let screen = nativeScreen,
           let main = NSScreen.screens.first,
           let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != ProcessInfo.processInfo.processIdentifier,
           let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] {
            let target = CGRect(x:screen.frame.minX,y:main.frame.maxY-screen.frame.maxY,width:screen.frame.width,height:screen.frame.height)
            hide = windows.contains { window in
                guard window[kCGWindowOwnerPID as String] as? Int32 == front.processIdentifier,
                      window[kCGWindowLayer as String] as? Int == 0,
                      let raw = window[kCGWindowBounds as String] as? [String:Any],
                      let rect = CGRect(dictionaryRepresentation:raw as CFDictionary) else { return false }
                return rect.contains(target.insetBy(dx:1,dy:1))
            }
        }
        if hide != hiddenForFullScreen {
            hiddenForFullScreen = hide
            panel.ignoresMouseEvents = hide
            panel.alphaValue = hide ? 0 : 1
        }
    }
    @objc private func spaceChanged() {
        guard notchEnabled else{return}
        if nativeScreen == nil || overlay?.independent == true { return }
        // Keep the existing view, drag state and spring animation intact.
        guard !NSApp.isHidden else { return }
        panel.orderFrontRegardless()
        panel.displayIfNeeded()
    }
    @objc func position() {
        guard notchEnabled else{return}
        screens = NSScreen.screens
        external.hide(immediately:true)
        magic?.close()
        flight.stop()
        stopReceiving()
        nativeScreen = screens.first(where: { $0.supportsClosedNotch })
        guard let screen = nativeScreen else {
            panel.orderOut(nil)
            overlay = nil
            layout.expanded = false
            layout.pinned = false
            return
        }
        anchor = NSPoint(x:screen.frame.midX,y:screen.frame.maxY)
        if let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea, screen.safeAreaInsets.top > 0 {
            layout.gap = r.minX - l.maxX
            anchor.x = (r.minX + l.maxX)/2
            layout.bar = screen.safeAreaInsets.top
        } else { layout.gap = 16; layout.bar = 24 }
        resize()
        if !panel.isVisible && !CommandLine.arguments.contains("--test") && !CommandLine.arguments.contains("--overlay-test") {
            panel.orderFrontRegardless()
            attachOverlay()
        }
    }
    func resize() {
        // Hold the top edge and rendering surface fixed through opens, reversals and drops.
        let w = max(layout.openWidth+36,layout.canvas+140)
        let h = layout.bar+layout.style.depth+22
        panel.setFrame(NSRect(x:anchor.x-w/2,y:anchor.y-h,width:w,height:h),display:true)
    }
    private func beginReceiving() {
        guard notchEnabled else{return}
        guard nativeScreen != nil else { return }
        releaseTime = nil
        if !layout.expanded { showDrop(true) }
        let area = layout.bounds(music:player.compactMusic,files:min(shelf.files.count,Preferences.compactLimit))
        let half = max(-area.minX,area.maxX) + (layout.expanded ? 0 : 54)
        let height = area.height+(layout.expanded ? 0 : 22)
        let frame = NSRect(x:anchor.x-half,y:anchor.y-height,width:2*half,height:height)
        if dropWindow.frame != frame { dropWindow.setFrame(frame,display:true) }
        if !receiving {
            receiving = true
            dropWindow.orderFrontRegardless()
        }
    }
    private func stopReceiving() {
        guard receiving else { return }
        dropWindow.orderOut(nil)
        receiver.reset()
        releaseTime = nil
        receiving = false
        if layout.dropping { showDrop(false); dismissed = true; left = Date() }
    }
    func showDrop(_ show:Bool) {
        guard show != layout.dropping else { return }
        withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .spring(response:0.24,dampingFraction:0.85)) {
            layout.dropping = show
        }
    }
    private func trackExit(_ now:Date,pressed:Bool) {
        dismissed = false
        entered = nil
        if left == nil { left = now }
        if layout.expanded && !layout.pinned && !pressed && now.timeIntervalSince(left!) > NotchMotion.leaveDelay {
            collapse(manual:false)
        }
    }
    func hover() {
        guard notchEnabled else{return}
        let pt = NSEvent.mouseLocation
        let nowSeconds = ProcessInfo.processInfo.systemUptime
        let pressed = NSEvent.pressedMouseButtons & 1 != 0
        if UserDefaults.standard.bool(forKey:"magicShelf") {
            if magic == nil { magic = FloatingShelf(shelf:shelf,player:player) }
            magic?.tick(pt,pressed:pressed,now:nowSeconds)
        } else if let magic {
            magic.close()
            self.magic = nil
        }
        if choosing || FileSource.trackingMenu || PaneSwipe.shared.tracking { stopReceiving(); return }
        let current = screens.first { $0.frame.containsPointer(pt) }
        external.tick(pt,screen:current,primary:layout,now:nowSeconds)
        guard let nativeScreen,!hiddenForFullScreen else { stopReceiving(); return }
        if current != nativeScreen {
            stopReceiving()
            trackExit(Date(),pressed:pressed)
            return
        }
        let x = pt.x - anchor.x
        let y = max(0,anchor.y-pt.y)
        let edge = layout.bounds(music:player.compactMusic,files:min(shelf.files.count,Preferences.compactLimit))
        let inside = layout.hoverContains(CGPoint(x:x,y:y),frame:edge)
        // Let clicks pass through the transparent portion of the fixed canvas.
        if !pressed && panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }
        var pull:CGFloat = 0
        if !layout.expanded && !layout.dropping && y < layout.bar+24 && UserDefaults.standard.bool(forKey:"magnet") && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let distance = max(0,max(edge.minX-x,x-edge.maxX))
            pull = max(-1,min(1,x/(layout.gap/2))) * max(0,1-distance/24) * max(0,1-y/(layout.bar+24))
        }
        if abs(layout.pull-pull) > 0.025 || (pull == 0 && layout.pull != 0) { layout.pull = pull }
        if NSEvent.pressedMouseButtons & 1 != 0 {
            let near = x >= edge.minX-115 && x <= edge.maxX+115 && y < max(106,edge.height+15) && pt.y <= anchor.y
            if near && !FileSource.dragging && (receiving || layout.targeting || FileDropView.accepts(NSPasteboard(name:.drag))) {
                entered = nil
                layout.track(CGPoint(x:x,y:y),frame:edge)
                beginReceiving()
                return
            }
            if !near { stopReceiving() }
            if !layout.expanded { return }
        } else if receiving {
            // Releasing the button precedes AppKit's prepare/perform callbacks.
            if releaseTime == nil { releaseTime = Date() }
            if Date().timeIntervalSince(releaseTime!) < 0.18 { return }
            stopReceiving()
        }
        if layout.targeting { return }
        let now = Date()
        if inside {
            left = nil
            if entered == nil { entered = now }
            if !dismissed && !layout.expanded && UserDefaults.standard.bool(forKey:"expandOnHover") && now.timeIntervalSince(entered!) > UserDefaults.standard.double(forKey:"hoverTime") { expand() }
        } else {
            trackExit(now,pressed:pressed)
        }
    }
    func expand() {
        guard nativeScreen != nil,!layout.expanded else { return }
        left = nil
        withAnimation(NotchMotion.open) { layout.expanded = true }
    }
    func collapse(manual:Bool = true) {
        dismissed = manual
        layout.pinned = false
        withAnimation(NotchMotion.close) { layout.expanded = false }
    }
    @objc func pick() {
        choosing = true
        let dialog = NSOpenPanel()
        dialog.allowsMultipleSelection = true
        dialog.canChooseDirectories = true
        dialog.prompt = "Add to Shelf"
        NSApp.activate(ignoringOtherApps:true)
        if dialog.runModal() == .OK { shelf.add(dialog.urls); Activity.shared.select(.files); if !external.visible { expand() } }
        choosing = false; left = nil
    }
    func menuNeedsUpdate(_ menu:NSMenu) {
        menu.removeAllItems()
        func add(_ title:String,_ action:Selector) {
            menu.addItem(withTitle:title,action:action,keyEquivalent:"").target = self
        }
        add("Dynamic Notch",#selector(toggleNotch))
        menu.items.last?.state=notchEnabled ? .on:.off
        add("Dynamic Dock",#selector(toggleDock))
        menu.items.last?.state=dockEnabled ? .on:.off
        if notchEnabled {
        menu.addItem(.separator())
        add(layout.expanded || external.visible ? "Collapse" : "Open Notch",#selector(show))
        add("Add Files…",#selector(pick))
        let activity = Activity.shared
        if activity.timerVisible { add(activity.finished ? "Timer Finished" : "Timer  "+activity.label,#selector(showTimer)) }
        if let event = activity.meeting { add(event,#selector(openCalendar)) }
        if player.needsAccess { add("Retry Music Access",#selector(retryMusic)) }
        menu.addItem(.separator())
        } else {menu.addItem(.separator())}
        add("Settings…",#selector(openSettings))
        menu.items.last?.keyEquivalent = ","
        add(login.status == .requiresApproval ? "Approve in Login Items…" : "Open at Login",#selector(toggleLogin))
        menu.items.last?.state = login.status == .enabled ? .on : .off
        add("Quit Halation Utils",#selector(quit))
    }
    @objc func toggleNotch() {setNotch(!notchEnabled)}
    @objc func toggleDock() {setDock(!dockEnabled)}
    func setDock(_ on:Bool) {
        dockEnabled=on
        UserDefaults.standard.set(on,forKey:"dockEnabled")
        dock.setEnabled(on)
    }
    func setNotch(_ on:Bool) {
        notchEnabled=on
        UserDefaults.standard.set(on,forKey:"notchEnabled")
        if on {
            position(); player.tick();Meter.shared.configure();refreshActivities()
        } else {
            stopReceiving();external.hide(immediately:true);magic?.close();magic=nil
            PreviewController.shared.preview?.close()
            flight.stop();ScreenshotWatcher.shared.stop();Meter.shared.stop()
            layout.expanded=false;layout.pinned=false
            panel.orderOut(nil);overlay=nil
        }
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {openSettings();return true}
    private func makeSettingsWindow() -> NSWindow {
        let view=SuiteSettings(app:self,dock:dock)
        let window = NSWindow(contentViewController:NSHostingController(rootView:view))
        window.styleMask = [.titled,.closable,.miniaturizable]
        window.setContentSize(NSSize(width:730,height:640))
        window.title = "Halation Utils Settings"
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace,.fullScreenAuxiliary]
        window.center()
        return window
    }
    @objc func openSettings() {
        if settingsWindow == nil { settingsWindow = makeSettingsWindow() }
        NSApp.activate(ignoringOtherApps:true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
    @objc func showTimer() {
        Activity.shared.select(.timer)
        if external.visible { external.layout.pinned = true; return }
        if let screen = screens.first(where:{ $0.frame.containsPointer(NSEvent.mouseLocation) }) ?? NSScreen.main, screen != nativeScreen {
            external.show(screen,primary:layout)
            external.layout.pinned = true
        } else { expand(); layout.pinned = true }
    }
    @objc func openCalendar() { if let url = URL(string:"calshow:") { NSWorkspace.shared.open(url) } }
    @objc func retryMusic() { player.retry() }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func show() {
        if external.visible { external.hide(); return }
        if let screen = screens.first(where:{ $0.frame.containsPointer(NSEvent.mouseLocation) }) ?? NSScreen.main, screen != nativeScreen {
            external.show(screen,primary:layout)
            external.layout.pinned = true
        } else if layout.expanded { collapse() } else { expand(); layout.pinned = true }
    }
    @objc func toggleLogin() {
        if login.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        else { setLogin(login.status != .enabled) }
    }
    func setLogin(_ enable:Bool) {
        guard installed else { alert("Install first","Open Halation Utils from Applications to change this setting."); return }
        do {
            if enable { try login.register() } else { try login.unregister() }
            if login.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        } catch { alert("Couldn’t update Open at Login",error.localizedDescription + " Check System Settings → General → Login Items & Extensions.") }
    }
    func alert(_ title:String,_ text:String) {
        let box = NSAlert(); box.messageText = title; box.informativeText = text; box.runModal()
    }
    @MainActor func test() {
        UserDefaults.standard.register(defaults:["widgetAccentMask":SmallWidget.downloads.accentBit | SmallWidget.focus.accentBit])
        let menu = NSMenu()
        menuNeedsUpdate(menu)
        precondition(menu.item(withTitle:"Settings…")?.action == #selector(openSettings))
        let settings = makeSettingsWindow()
        settings.orderFrontRegardless()
        RunLoop.main.run(until:Date().addingTimeInterval(0.25))
        let page = settings.contentView!
        page.layoutSubtreeIfNeeded()
        let capture = page.bitmapImageRepForCachingDisplay(in:page.bounds)!
        page.cacheDisplay(in:page.bounds,to:capture)
        try! capture.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"build/settings.png"))
        NotificationCenter.default.post(name:Notification.Name("NotchPreferencesTab"),object:4)
        RunLoop.main.run(until:Date().addingTimeInterval(0.3))
        page.cacheDisplay(in:page.bounds,to:capture)
        try! capture.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"build/colors.png"))
        for (index,label) in [(5,"layout"),(1,"musicoptions"),(2,"fileoptions")] {
            NotificationCenter.default.post(name:Notification.Name("NotchPreferencesTab"),object:index)
            RunLoop.main.run(until:Date().addingTimeInterval(0.3))
            page.cacheDisplay(in:page.bounds,to:capture)
            try! capture.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"build/\(label).png"))
        }
        settings.orderOut(nil)
        configureOverlay()
        precondition(panel.collectionBehavior.contains(.stationary))
        precondition(panel.level == .statusBar + 1 && panel.animationBehavior == .none)
        let key = UUID().uuidString, prefs = UserDefaults(suiteName:key)!
        let s = Shelf(prefs), url = Bundle.main.bundleURL
        s.add([url,url]); precondition(Shelf(prefs).files == [url])
        s.remove(url); precondition(Shelf(prefs).files.isEmpty && FileManager.default.fileExists(atPath:url.path))
        let other = url.appendingPathComponent("Contents/Info.plist")
        s.add([url,other])
        let native = FileSource()
        native.file = url
        native.shelf = s
        let contextEvent = NSEvent.mouseEvent(with:.rightMouseDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:0,context:nil,eventNumber:1,clickCount:1,pressure:1)!
        let pinMenu = native.menu(for:contextEvent)!
        let pinIndex = pinMenu.indexOfItem(withTitle:"Pin to Shelf")
        precondition(pinIndex >= 0)
        pinMenu.performActionForItem(at:pinIndex)
        precondition(native.menu(for:contextEvent)?.item(withTitle:"Unpin") != nil)
        precondition(Shelf(prefs).pinned(url))
        prefs.set(0.25,forKey:"cleanup")
        let restored = Shelf(prefs)
        restored.clean(now:Date().addingTimeInterval(1200))
        precondition(restored.files == [url] && restored.pinned(url))
        restored.togglePin(url)
        restored.clean()
        precondition(restored.files == [url])
        restored.clean(now:Date().addingTimeInterval(1200))
        precondition(restored.files.isEmpty && FileManager.default.fileExists(atPath:other.path) && FileManager.default.fileExists(atPath:url.path))
        s.remove(url); s.remove(other)
        for pane in Drawer.allCases where pane != .music {
            Activity(prefs).select(pane)
            precondition(Activity(prefs).drawer == pane)
        }
        for (_,rgb) in NotchColor.presets {
            precondition(NotchColor.rgb(NotchColor.color(rgb)) == rgb)
        }
        let pages = Activity(prefs)
        pages.select(.files)
        let swipe = PaneSwipe(activity:pages)
        func gesture(_ x:CGFloat,_ y:CGFloat = 0,scrollable:Bool = false,cancel:Bool = false) {
            swipe.change(x:x,y:y,time:1) { _ in scrollable }
            swipe.finish(time:1.2,cancelled:cancel)
        }
        gesture(160)
        gesture(-40)
        gesture(-120,scrollable:true)
        gesture(-150,cancel:true)
        gesture(-110,175)
        precondition(pages.drawer == .files && swipe.offset == 0)
        for destination in [Drawer.timer,.clips,.downloads,.downloads] {
            gesture(-140)
            precondition(pages.drawer == destination)
        }
        gesture(105)
        precondition(pages.drawer == .clips)
        swipe.change(x:15,y:1,time:2) { _ in false }
        swipe.change(x:30,y:0,time:2.01) { _ in false }
        swipe.finish(time:2.02)
        precondition(pages.drawer == .timer && Activity(prefs).drawer == .timer)
        swipe.change(x:100,y:0,time:3) { _ in false }
        swipe.change(x:-95,y:0,time:3.1) { _ in false }
        swipe.finish(time:3.12)
        precondition(pages.drawer == .timer)
        pages.configureMini(true)
        precondition(pages.drawer == .music)
        gesture(-110)
        precondition(pages.drawer == .files)
        gesture(110)
        precondition(pages.drawer == .music)
        pages.configureMini(false)
        precondition(pages.drawer == .timer)
        swipe.vertical = true
        gesture(-160,1)
        gesture(0,-70,scrollable:true)
        gesture(0,-70,cancel:true)
        gesture(1,-12)
        precondition(pages.drawer == .timer)
        gesture(1,-55)
        precondition(pages.drawer == .clips)
        gesture(0,50)
        precondition(pages.drawer == .timer)
        swipe.change(x:0,y:-56,time:4) { _ in false }
        precondition(swipe.offset == -0.5)
        swipe.vertical = false
        precondition(!swipe.tracking && swipe.offset == 0 && pages.drawer == .timer)
        print("Vertical paging, cancellation and axis changes passed")
        precondition(PulseArt.factor([0,0]) == 1 && PulseArt.factor([1,1]) <= 1.03)
        print("Swipe thresholds, direction, scrolling handoff, persistence and boundaries passed")
        let countdown = Activity(prefs)
        countdown.start(60)
        countdown.pause()
        precondition(Activity(prefs).paused)
        countdown.pause()
        countdown.updateClock(Date().addingTimeInterval(61))
        precondition(countdown.finished)
        countdown.cancel()
        let analyzer = Analyzer()
        let samples:[Float] = [0.1,-0.3,0.2,-0.2]
        precondition(samples.withUnsafeBufferPointer { analyzer.measure($0.baseAddress!,4)?.last ?? 0 } > 0)
        let isolated = NSPasteboard.withUniqueName()
        prefs.set(true,forKey:"clipboard")
        countdown.watchClipboard(isolated)
        isolated.clearContents()
        isolated.setString("sample",forType:.string)
        countdown.watchClipboard(isolated)
        precondition(countdown.clips.first?.text == "sample")
        isolated.clearContents()
        isolated.setString("excluded",forType:.string)
        isolated.setData(Data(),forType:.init("org.nspasteboard.ConcealedType"))
        countdown.watchClipboard(isolated)
        precondition(countdown.clips.count == 1)
        prefs.set(false,forKey:"clipboard")
        countdown.watchClipboard(isolated)
        precondition(countdown.clips.isEmpty)
        isolated.releaseGlobally()
        print("Pin persistence, cleanup, private pasteboard, timer and amplitude checks passed")
        prefs.removePersistentDomain(forName:key)
        for app in ["Spotify","Music"] {
            for command in ["","set sound volume to 60","set player position to 12","playpause","next track","previous track"] {
                var error: NSDictionary?
                precondition(NSAppleScript(source:Player.script(app,command))!.compileAndReturnError(&error),"\(String(describing:error))")
            }
        }
        precondition(Player.choose(["Spotify","Music"],previous:["Spotify"],last:"Spotify",paused:[]) == "Music")
        precondition(Player.choose([],previous:["Music"],last:"Music",paused:["Spotify","Music"]) == "Music")
        let board = NSPasteboard.withUniqueName()
        precondition(board.writeObjects([url as NSURL]))
        precondition((board.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL])?.first == url)
        board.releaseGlobally()
        position()
        layout.expanded = true
        let view = DropHost(rootView:Notch(layout:layout,shelf:s,player:player))
        view.sizingOptions = []
        view.frame = NSRect(x:0,y:0,width:526,height:layout.height+22)
        panel.contentView = view
        resize()
        view.layoutSubtreeIfNeeded()
        let rep = view.bitmapImageRepForCachingDisplay(in:view.bounds)!
        view.cacheDisplay(in:view.bounds,to:rep)
        try! rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"build/test.png"))
        print("Camera gap",layout.gap,"menu height",layout.bar)
        let sample = URL(fileURLWithPath:"build/test.png")
        precondition(Thumbnails.read(sample) != nil)
        checkShelfExtras(sample,player:player)
        for fold in [false,true] {
        let effect = RemovalEffect(file:sample,center:CGPoint(x:36,y:28),fold:fold)
        let frames = HStack(spacing:0) {
            ForEach(0..<5) { i in
                Canvas { context,_ in effect.draw(in:context,elapsed:Double(i)*0.108) }
                    .frame(width:72,height:90)
            }
        }.background(Color(white:0.16))
        let renderer = ImageRenderer(content:frames)
        renderer.scale = 3
        let pixels = NSBitmapImageRep(cgImage:renderer.cgImage!)
        try! pixels.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:fold ? "build/crumple.png" : "build/crumble.png"))
        }
        s.add([sample,url,Bundle.main.bundleURL.deletingLastPathComponent(),Bundle.main.bundleURL.appendingPathComponent("Contents/Info.plist")])
        s.togglePin(sample)
        layout.expanded = false
        precondition(layout.bounds(music:true,files:0).midX == 0 && layout.bounds(music:true,files:0).width == layout.gap+82)
        precondition(layout.bounds(music:false,files:0).width == layout.gap+20)
        precondition(layout.bounds(music:false,files:1).maxX == layout.gap/2+40)
        layout.pinned = true
        player.cover = NSWorkspace.shared.icon(forFile:url.path)
        player.accent = Palette.accent(player.cover!)
        player.source = "Spotify"; player.title = "Evening Light"; player.artist = "Demo"
        player.compactMusic = true; player.playing = true; player.duration = 204; player.position = 73
        let slider = NSHostingView(rootView:Scrubber(player:player,drag:102)
            .frame(width:420,height:32).background(.black).environment(\.colorScheme,.dark))
        slider.sizingOptions = []
        slider.frame = CGRect(x:0,y:0,width:420,height:32)
        slider.layoutSubtreeIfNeeded()
        let barImage = slider.bitmapImageRepForCachingDisplay(in:slider.bounds)!
        slider.cacheDisplay(in:slider.bounds,to:barImage)
        try! barImage.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"build/slider.png"))
        let emptyShelf = Shelf(prefs)
        let sampleFiles = emptyShelf.files
        for file in sampleFiles { emptyShelf.remove(file) }
        let musicOnly = DropHost(rootView:Notch(layout:layout,shelf:emptyShelf,player:player))
        musicOnly.sizingOptions = []
        panel.contentView = musicOnly
        resize()
        musicOnly.layoutSubtreeIfNeeded()
        let compactShot = musicOnly.bitmapImageRepForCachingDisplay(in:musicOnly.bounds)!
        musicOnly.cacheDisplay(in:musicOnly.bounds,to:compactShot)
        try! compactShot.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"build/music-only.png"))
        let firstCover = player.cover
        player.loadCover("Spotify",["true","Test","Demo","100000","0",""])
        precondition(player.cover === firstCover)
        player.presentCover(Thumbnails.read(sample),tint:.orange)
        emptyShelf.add([sample])
        RunLoop.main.run(until:Date().addingTimeInterval(0.5))
        precondition(player.cover !== firstCover)
        player.clear()
        player.cover = firstCover
        player.title = "Evening Light"; player.artist = "Demo"
        player.playing = true; player.duration = 204; player.position = 73
        player.accent = Palette.accent(firstCover!)
        for compact in [false,true] {
            layout.expanded = !compact
            let preview = DropHost(rootView:Notch(layout:layout,shelf:s,player:player))
            panel.contentView = preview
            resize()
            preview.layoutSubtreeIfNeeded()
            let bitmap = preview.bitmapImageRepForCachingDisplay(in:preview.bounds)!
            preview.cacheDisplay(in:preview.bounds,to:bitmap)
            try! bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:compact ? "build/compact.png" : "build/expanded.png"))
        }
        UserDefaults.standard.register(defaults:["waveTrack":true])
        for style in OpenLayout.allCases {
            layout.expanded = true
            layout.style = style
            Activity.shared.configureMini(style == .mini)
            for pane in Activity.shared.panes {
                Activity.shared.drawer = pane
                let preview = DropHost(rootView:Notch(layout:layout,shelf:s,player:player))
                preview.sizingOptions = []
                panel.contentView = preview
                resize()
                preview.layoutSubtreeIfNeeded()
                let image = preview.bitmapImageRepForCachingDisplay(in:preview.bounds)!
                preview.cacheDisplay(in:preview.bounds,to:image)
                try! image.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"build/\(style.rawValue)-\(pane.index).png"))
                precondition(preview.bounds.height == layout.bar+style.depth+22)
            }
        }
        Activity.shared.configureMini(false)
        Activity.shared.drawer = .files
        layout.style = .classic
        layout.expanded = false
        Activity.shared.charge = "78%"
        Activity.shared.focused = true
        Activity.shared.meeting = "12m  ·  Example"
        Activity.shared.downloads = [sample]
        layout.hidden = Set(SmallWidget.allCases)
        precondition(layout.bounds(music:true,files:5).width == layout.gap+20)
        precondition(layout.indicatorWidth == 0)
        layout.hidden = []
        print("All layouts, Mini paging, pulse limits and widget visibility passed")
        for music in [true,false] {
            for count in 0...5 {
                let wings = layout.balance(music:music,files:count)
                precondition(wings.left.isDisjoint(with:wings.right))
                precondition(wings.left.union(wings.right) == Set(layout.indicators))
                precondition(abs(wings.leftWidth-wings.rightWidth) <= 32)
                let rect = layout.bounds(music:music,files:count)
                precondition(rect.minX == -layout.gap/2-wings.leftWidth && rect.maxX == layout.gap/2+wings.rightWidth)
            }
        }
        print("Balanced widget placement and hit regions passed")
        let badges = DropHost(rootView:Notch(layout:layout,shelf:s,player:player))
        badges.sizingOptions = []
        panel.contentView = badges
        resize()
        badges.layoutSubtreeIfNeeded()
        let badgeImage = badges.bitmapImageRepForCachingDisplay(in:badges.bounds)!
        badges.cacheDisplay(in:badges.bounds,to:badgeImage)
        try! badgeImage.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"build/badges.png"))
        Activity.shared.charge = nil
        Activity.shared.focused = false
        Activity.shared.meeting = nil
        Activity.shared.downloads = []
        Activity.shared.drawer = .timer
        layout.expanded = true
        let controls = DropHost(rootView:Notch(layout:layout,shelf:s,player:player))
        controls.sizingOptions = []
        panel.contentView = controls
        resize()
        controls.layoutSubtreeIfNeeded()
        let timerImage = controls.bitmapImageRepForCachingDisplay(in:controls.bounds)!
        controls.cacheDisplay(in:controls.bounds,to:timerImage)
        try! timerImage.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"build/timer.png"))
        Activity.shared.drawer = .files
        let oldAxis = PaneSwipe.shared.vertical
        for vertical in [false,true] {
        PaneSwipe.shared.vertical = vertical
        RunLoop.main.run(until:Date().addingTimeInterval(0.48))
        PaneSwipe.shared.change(x:vertical ? 0 : -142,y:vertical ? -56 : 0,time:1) { _ in false }
        RunLoop.main.run(until:Date().addingTimeInterval(0.08))
        controls.layoutSubtreeIfNeeded()
        let midImage = controls.bitmapImageRepForCachingDisplay(in:controls.bounds)!
        controls.cacheDisplay(in:controls.bounds,to:midImage)
        try! midImage.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:vertical ? "build/vertical.png" : "build/swipe.png"))
        PaneSwipe.shared.finish(time:1.1,cancelled:true)
        }
        PaneSwipe.shared.vertical = oldAxis
        layout.expanded = false
        resize()
        prefs.removePersistentDomain(forName:key)
        let finalHost = DropHost(rootView:Notch(layout:layout,shelf:s,player:player))
        finalHost.sizingOptions = []
        finalHost.registerForDraggedTypes([.fileURL])
        panel.contentView = finalHost
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.orderFrontRegardless()
        overlay = DisplayOverlay(panel)
        let independent = overlay != nil
        let edge = layout.bounds(music:true,files:min(Preferences.compactLimit,s.files.count))
        showDrop(true)
        for frame in [edge,layout.bounds(music:false,files:0),layout.bounds(music:true,files:5)] {
            let left = CGPoint(x:frame.minX-24,y:24)
            let right = CGPoint(x:frame.maxX+24,y:24)
            precondition(layout.destination(CGPoint(x:frame.minX-39,y:0),frame:frame) == .airDrop)
            precondition(layout.destination(CGPoint(x:frame.maxX+36,y:0),frame:frame) == .shelf)
            precondition(layout.destination(left,frame:frame) == .airDrop)
            precondition(layout.destination(right,frame:frame) == .shelf)
            precondition(layout.destination(CGPoint(x:0,y:12),frame:frame) == .shelf)
            precondition(layout.destination(CGPoint(x:frame.minX-65,y:12),frame:frame) == nil)
            let motion = TargetMotion(point:CGPoint(x:left.x+20,y:23),center:left,active:false,magnet:true,reduced:false)
            precondition(motion.offset.width > 0 && motion.scale > 1)
        }
        layout.track(CGPoint(x:edge.minX-29,y:28),frame:edge)
        layout.targeting = true
        layout.airTarget = true
        RunLoop.main.run(until:Date().addingTimeInterval(0.34))
        beginReceiving()
        TestFileDrag().check(receiver:receiver,panel:dropWindow,files:[sample,other])
        stopReceiving()
        showDrop(true)
        RunLoop.main.run(until:Date().addingTimeInterval(0.3))
        let dropView = panel.contentView!
        let dropImage = dropView.bitmapImageRepForCachingDisplay(in:dropView.bounds)!
        dropView.cacheDisplay(in:dropView.bounds,to:dropImage)
        try! dropImage.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"build/drop.png"))
        layout.targeting = false
        layout.airTarget = false
        showDrop(false)
        Activity.shared.drawer = .clips
        RunLoop.main.run(until:Date().addingTimeInterval(0.3))
        let steadyFrame = panel.frame
        let compactFrame = layout.bounds(music:false,files:0)
        for y in [0,layout.bar/2,layout.bar+5] {
            precondition(layout.hoverContains(CGPoint(x:0,y:y),frame:compactFrame))
        }
        precondition(!layout.hoverContains(CGPoint(x:0,y:layout.bar+10),frame:compactFrame))
        precondition(!layout.hoverContains(CGPoint(x:compactFrame.maxX+1,y:8),frame:compactFrame))
        expand()
        RunLoop.main.run(until:Date().addingTimeInterval(0.11))
        collapse(manual:false)
        precondition(!dismissed && panel.frame == steadyFrame)
        RunLoop.main.run(until:Date().addingTimeInterval(0.08))
        expand()
        RunLoop.main.run(until:Date().addingTimeInterval(0.35))
        precondition(panel.frame == steadyFrame)
        print("Light hover, steady canvas and interrupted close passed")
        precondition(layout.expanded && panel.frame.maxY == anchor.y)
        let before = panel.frame
        spaceChanged()
        precondition(panel.isVisible && panel.frame == before && layout.expanded)
        precondition(!independent || overlay?.independent == true)
        collapse()
        RunLoop.main.run(until:Date().addingTimeInterval(0.3))
        precondition(!layout.expanded && panel.frame.maxY == anchor.y)
        precondition(!independent || overlay?.independent == true)
        precondition(Activity.shared.drawer == .clips)
        print("Pane persistence, color conversions, drop hit areas and magnetic attraction passed")
        print("Independent through resize:",overlay?.independent == true)
        panel.orderOut(nil)
        overlay = nil
        print("Shelf, scripts, color sampling, expansion and rendering passed")
        exit(0)
    }
}
let application = NSApplication.shared
let prefs=UserDefaults.standard
prefs.register(defaults:["notchEnabled":true,"dockEnabled":true,"dockDelay":0.34,"dockOtherSpaces":true])
if !prefs.bool(forKey:"migration1") {
    let legacy=prefs.persistentDomain(forName:"com.kayla.dynamicnotch") ?? [:]
    for (key,value) in legacy where !key.hasPrefix("NS") && !key.hasPrefix("Apple") && !["loginConfigured","loginEnabled","registrationState","independentOverlay"].contains(key) {
        prefs.set(value,forKey:key)
    }
    if let size=prefs.persistentDomain(forName:"local.kayla.DynamicDockPreview")?["previewSize"] as? Int {
        prefs.set(size,forKey:"previewSize")
    }
    prefs.set(true,forKey:"migration1")
}
let delegate = App()
application.delegate = delegate
application.run()
