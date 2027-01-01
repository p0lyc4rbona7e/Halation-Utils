import SwiftUI

enum OpenLayout:String,CaseIterable {
    case classic = "Classic", compact = "Compact", mini = "Mini", side = "Side by Side"
    var width:CGFloat { self == .classic ? 490 : self == .compact ? 436 : self == .side ? 540 : 424 }
    var row:CGFloat { self == .classic ? 70 : self == .compact ? 56 : 78 }
    var art:CGFloat { self == .classic ? 58 : self == .compact ? 44 : 50 }
    var inset:CGFloat { self == .classic ? 33 : 26 }
    var depth:CGFloat { self == .classic ? 200 : self == .compact ? 150 : 94 }
    var detail:String {
        switch self {
        case .classic:return "Full player, timeline and active pane."
        case .compact:return "Smaller player with an inline slider above your pane."
        case .side:return "Music stays on the left as you swipe through panes on the right."
        case .mini:return "One row. Swipe or use the icons to switch between Music and your other panes."
        }
    }
}
enum SmallWidget:String,CaseIterable {
    case art = "Album artwork", wave = "Waveform", files = "File thumbnails", timer = "Timer", downloads = "Downloads", meeting = "Calendar", focus = "Focus", battery = "Battery"
    var badgeWidth:CGFloat {
        switch self {
        case .timer:return 23
        case .focus:return 21
        case .meeting:return 54
        case .downloads:return 25
        case .battery:return 72
        case .art,.wave,.files:return 0
        }
    }
    var icon:String {
        switch self {
        case .art:return "music.note"
        case .wave:return "waveform"
        case .files:return "tray"
        case .timer:return "timer"
        case .downloads:return "arrow.down.circle"
        case .meeting:return "calendar"
        case .focus:return "moon.fill"
        case .battery:return "battery.100.bolt"
        }
    }
}
struct LayoutOptions:View {
    @AppStorage("verticalPanes") private var vertical = false
    @ObservedObject var layout:Layout
    @AppStorage("compactFiles") private var limit = 5
    private func widgetToggle(_ widget:SmallWidget) -> some View {
        Toggle(isOn:Binding(get:{ layout.shows(widget) && (widget != .files || limit > 0) },set:{ on in
            if widget == .files && on && limit == 0 { limit = 5 }
            layout.show(widget,on)
        })) {
            Label(widget.rawValue,systemImage:widget.icon).frame(maxWidth:.infinity,alignment:.leading)
        }.toggleStyle(.switch).frame(maxWidth:.infinity)
    }
    var body:some View {
        Section {
            HStack(spacing:9) {
                ForEach(OpenLayout.allCases,id:\.self) { style in
                    Button {
                        layout.configure(style)
                    } label: {
                        VStack(spacing:7) {
                            VStack(spacing:4) {
                                Capsule().fill(.gray.opacity(0.35)).frame(width:33,height:4)
                                HStack(spacing:4) {
                                    RoundedRectangle(cornerRadius:3).fill(mint).frame(width:style.art/4,height:style.art/4)
                                    VStack(alignment:.leading,spacing:3) {
                                        Capsule().fill(.white).frame(width:25,height:2)
                                        Capsule().fill(style == .classic ? Color.gray : mint).frame(width:18,height:2)
                                    }
                                    Image(systemName:"play.fill").foregroundStyle(.white).font(.system(size:8))
                                    if style == .side {
                                        RoundedRectangle(cornerRadius:4).fill(.white.opacity(0.26)).frame(width:20,height:14)
                                    }
                                }
                                if style == .classic { Capsule().fill(mint).frame(width:62,height:2) }
                                if style == .compact || style == .classic { Capsule().fill(.white.opacity(0.22)).frame(width:61,height:8) }
                            }.padding(.vertical,5).frame(width:style.width/5.6).background(.black,in:RoundedRectangle(cornerRadius:10))
                            .frame(height:56,alignment:.top)
                            Text(style.rawValue).font(.system(size:12,weight:.medium))
                        }
                        .frame(maxWidth:.infinity).padding(.vertical,8)
                        .background(Color.accentColor.opacity(style == layout.style ? 0.1 : 0),in:RoundedRectangle(cornerRadius:12))
                        .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(style == layout.style ? Color.accentColor : .secondary.opacity(0.18),lineWidth:1.5))
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(style == layout.style ? .isSelected : [])
                }
            }
            Picker("Pane swipe direction",selection:$vertical) {
                Text("Horizontal").tag(false)
                Text("Vertical").tag(true)
            }.pickerStyle(.segmented)
            .onChange(of:vertical) { _,value in PaneSwipe.shared.vertical = value }
        } header:{ Text("Open notch") } footer:{ Text(layout.style.detail) }
        Section {
            ForEach(0..<4,id:\.self) { row in
                HStack(spacing:18) {
                    widgetToggle(SmallWidget.allCases[row*2])
                    Divider().frame(height:20)
                    widgetToggle(SmallWidget.allCases[row*2+1])
                }
            }
        } header:{ Text("Closed notch") } footer:{
            Text("These switches only change the closed notch. They don’t grant permissions or turn off the underlying features.")
        }
    }
}

