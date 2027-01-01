import SwiftUI

struct TimerRing:View {
    let color:Color
    @ObservedObject var activity:Activity
    var body:some View {
        ZStack {
            Circle().stroke(color.opacity(0.25),lineWidth:2)
            Circle().trim(from:0,to:activity.finished ? 1 : Double(activity.remaining)/Double(max(1,activity.total)))
                .stroke(color,style:StrokeStyle(lineWidth:2,lineCap:.round)).rotationEffect(.degrees(-90))
            Image(systemName:activity.finished ? "checkmark" : activity.paused ? "pause.fill" : "timer")
                .font(.system(size:9,weight:.semibold)).foregroundStyle(color)
        }.frame(width:17,height:17).help(activity.finished ? "Timer finished" : activity.label)
    }
}

struct Indicators:View {
    @ObservedObject var activity:Activity
    let items:Set<SmallWidget>
    let tint:Color
    var theme = Theme()
    var body:some View {
        HStack(spacing:0) {
            if items.contains(.timer) && activity.timerVisible { TimerRing(color:theme.widget(.timer,tint),activity:activity).frame(width:SmallWidget.timer.badgeWidth) }
            if items.contains(.focus) && activity.focused {
                Image(systemName:"moon.fill").foregroundStyle(theme.widget(.focus,tint)).frame(width:SmallWidget.focus.badgeWidth).help("Focus")
            }
            if items.contains(.meeting),let text = activity.meeting {
                HStack(spacing:3) {
                    Image(systemName:"calendar")
                    Text(String(text.prefix(while:{ $0 != " " }))).monospacedDigit()
                }.font(.system(size:11,weight:.medium)).foregroundStyle(theme.widget(.meeting,tint)).frame(width:SmallWidget.meeting.badgeWidth).help(text)
            }
            if items.contains(.downloads) && !activity.downloads.isEmpty {
                Image(systemName:"arrow.down.circle.fill").foregroundStyle(theme.widget(.downloads,tint)).frame(width:SmallWidget.downloads.badgeWidth).help("Recent downloads")
            }
            if items.contains(.battery),let charge = activity.charge {
                HStack(spacing:4) {
                    Image(systemName:"battery.100.bolt")
                    Text(charge).monospacedDigit()
                }.font(.system(size:12,weight:.medium)).foregroundStyle(theme.widget(.battery,tint)).frame(width:SmallWidget.battery.badgeWidth)
            }
        }.transition(.opacity.combined(with:.scale))
    }
}

struct ToolsRow:View {
    @ObservedObject var activity:Activity
    @ObservedObject var shelf:Shelf
    let tint:Color
    let pane:Drawer
    let narrow:Bool
    var theme = Theme()
    @AppStorage("clipboard") var enabled = false
    @AppStorage("downloads") var recent = false
    var body:some View {
        Group {
            switch pane {
            case .timer: timer
            case .clips:
                if !enabled { setup(narrow ? "Enable Clipboard History" : "Enable clipboard history in Settings") }
                else if activity.clips.isEmpty { Text("Copy text or an image to see it here.").foregroundStyle(.secondary) }
                else {
                    HStack {
                        ScrollView(.horizontal,showsIndicators:false) {
                            HStack {
                                ForEach(activity.clips) { clip in
                                    Button { activity.copy(clip) } label: {
                                        Group {
                                            if activity.copied == clip.id { Image(systemName:"checkmark.circle.fill").foregroundStyle(tint) }
                                            else if let image = clip.image { Image(nsImage:image).resizable().scaledToFit() }
                                            else { Text(clip.text ?? "").lineLimit(3).font(.caption) }
                                        }.padding(5).frame(width:102,height:53).background(.white.opacity(0.08),in:RoundedRectangle(cornerRadius:10))
                                    }.help("Copy again")
                                }
                            }
                        }
                        Button { activity.clips.removeAll() } label: { Image(systemName:"trash").padding(7) }.help("Clear clipboard history")
                    }
                }
            case .downloads:
                if !recent { setup(narrow ? "Enable Downloads" : "Enable recent downloads in Settings") }
                else if activity.downloads.isEmpty {
                    Text(activity.downloadNote.isEmpty ? "No downloads in the last 15 minutes" : activity.downloadNote).foregroundStyle(.secondary)
                } else {
                    ScrollView(.horizontal,showsIndicators:false) {
                        HStack {
                            ForEach(activity.downloads,id:\.self) { url in
                                VStack(spacing:3) {
                                    FilePreview(file:url,size:35)
                                    Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle).font(.caption)
                                }.frame(width:88,height:62)
                                .overlay(NativeDrag(file:url,remove:{}))
                                .overlay(alignment:.topTrailing) {
                                    Button {
                                        shelf.add([url]); feedback(); activity.select(.files)
                                    } label: { Image(systemName:"plus.circle.fill").padding(3) }.help("Keep on shelf")
                                }.onHover { PreviewController.shared.hover(url,$0) }
                                .onDisappear { PreviewController.shared.hover(url,false) }
                            }
                        }
                    }
                }
            case .files,.music: EmptyView()
            }
        }.padding(.horizontal,8).frame(maxWidth:.infinity)
    }
    func setup(_ label:String) -> some View {
        Button {
            let index = pane == .downloads ? 2 : 3
            (NSApp.delegate as? App)?.openSettings()
            DispatchQueue.main.async {
                NotificationCenter.default.post(name:Notification.Name("NotchPreferencesTab"),object:index)
            }
        } label: {
            Label(label,systemImage:"gearshape").foregroundStyle(tint)
        }
    }
    var timer:some View {
        HStack(spacing:7) {
            if activity.timerVisible {
                TimerRing(color:theme.widget(.timer,tint),activity:activity)
                Text(activity.finished ? "Time’s up" : activity.label).font(.system(size:narrow ? 19 : 24,weight:.medium,design:.rounded)).monospacedDigit()
                Spacer()
                if !activity.finished {
                    Button { activity.pause() } label: { Image(systemName:activity.paused ? "play.fill" : "pause.fill").padding(9) }
                }
                Button { activity.cancel() } label: { Image(systemName:"xmark").padding(9) }.help("Dismiss timer")
            } else {
                let stack = narrow ? AnyLayout(VStackLayout(spacing:5)) : AnyLayout(HStackLayout(spacing:7))
                stack {
                HStack(spacing:7) {
                ForEach([1,5,15,25],id:\.self) { m in
                    Button { activity.start(m*60) } label: {
                        Text("\(m)m").frame(width:36,height:narrow ? 27 : 32).background(.white.opacity(0.09),in:Capsule())
                    }
                }
                }
                if !narrow { Spacer() }
                HStack(spacing:12) {
                Stepper("\(activity.minutes) min",value:$activity.minutes,in:1...99).fixedSize()
                Button { activity.start(activity.minutes*60) } label: {
                    Image(systemName:"play.fill").frame(width:32,height:32).foregroundStyle(.black).background(tint,in:Circle())
                }.help("Start timer")
                }
                }
            }
        }
    }
}
