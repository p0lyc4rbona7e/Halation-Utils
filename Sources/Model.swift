import AppKit
import SwiftUI

final class Shelf: ObservableObject {
    @Published private(set) var files: [URL]
    @Published private(set) var pins:Set<String>
    func pinned(_ url:URL) -> Bool { pins.contains(url.path) }
    func togglePin(_ url:URL) {
        guard files.contains(url) else { return }
        if pinned(url) {
            pins.remove(url.path)
            added[url.path] = Date().timeIntervalSince1970
        } else { pins.insert(url.path) }
        save()
    }
    var added:[String:Double]
    let prefs: UserDefaults
    init(_ prefs: UserDefaults = .standard) {
        self.prefs = prefs
        pins = Set(prefs.stringArray(forKey:"pins") ?? [])
        added = prefs.dictionary(forKey:"addedAt") as? [String:Double] ?? [:]
        files = (prefs.stringArray(forKey: "paths") ?? []).map { URL(fileURLWithPath: $0) }
    }
    func clean(now:Date = Date()) {
        let hours = prefs.double(forKey:"cleanup")
        guard hours > 0 else { return }
        for file in files where added[file.path] == nil { added[file.path] = now.timeIntervalSince1970 }
        let old = files.count
        let protected = pins
        files.removeAll { !protected.contains($0.path) && now.timeIntervalSince1970 - (added[$0.path] ?? now.timeIntervalSince1970) >= hours*3600 }
        if old != files.count { save() }
        else if prefs.dictionary(forKey:"addedAt")?.count != added.count { prefs.set(added,forKey:"addedAt") }
    }
    func save() {
        let paths = Set(files.map(\.path))
        pins.formIntersection(paths)
        prefs.set(Array(pins),forKey:"pins")
        added = added.filter { paths.contains($0.key) }
        prefs.set(added,forKey:"addedAt")
        prefs.set(files.map(\.path), forKey: "paths") }
    func add(_ urls: [URL]) {
        for url in urls.reversed() where url.isFileURL {
            files.removeAll { $0.path == url.path }
            files.insert(url, at: 0)
            added[url.path] = Date().timeIntervalSince1970
        }
        save()
    }
    func remove(_ url: URL) { files.removeAll { $0 == url }; save() }
    func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
}

final class Player: NSObject, ObservableObject {
    @Published var source = UserDefaults.standard.string(forKey: "source") ?? ""
    @Published var title = ""
    @Published var artist = ""
    @Published var playing = false
    @Published var volume:Int?
    private var actualVolume = 50
    private var sendVolume:DispatchWorkItem?
    private var hideVolume:DispatchWorkItem?
    func adjustVolume(_ delta:Int) {
        guard visible else { return }
        let level = min(100,max(0,(volume ?? actualVolume)+delta))
        volume = level
        sendVolume?.cancel()
        hideVolume?.cancel()
        let selected = source
        let send = DispatchWorkItem { [weak self] in
            guard let self,self.source == selected else { return }
            self.run("set sound volume to \(level)")
        }
        let hide = DispatchWorkItem { [weak self] in self?.volume = nil }
        sendVolume = send
        hideVolume = hide
        DispatchQueue.main.asyncAfter(deadline:.now()+0.055,execute:send)
        DispatchQueue.main.asyncAfter(deadline:.now()+1.05,execute:hide)
    }
    @Published var duration = 0.0
    @Published var position = 0.0
    @Published var cover:NSImage?
    @Published var accent = mint
    private var coverKey = ""
    private var requestID = UUID()
    private var fetch: URLSessionDataTask?
    private var missingTrack = false
    private let recentCovers: NSCache<NSString,NSImage> = {
        let cache = NSCache<NSString,NSImage>()
        cache.countLimit = 8
        return cache
    }()