struct InlinePlayer:View {
    @ObservedObject var player:Player
    let tint:Color
    let style:OpenLayout
    @AppStorage("volumeScroll") private var scroll = true
    var body:some View {
        HStack(spacing:10) {
            ZStack {
                if style == .mini { Cover(image:player.cover,size:style.art).modifier(PulseArt(playing:player.playing && player.cover != nil)) }
                if scroll && player.visible { VolumeGesture { player.adjustVolume($0) } }
            }.frame(width:style.art,height:style.art)
            VStack(alignment:.leading,spacing:0) {
                Text(player.volume.map { "Volume  \($0)%" } ?? (player.visible ? player.title : "Not Playing"))
                    .font(.system(size:14,weight:.semibold)).lineLimit(1)
                if style == .mini || style == .side {
                    Text(player.visible ? player.artist : "Spotify & Apple Music").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                if style == .side {
                    HStack(spacing:9) {
                        controls
                        Scrubber(player:player,tint:tint,inline:true).frame(height:24)
                    }.padding(.top,4)
                } else {
                    Scrubber(player:player,tint:tint,inline:true).frame(height:19)
                }
            }.frame(maxWidth:.infinity,alignment:.leading)
            .help([player.title,player.artist].filter{!$0.isEmpty}.joined(separator:" · "))
            if style != .side { controls }
        }.frame(height:style.row)
    }
    private var controls:some View {
        HStack(spacing:5) {
            Button { player.run("previous track") } label: { Image(systemName:"backward.fill").frame(width:27,height:32) }.disabled(!player.visible).help("Previous")
            Button { player.run("playpause") } label: {
                Image(systemName:player.playing ? "pause.fill" : "play.fill").font(.system(size:17,weight:.semibold)).foregroundStyle(tint)
                    .frame(width:37,height:37).background(tint.opacity(0.16),in:Circle())
            }.help("Play or pause")
            Button { player.run("next track") } label: { Image(systemName:"forward.fill").frame(width:27,height:32) }.disabled(!player.visible).help("Next")
        }
    }
}

struct WidgetPreview:View {
    @ObservedObject var layout:Layout
    @ObservedObject var player:Player
    @AppStorage("compactFiles") var count = 5
    var theme = Theme()
    @ViewBuilder private func badges(_ items:Set<SmallWidget>) -> some View {
        ForEach(SmallWidget.allCases.filter(items.contains),id:\.self) { item in
            Image(systemName:item.icon).foregroundStyle(theme.widget(item,theme.accent(player)))
        }
    }
    var body:some View {
        let tint = theme.accent(player)
        let wings = layout.balance(music:true,files:count,preview:true)
        let files = count > 0 && layout.shows(.files)
        VStack(spacing:7) {
            HStack(spacing:7) {
                badges(wings.left)
                if layout.shows(.art) { Cover(image:player.cover,size:22) }
                if layout.shows(.wave) && files { Levels(playing:true,tint:theme.widget(.wave,tint)) }
                Color.clear.frame(width:92,height:1)
                badges(wings.right)
                if files {
                    HStack(spacing:-4) {
                        ForEach(0..<count,id:\.self) { i in
                            Image(systemName:i.isMultiple(of:2) ? "photo.fill" : "folder.fill").foregroundStyle(i.isMultiple(of:2) ? .white : .cyan)
                        }
                    }
                } else if layout.shows(.wave) { Levels(playing:true,tint:theme.widget(.wave,tint)) }
            }.padding(.horizontal,22).frame(height:41).background(.black,in:Outline())
            Text("Closed notch preview").font(.caption).foregroundStyle(.secondary)
            Spacer(minLength:0)
        }.frame(maxWidth:.infinity).frame(height:82)
        .background(LinearGradient(colors:[tint.opacity(0.24),Color.indigo.opacity(0.14)],startPoint:.topLeading,endPoint:.bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius:16))
    }
}
