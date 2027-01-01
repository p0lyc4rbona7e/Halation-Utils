import SwiftUI
import CoreServices
import UniformTypeIdentifiers

final class ScreenshotWatcher:ObservableObject {
    static let shared = ScreenshotWatcher()
    @Published private(set) var note = ""
    var receive:((URL)->Void)?
    private var source:DispatchSourceFileSystemObject?
    private var folder:URL?
    private var known = Set<URL>()
    private var pending = Set<URL>()
    private var started = Date()
    private var generation = 0
    private var scan:DispatchWorkItem?
    private var retry = Date.distantPast

    static var destination:URL {
        if let path = UserDefaults(suiteName:"com.apple.screencapture")?.string(forKey:"location"), !path.isEmpty {
            return URL(fileURLWithPath:(path as NSString).expandingTildeInPath,isDirectory:true)
        }
        return FileManager.default.urls(for:.desktopDirectory,in:.userDomainMask)[0]
    }
    func configure(_ enabled:Bool,directory:URL? = nil) {
        guard enabled else {
            if folder != nil { stop() }
            return
        }
        let url = directory ?? Self.destination
        if folder == url && (source != nil || Date() < retry) { return }
        stop()
        folder = url
        started = Date()
        retry = started.addingTimeInterval(30)
        let fd = open(url.path,O_EVTONLY)
        guard fd >= 0 else { note = "Can’t open \(url.lastPathComponent). Check folder access."; return }
        let events = DispatchSource.makeFileSystemObjectSource(fileDescriptor:fd,eventMask:[.write,.rename,.delete,.revoke],queue:.main)
        events.setCancelHandler { close(fd) }
        events.setEventHandler { [weak self] in
            guard let self,let source = self.source else { return }
            if !source.data.intersection([.rename,.delete,.revoke]).isEmpty { self.stop(); return }
            self.schedule()
        }
        source = events
        events.resume()
        load(url,initial:true)
    }
    func stop() {
        generation += 1
        source?.cancel()
        source = nil
        scan?.cancel()
        scan = nil
        known.removeAll()
        pending.removeAll()
        folder = nil
        note = ""
    }
    private func schedule() {
        scan?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self,let folder = self.folder else { return }
            self.load(folder,initial:false)
        }
        scan = work
        DispatchQueue.main.asyncAfter(deadline:.now()+0.18,execute:work)
    }
    private func load(_ url:URL,initial:Bool) {
        let token = generation
        let since = started
        DispatchQueue.global(qos:.utility).async {
            let entries = try? FileManager.default.contentsOfDirectory(at:url,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)
            let created = initial ? Set((entries ?? []).filter {
                guard let date = try? $0.resourceValues(forKeys:[.creationDateKey]).creationDate else { return false }
                return date >= since
            }) : []
            DispatchQueue.main.async {
                guard self.generation == token else { return }
                guard let entries else {
                    self.source?.cancel()
                    self.source = nil
                    self.note = "Allow access to \(url.lastPathComponent) in Privacy & Security → Files and Folders."
                    return
                }
                self.note = "Watching \(url.lastPathComponent) for new macOS screenshots."
                let current = Set(entries)
                let fresh = current.subtracting(self.known)
                self.known = current
                for file in fresh where (!initial || created.contains(file)) && !self.pending.contains(file) {
                    self.pending.insert(file)
                    self.check(file,token:token,attempt:0)
                }
            }
        }
    }
    static func isCapture(_ file:URL,since:Date) -> Bool {
        let ext = file.pathExtension.lowercased()
        guard ["png","jpg","jpeg","heic","tiff","tif","pdf","gif","bmp"].contains(ext),
              let values = try? file.resourceValues(forKeys:[.creationDateKey,.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]),
              values.isRegularFile == true, values.isSymbolicLink != true,
              (values.creationDate ?? .distantPast) >= since, (values.fileSize ?? 0) > 0 else { return false }
        if getxattr(file.path,"com.apple.metadata:kMDItemIsScreenCapture",nil,0,0,XATTR_NOFOLLOW) > 0 { return true }
        if let item = MDItemCreateWithURL(nil,file as CFURL),
           (MDItemCopyAttribute(item,"kMDItemIsScreenCapture" as CFString) as? NSNumber)?.boolValue == true { return true }
        // The name may be available before Spotlight has indexed the new file.
        return file.lastPathComponent.range(of:#"^(Screenshot|Screen Shot) \d{4}-\d{2}-\d{2} at \d{1,2}[.:]\d{2}[.:]\d{2}"#,options:.regularExpression) != nil
    }
    private func check(_ file:URL,token:Int,attempt:Int) {
        let since = started
        DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now() + [0.0,0.45,1.5][attempt]) {
            let match = Self.isCapture(file,since:since)
            let image = match && UserDefaults.standard.bool(forKey:"filePreviews") ? Thumbnails.read(file) : nil
            DispatchQueue.main.async {
                guard self.generation == token else { return }
                if !match && attempt < 2 && self.known.contains(file) {
                    self.check(file,token:token,attempt:attempt+1)
                    return
                }
                self.pending.remove(file)
                if match && self.known.contains(file) {
                    if let image { Thumbnails.cache.setObject(image,forKey:file as NSURL) }
                    self.receive?(file)
                }
            }
        }
    }
}

final class ScreenshotFlight {
    var active:Bool { flights.values.contains { $0.0.isVisible } }
    private var flights:[UUID:(NSPanel,Timer)] = [:]
    func stop() {
        for (panel,timer) in flights.values { timer.invalidate(); panel.orderOut(nil) }
        flights.removeAll()
    }
    func fly(_ file:URL,on screen:NSScreen,to end:CGPoint) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let id = UUID()
        let start = CGPoint(x:screen.visibleFrame.maxX-88,y:screen.visibleFrame.minY+78)
        let panel = NSPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.level = .popUpMenu
        panel.animationBehavior = .none
        let host = NSHostingView(rootView:GeometryReader { area in
            FilePreview(file:file,size:area.size.width)
        })
        host.sizingOptions = []
        panel.contentView = host
        let began = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval:1/60,repeats:true) { [weak self] timer in
            let t = min(1,(ProcessInfo.processInfo.systemUptime-began)/0.56)
            if t >= 1 || self == nil {
                timer.invalidate()
                panel.orderOut(nil)
                self?.flights[id] = nil
                return
            }
            let f = t*t*(3-2*t)
            let side = 88-68*f
            let x = start.x+(end.x-start.x)*f+68*sin(.pi*f)
            let y = start.y+(end.y-start.y)*f
            panel.alphaValue = min(1,t*9,(1-t)*8)
            panel.setFrame(NSRect(x:x-side/2,y:y-side/2,width:side,height:side),display:false)
            if !panel.isVisible { panel.orderFrontRegardless() }
        }
        flights[id] = (panel,timer)
        RunLoop.main.add(timer,forMode:.common)
    }
}
