import SwiftUI
import ServiceManagement

enum Preferences {
    static func register() {
        UserDefaults.standard.register(defaults:[
            "expandOnHover":true, "hoverTime":0.04, "pauseTime":15,
            "albumColors":true, "driftingCover":true, "filePreviews":true,
            "crumble":true, "compactFiles":5, "charging":true, "magnet":true,
            "feedback":true, "volumeScroll":true, "cleanup":0.0, "hideFullScreen":true
        ])
    }
    static var compactLimit:Int { min(5,max(0,UserDefaults.standard.integer(forKey:"compactFiles"))) }
}

struct SettingsPreview:View {
    @ObservedObject var layout:Layout
    @AppStorage("waveTrack") private var wave = false
    @ObservedObject var player:Player
    var theme = Theme()
    @AppStorage("driftingCover") var drift = true
    @AppStorage("focus") var focus = false
    @AppStorage("compactFiles") var count = 5
    @AppStorage("magnet") var magnet = true
    @Environment(\.accessibilityReduceMotion) var reduced
    @State private var over = false
    let tab:Int
    var body:some View {
        let tint = theme.accent(player)
        let files = tab == 2 && count > 0
        VStack(spacing:10) {
            HStack(spacing:8) {
                if tab == 4 { DropIcon(air:true,tint:theme.target(player,airDrop:true)) }
                TimelineView(.animation(minimumInterval:1/24,paused:!drift || reduced)) { time in
                    Cover(image:player.cover,size:over ? 40 : 26).modifier(PulseArt(playing:player.playing))
                        .offset(y:drift && !reduced ? sin(time.date.timeIntervalSinceReferenceDate*1.6)*1.4 : 0)
                }
                if files { Levels(playing:true,tint:theme.widget(.wave,tint)) }
                if over || tab == 1 {
                    VStack(alignment:.leading,spacing:4) {
                        Text(player.visible ? player.title : "Dynamic Notch").font(.headline).lineLimit(1)
                        if wave {
                            WaveTrack(tint:tint,progress:0.58,playing:player.playing,active:false).frame(width:104)
                        } else { Capsule().fill(tint).frame(width:92,height:3) }
                    }.frame(width:124,alignment:.leading)
                } else { Color.clear.frame(width:112,height:1) }
                if focus { Image(systemName:"moon.fill").foregroundStyle(theme.widget(.focus,tint)) }
                if files {
                    HStack(spacing:-5) {
                        ForEach(0..<count,id:\.self) { i in
                            Image(systemName:i.isMultiple(of:2) ? "photo.fill" : "folder.fill")
                                .foregroundStyle(i.isMultiple(of:2) ? .white : .cyan).shadow(radius:2)
                        }
                    }
                } else { Levels(playing:true,tint:theme.widget(.wave,tint)).frame(width:26) }
                if tab == 4 { DropIcon(air:false,tint:theme.target(player,airDrop:false)) }
            }.foregroundStyle(.white).padding(.horizontal,24).frame(height:over ? 70 : 46)
            .background(.black,in:Outline()).scaleEffect(over && magnet ? 1.035 : 1,anchor:.top)
            .animation(reduced ? nil : .spring(response:0.3,dampingFraction:0.87),value:over)
            .onHover { over = $0 }
            Spacer(minLength:0)
        }.frame(maxWidth:.infinity).frame(height:82)
        .background(LinearGradient(colors:[tint.opacity(0.26),Color.indigo.opacity(0.17)],startPoint:.topLeading,endPoint:.bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius:16))
        .help("Hover to preview expansion")
    }
}
struct NotchSettings:View {
    @ObservedObject var player:Player
    @ObservedObject var layout:Layout
    let toggleLogin:() -> Void
    @ObservedObject private var activity = Activity.shared
    @State private var tab = 0
    @State private var login = SMAppService.mainApp.status
    @AppStorage("expandOnHover") private var hover = true
    @AppStorage("hoverTime") private var delay = 0.04
    @AppStorage("pauseTime") private var pause = 15
    @AppStorage("albumColors") private var colors = true
    @AppStorage("driftingCover") private var drift = true
    @AppStorage("filePreviews") private var previews = true
    @AppStorage("compactFiles") private var count = 5
    @ObservedObject private var captures = ScreenshotWatcher.shared
    @AppStorage("autoScreenshots") private var autoScreenshots = false
    @AppStorage("magicShelf") private var magicShelf = false
    @AppStorage("crumble") private var animateRemoval = true
    @AppStorage("foldOnRemoval") private var fold = false
    @AppStorage("feedback") private var haptic = true
    @AppStorage("magnet") private var magnet = true
    @AppStorage("charging") private var charging = true
    @AppStorage("hideFullScreen") private var hide = true
    @AppStorage("volumeScroll") private var volume = true
    @AppStorage("cleanup") private var hours = 0.0
    @AppStorage("downloads") private var downloads = false
    @AppStorage("clipboard") private var clipboard = false
    @AppStorage("calendar") private var calendar = false
    @AppStorage("focus") private var focus = false
    @AppStorage("focusHue") private var hue = 0.71
    @AppStorage("audioMeter") private var meter = false
    @AppStorage("waveTrack") private var wave = false
    @AppStorage("artPulse") private var pulse = false
    @State private var meterInfo = Meter.shared.message