    // Publish the artwork and palette in one transaction. Never clear the old
    // artwork just because the next request has started.
    func presentCover(_ image:NSImage?, tint:Color) {
        guard cover !== image || accent != tint else { return }
        let duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0.15 : 0.48
        withAnimation(.easeInOut(duration:duration)) {
            cover = image
            accent = tint
        }
    }
    func loadCover(_ app:String,_ fields:[String]) {
        let identity = fields[5].isEmpty ? fields[1] + "\u{1f}" + fields[2] : fields[5]
        let key = app + ":" + identity
        guard key != coverKey else { return }
        coverKey = key
        let token = UUID()
        requestID = token
        fetch?.cancel()
        fetch = nil
        if let hit = recentCovers.object(forKey:key as NSString) {
            presentCover(hit,tint:Palette.accent(hit))
            return
        }
        let accept: (Data?) -> Void = { [weak self] data in
            let image = data.flatMap(NSImage.init(data:))
            let tint = image.map(Palette.accent) ?? mint
            DispatchQueue.main.async { [weak self] in
                guard let self, self.requestID == token else { return }
                if let image {
                    self.recentCovers.setObject(image,forKey:key as NSString)
                    self.presentCover(image,tint:tint)
                } else {
                    self.presentCover(nil,tint:mint)
                }
            }
        }
        if app == "Music" {
            DispatchQueue.global(qos:.utility).async { accept(Palette.musicCover()) }
        } else if let url = URL(string:fields[5]), url.scheme == "https" {
            fetch = URLSession.shared.dataTask(with:URLRequest(url:url,timeoutInterval:4)) { data,_,_ in accept(data) }
            fetch?.resume()
        } else {
            // Spotify sometimes publishes the track before its artwork URL.
            DispatchQueue.main.asyncAfter(deadline:.now()+0.65) { [weak self] in
                guard let self, self.requestID == token else { return }
                self.presentCover(nil,tint:mint)
            }
            refreshSoon()
        }
    }
    private func refreshSoon() {
        DispatchQueue.main.asyncAfter(deadline:.now()+0.32) { [weak self] in self?.tick() }
    }
    private var expected: (playing:Bool,until:Date)?
    var sampled = Date()
    func seek(_ value: Double) {
        position = value
        sampled = Date()
        run("set player position to "+String(Int(value)))
    }
    private var busy = false
    private var pending = [(String,String)]()
    private var denied = Set<String>()
    private var active = Set<String>()
    var needsAccess:Bool { !denied.isEmpty }
    func retry() { denied.removeAll(); tick() }
    private var last = UserDefaults.standard.string(forKey:"source") ?? ""
    static let ids = ["Spotify":"com.spotify.client","Music":"com.apple.Music"]
    var visible: Bool { !title.isEmpty }
    func clear() {
        guard visible else { return }
        requestID = UUID()
        fetch?.cancel()
        presentCover(nil,tint:mint)
        duration = 0; position = 0; coverKey = ""; expected = nil
        title = ""; artist = ""; playing = false
    }
    func run(_ command: String) {
        guard visible else {
            if needsAccess {
                NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
                return
            }
            let running = [last,"Spotify","Music"].first { name in
                guard let id = Self.ids[name] else { return false }
                return !NSRunningApplication.runningApplications(withBundleIdentifier:id).isEmpty
            }
            if let running { pending.append((running,command)); tick(); return }
            let app = Self.ids[last] ?? "com.spotify.client"
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier:app) ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.apple.Music") {
                NSWorkspace.shared.openApplication(at:url,configuration:.init())
            }
            return
        }
        if command == "playpause" {
            if playing { position = min(duration,position + Date().timeIntervalSince(sampled)) }
            sampled = Date()
            playing.toggle()
            expected = (playing,Date().addingTimeInterval(0.85))
            DispatchQueue.main.asyncAfter(deadline:.now()+0.35) { [weak self] in self?.tick() }
        }
        if command == "next track" || command == "previous track" { refreshSoon() }
        pending.append((source,command))
        tick()
    }
    static func choose(_ now:Set<String>, previous:Set<String>, last:String, paused:Set<String>) -> String? {
        let started = now.subtracting(previous)
        for group in [started,now] where !group.isEmpty {
            return group.contains(last) ? last : group.sorted().first
        }
        return paused.contains(last) ? last : paused.sorted().first
    }
    static func script(_ app: String, _ command: String) -> String {
        let art = app == "Spotify" ? "set coverURL to artwork url of t" : "if (album of t) is not \"\" then set coverURL to (album of t) & (ASCII character 30) & (album artist of t)"
        return """
        set sep to ASCII character 31
        if application "\(app)" is not running then return "closed"
        with timeout of 3 seconds
        tell application "\(app)"
            \(command)
            if player state is stopped then return "empty"
            set activeNow to (player state is playing)
            try
                set t to current track
                set coverURL to ""
                try
                    \(art)
                end try
                return (activeNow as text) & sep & (name of t) & sep & (artist of t) & sep & (duration of t as text) & sep & (player position as text) & sep & coverURL & sep & (sound volume as text)
            on error number -1728
                return "empty"
            end try
        end tell
        end timeout
        """
    }
    static func query(_ app:String,_ command:String) -> String {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath:"/usr/bin/osascript")
        process.arguments = ["-e",script(app,command)]
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return String(decoding:data,as:UTF8.self).trimmingCharacters(in:.newlines)
        } catch { return "" }
    }
    func tick() {
        guard !CommandLine.arguments.contains("--test") else { return }
        guard !busy else { return }
        let apps = Self.ids.compactMap { key,id in
            !denied.contains(key) && !NSRunningApplication.runningApplications(withBundleIdentifier:id).isEmpty ? key : nil
        }
        guard !apps.isEmpty else {
            pending.removeAll()
            active.removeAll()
            if compactMusic { compactMusic = false }
            clear()
            return
        }
        let request = pending.isEmpty ? nil : pending.removeFirst()
        busy = true
        DispatchQueue.global(qos:.utility).async {
            let results = apps.map { app in
                (app,Self.query(app,request?.0 == app ? request!.1 : ""))
            }
            DispatchQueue.main.async {
                self.busy = false
                self.update(results)
                if !self.pending.isEmpty { self.tick() }
            }
        }
    }
    @Published var compactMusic = false
    private var pausedAt:Date?
    func update(_ results:[(String,String)]) {
        var tracks = [String:[String]]()
        var now = Set<String>()
        for (app,result) in results {
            if result.contains("(-1743)") { denied.insert(app) }
            let fields = result.components(separatedBy:"\u{1f}")
            guard fields.count == 7, !fields[1].isEmpty else { continue }
            tracks[app] = fields
            if fields[0] == "true" { now.insert(app) }
        }
        // A player can briefly report "stopped" between two tracks.
        if tracks.isEmpty && visible && !missingTrack {
            missingTrack = true
            refreshSoon()
            return
        }
        missingTrack = false
        // A short pause keeps the same controls available for resuming.
        if !now.isEmpty { pausedAt = nil }
        else if !active.isEmpty { pausedAt = Date() }
        let show = !now.isEmpty || (pausedAt.map { Date().timeIntervalSince($0) < UserDefaults.standard.double(forKey:"pauseTime") } ?? false)
        if compactMusic != show { compactMusic = show }
        let selected = Self.choose(now,previous:active,last:last,paused:Set(tracks.keys))
        active = now
        guard let app = selected, let fields = tracks[app] else { clear(); return }
        if app != last && now.contains(app) {
            last = app
            UserDefaults.standard.set(app,forKey:"source")
        }
        func number(_ field:String) -> Double {
            guard let n = Double(field.replacingOccurrences(of:",",with:".")),n.isFinite,n >= 0,n < 1e10 else { return 0 }
            return n
        }
        actualVolume = Int(fields[6]) ?? actualVolume
        source = app
        duration = number(fields[3]) / (app == "Spotify" ? 1000 : 1)
        sampled = Date()
        position = number(fields[4])
        loadCover(app,fields)
        let actual = now.contains(app)
        if let expected, Date() < expected.until && expected.playing != actual {
            playing = expected.playing
        } else {
            expected = nil
            playing = actual
        }
        title = fields[1]; artist = fields[2]
    }
}