    var body:some View {
        VStack(spacing:12) {
            Group {
                if tab == 5 { WidgetPreview(layout:layout,player:player) }
                else { SettingsPreview(layout:layout,player:player,tab:tab) }
            }.padding(.horizontal,18).padding(.top,12)
            Picker("",selection:$tab) {
                Text("General").tag(0)
                Text("Layout").tag(5)
                Text("Music").tag(1)
                Text("Files").tag(2)
                Text("Activities").tag(3)
                Text("Colors").tag(4)
            }.pickerStyle(.segmented).labelsHidden().padding(.horizontal,20)
            Form {
                switch tab {
                case 0: general
                case 1: music
                case 2: files
                case 4: ColorSettings(player:player)
                case 5: LayoutOptions(layout:layout)
                default: activities
                }
            }.formStyle(.grouped).toggleStyle(.switch).id(tab)
        }
        .frame(width:540,height:640)
        .background(Color(nsColor:.windowBackgroundColor))
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("NotchPreferencesTab"))) { note in
            if let index = note.object as? Int { tab = index }
        }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in
            login = SMAppService.mainApp.status
            meterInfo = Meter.shared.message
        }
    }
    @ViewBuilder var general:some View {
        Section("Behavior") {
            Toggle("Hide in full-screen apps",isOn:$hide)
            Toggle("Show battery when plugged in",isOn:$charging)
            Toggle("Trackpad feedback when adding or removing files",isOn:$haptic)
        }
        Section("Pointer") {
            Toggle("Expand on hover",isOn:$hover)
            Picker("Hover delay",selection:$delay) {
                Text("Quick").tag(0.04)
                Text("Medium").tag(0.18)
                Text("Long").tag(0.4)
            }.disabled(!hover)
            Toggle("Stretch toward the pointer",isOn:$magnet)
        }
    }
    @ViewBuilder var music:some View {
        Section("Playback") {
            Toggle("Match controls to album artwork",isOn:$colors)
            Toggle("Gently move artwork while playing",isOn:$drift)
            Toggle("Scroll on artwork to change player volume",isOn:$volume)
            Picker("Hide compact player after pausing",selection:$pause) {
                Text("Immediately").tag(0)
                Text("5 seconds").tag(5)
                Text("15 seconds").tag(15)
                Text("30 seconds").tag(30)
                Text("1 minute").tag(60)
            }
        }
        Section {
            Toggle("Waveform playbar",isOn:$wave)
            Toggle("React to system audio",isOn:$meter).onChange(of:meter) {
                Meter.shared.configure()
                meterInfo = Meter.shared.message
            }
            Toggle("Pulse album art with audio",isOn:$pulse).onChange(of:pulse) {
                Meter.shared.configure()
                meterInfo = Meter.shared.message
            }
            if !meterInfo.isEmpty { Text(meterInfo).font(.caption).foregroundStyle(.secondary) }
        } header:{ Text("Waveform and motion") }
          footer:{ Text("The waveform works without audio access. Audio reaction and artwork pulse use Mac output, including other apps, and need macOS 14.2 or later and system audio permission.") }
    }
    @ViewBuilder var files:some View {
        Section {
            Toggle("Add new screenshots to the shelf",isOn:$autoScreenshots)
                .onChange(of:autoScreenshots) { _,value in captures.configure(value) }
            if autoScreenshots { Text(captures.note).font(.caption).foregroundStyle(.secondary) }
            Toggle("Shake a dragged file to open Magic Shelf",isOn:$magicShelf)
        } header:{ Text("Quick capture") } footer:{
            Text("Screenshots stay in their original folder. Magic Shelf opens under the pointer and shares files and pins with the notch.")
        }
        Section {
            Picker("Files beside the camera",selection:$count) {
                Text("None").tag(0)
                ForEach(1...5,id:\.self) { Text("Up to \($0)").tag($0) }
            }
            Toggle("Show image previews",isOn:$previews)
            Picker("Removal animation",selection:Binding(get:{
                animateRemoval ? (fold ? "Crumple" : "Crumble") : "Off"
            },set:{ style in
                animateRemoval = style != "Off"
                fold = style == "Crumple"
            })) {
                Text("Off").tag("Off")
                Text("Crumble").tag("Crumble")
                Text("Crumple").tag("Crumple")
            }.pickerStyle(.segmented)
            Picker("Remove unpinned shortcuts after",selection:$hours) {
                Text("Never").tag(0.0)
                Text("15 minutes").tag(0.25)
                Text("1 hour").tag(1.0)
                Text("1 day").tag(24.0)
                Text("1 week").tag(168.0)
            }
        } header:{ Text("Shelf") }
          footer:{ Text("Hover and press Space for Quick Look. Right-click to pin a file or share it with AirDrop. Cleanup leaves originals in place.") }
        Section {
            Toggle("Show recent downloads",isOn:$downloads).onChange(of:downloads) { activity.refreshDownloads() }
            if downloads && !activity.downloadNote.isEmpty { Text(activity.downloadNote).font(.caption) }
        } footer:{ Text("Shows the last 15 minutes of downloads. Use + on a download to keep it on the shelf.") }
    }
    @ViewBuilder var activities:some View {
        Section {
            Toggle("Clipboard history",isOn:$clipboard).onChange(of:clipboard) { activity.watchClipboard() }
            if clipboard { Button("Clear history") { activity.clips.removeAll() } }
        } footer:{ Text("Keeps up to ten copied texts or images in memory. Unmarked sensitive items may appear. Turning this off clears the history.") }
        Section {
            Toggle("Upcoming calendar events",isOn:$calendar).onChange(of:calendar) { _,on in activity.calendar(request:on) }
            if calendar && !activity.calendarNote.isEmpty { Text(activity.calendarNote).font(.caption) }
        } footer:{ Text("Shows a countdown during the 15 minutes before an event. Event titles appear on hover.") }
        Section {
            Toggle("Show Focus moon",isOn:$focus).onChange(of:focus) { _,on in activity.focus(request:on) }
            if focus {
                HStack {
                    Image(systemName:"moon.fill").foregroundStyle(Color(hue:hue,saturation:0.48,brightness:1))
                    Slider(value:$hue,in:0...1) { Text("Base moon color") }
                }
                if !activity.focusNote.isEmpty { Text(activity.focusNote).font(.caption) }
            }
        } footer:{ Text("macOS shares whether Focus is active. Choose a color to match your preferred mode.") }
    }
}
