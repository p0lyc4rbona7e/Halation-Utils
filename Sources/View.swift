import SwiftUI
import AppKit
import UniformTypeIdentifiers

final class Layout: ObservableObject {
    @Published var slide:CGFloat = 0
    @Published var expanded = false
    @Published var pinned = false
    @Published var dropping = false
    @Published var airTarget = false
    @Published var dragPoint = CGPoint(x:-2000,y:-2000)
    private(set) var leftCenter = CGPoint.zero
    private(set) var rightCenter = CGPoint.zero
    func track(_ point:CGPoint,frame:CGRect) {
        leftCenter = CGPoint(x:frame.minX-24,y:(bar+17)/2)
        rightCenter = CGPoint(x:frame.maxX+24,y:(bar+17)/2)
        if point != dragPoint { dragPoint = point }
    }
    func destination(_ point:CGPoint,frame:CGRect) -> Destination? {
        guard point.y >= 0 else { return nil }
        if dropping && !expanded {
            track(point,frame:frame)
            // Include the top corners and the magnet's travel. A drag pushed
            // against the bezel should still land on the indicated side.
            if point.y <= bar+21 {
                if point.x < frame.minX && point.x >= frame.minX-53 { return .airDrop }
                if point.x >= frame.maxX && point.x <= frame.maxX+53 { return .shelf }
            }
        }
        return frame.contains(point) ? .shelf : nil
    }
    @Published var pull:CGFloat = 0
    @Published var targeting = false
    @Published var gap: CGFloat = 170
    @Published var bar: CGFloat = 32
    @Published var style:OpenLayout = .classic
    @Published var hidden:Set<SmallWidget> = []
    var changed:()->Void = {}
    func configure(_ newStyle:OpenLayout) {
        if PaneSwipe.shared.tracking { PaneSwipe.shared.finish(time:0,cancelled:true) }
        style = newStyle
        UserDefaults.standard.set(newStyle.rawValue,forKey:"openLayout")
        Activity.shared.configureMini(newStyle == .mini)
        changed()
    }
    func shows(_ widget:SmallWidget) -> Bool { !hidden.contains(widget) }
    func show(_ widget:SmallWidget,_ on:Bool) {
        if on { hidden.remove(widget) } else { hidden.insert(widget) }
        UserDefaults.standard.set(hidden.map(\.rawValue),forKey:"hiddenWidgets")
        changed()
    }
    func restore() {
        let prefs = UserDefaults.standard
        hidden = Set((prefs.stringArray(forKey:"hiddenWidgets") ?? []).compactMap(SmallWidget.init(rawValue:)))
        style = OpenLayout(rawValue:prefs.string(forKey:"openLayout") ?? "") ?? .classic
        Activity.shared.configureMini(style == .mini)
    }
    var indicators:[SmallWidget] {
        let a = Activity.shared
        var items:[SmallWidget] = []
        if a.timerVisible { items.append(.timer) }
        if a.focused { items.append(.focus) }
        if a.meeting != nil { items.append(.meeting) }
        if !a.downloads.isEmpty { items.append(.downloads) }
        if a.charge != nil { items.append(.battery) }
        return items.filter(shows)
    }
    var indicatorWidth:CGFloat { indicators.reduce(0) { $0+$1.badgeWidth } }
    var openWidth:CGFloat { max(style.width,gap+(style == .mini ? 234 : 222)) }
    var canvas:CGFloat { gap+2*(96+indicatorWidth) }

    struct Wings {
        let left:Set<SmallWidget>, right:Set<SmallWidget>
        let leftWidth:CGFloat, rightWidth:CGFloat
    }

    func balance(music:Bool,files:Int,preview:Bool = false) -> Wings {
        let count = shows(.files) ? min(5,max(0,files)) : 0
        let art = music && shows(.art)
        let wave = music && shows(.wave)
        let left:CGFloat = art ? (count > 0 && wave ? 59 : 41) : (wave && count > 0 ? 34 : 10)
        let right:CGFloat = count == 0 ? (wave ? 41 : 10) : 40 + 14*CGFloat(count-1)
        let items = preview ? SmallWidget.allCases.filter { shows($0) && $0.badgeWidth > 0 } : indicators
        let total = items.reduce(CGFloat.zero) { $0+$1.badgeWidth }
        func width(_ base:CGFloat,_ badges:CGFloat) -> CGFloat {
            badges == 0 ? base : max(20,base+4)+badges
        }
        // At most five badges. Try every split while keeping artwork and files anchored.
        var best = 0
        var difference = CGFloat.infinity
        var l = left, r = right
        for mask in 0..<(1 << items.count) {
            var used:CGFloat = 0
            for i in items.indices where mask & (1 << i) != 0 { used += items[i].badgeWidth }
            let x = width(left,used), y = width(right,total-used)
            if abs(x-y) < difference {
                difference = abs(x-y)
                best = mask
                l = x
                r = y
            }
        }
        let leading = Set(items.indices.filter { best & (1 << $0) != 0 }.map { items[$0] })
        return Wings(left:leading,right:Set(items).subtracting(leading),leftWidth:l,rightWidth:r)
    }
    func bounds(music:Bool,files:Int) -> CGRect {
        if expanded { return CGRect(x:-openWidth/2,y:0,width:openWidth,height:height) }
        let wings = balance(music:music,files:files)
        return CGRect(x:-gap/2-wings.leftWidth,y:0,width:gap+wings.leftWidth+wings.rightWidth,height:height)
    }
    var height: CGFloat { bar + (expanded ? style.depth : 0) }
    func hoverContains(_ point:CGPoint,frame:CGRect) -> Bool {
        guard point.y >= 0 else { return false }
        if !expanded && abs(point.x) <= gap/2 && point.y <= bar+6 { return true }
        guard point.y < frame.height && point.x >= frame.minX && point.x <= frame.maxX else { return false }
        return Outline().path(in:CGRect(origin:.zero,size:frame.size))
            .contains(CGPoint(x:point.x-frame.minX,y:max(0.5,point.y)))
    }
    var toggle = {}
    var choose = {}
    var close = {}
}
let mint = Color(red: 0.47, green: 0.94, blue: 0.76)
struct Outline: Shape {
    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height, b = min(h*0.48, 33)
        var p = Path()
        p.move(to: .zero)
        p.addLine(to: CGPoint(x:w,y:0))
        p.addQuadCurve(to: CGPoint(x:w-10,y:10), control: CGPoint(x:w-10,y:0))
        p.addLine(to: CGPoint(x:w-10,y:h-b))
        p.addQuadCurve(to: CGPoint(x:w-10-b,y:h),control: CGPoint(x:w-10,y:h))
        p.addLine(to: CGPoint(x:10+b,y:h))
        p.addQuadCurve(to: CGPoint(x:10,y:h-b),control: CGPoint(x:10,y:h))
        p.addLine(to: CGPoint(x:10,y:10))
        p.addQuadCurve(to: .zero,control: CGPoint(x:10,y:0))
        return p
    }
}
struct Notch: View {
    @ObservedObject var layout: Layout
    @ObservedObject private var activity = Activity.shared
    @AppStorage("volumeScroll") private var scroll = true
    @ObservedObject var shelf: Shelf
    @ObservedObject var player: Player
    @AppStorage("compactFiles") private var compactLimit = 5
    @AppStorage("crumble") private var animateRemoval = true
    @AppStorage("foldOnRemoval") private var fold = false
    var theme = Theme()
    private var tint:Color { theme.accent(player) }
    @State private var effects:[RemovalEffect] = []
    @Environment(\.accessibilityReduceMotion) private var reduced
    private func dismiss(_ file:URL, _ center:CGPoint) {
        if !reduced && animateRemoval {
            let effect = RemovalEffect(file:file,center:center,fold:fold)
            effects.append(effect)
            DispatchQueue.main.asyncAfter(deadline:.now()+RemovalEffect.duration) {
                effects.removeAll { $0.id == effect.id }
            }
        }
        withAnimation(reduced || !animateRemoval ? .easeOut(duration:0.12) : .spring(response:0.31,dampingFraction:0.89).delay(0.1)) {
            shelf.remove(file)
        }
    }
    private var paneRow:some View {
        PaneStrip(activity:activity,shelf:shelf,layout:layout,player:player,tint:tint) {
            HStack(spacing:8) {
            if shelf.files.isEmpty {
                Button(action:layout.choose) {
                    HStack(spacing:11) {
                        Image(systemName:"tray.and.arrow.down").font(.system(size:19,weight:.medium))
                        Text(layout.targeting ? "Release to add" : "Drop files here").font(.system(size:14,weight:.medium))
                    }.padding(.leading,18).frame(maxWidth:.infinity,alignment:.leading)
                    .foregroundStyle(layout.targeting ? theme.target(player,airDrop:false) : Color.white.opacity(0.64))
                }
            } else {
                FileFan(shelf:shelf,tint:tint,dismiss:dismiss).transition(reduced ? .opacity : .identity)
            }
            Button(action:layout.choose) {
                Image(systemName:"plus").font(.system(size:14,weight:.medium)).frame(width:29,height:29)
                    .background(.white.opacity(0.1),in:Circle())
            }.help("Add files or folders").padding(.trailing,13)
            }
        }
        .background(.white.opacity(layout.targeting ? 0.13 : 0.065),in:RoundedRectangle(cornerRadius:21,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:21,style:.continuous).stroke(.white.opacity(0.08),lineWidth:0.6))
    }
    var body: some View {
        let limit = layout.shows(.files) ? min(5,max(0,compactLimit)) : 0
        let art = player.compactMusic && layout.shows(.art)
        let wave = player.compactMusic && layout.shows(.wave)
        let mini = layout.style == .mini
        let count = min(limit,shelf.files.count)
        let wings = layout.balance(music:player.compactMusic,files:count)
        let bounds = layout.bounds(music:player.compactMusic,files:count)
        let swap:AnyTransition = reduced ? .opacity : .opacity.combined(with:.scale(scale:0.68))
        VStack(spacing:0) {
            HStack(spacing:mini && layout.expanded ? 1 : 4) {
                if layout.expanded {
                    Button(action: layout.close) { Image(systemName:"chevron.up").foregroundStyle(.secondary).frame(width:28,height:24) }.help("Collapse")
                    if mini { drawerButton(.music) }
                    drawerButton(.files)
                    drawerButton(.timer)
                    Spacer()
                    drawerButton(.clips)
                    drawerButton(.downloads)
                    Button {
                        withAnimation(reduced ? nil : .spring(response:0.26,dampingFraction:0.78)) { layout.pinned.toggle() }
                    } label: {
                        Image(systemName:"pin.fill")
                            .font(.system(size:11,weight:.medium))
                            .rotationEffect(.degrees(layout.pinned ? 0 : 36))
                            .foregroundStyle(layout.pinned ? tint : .white.opacity(0.68))
                            .frame(width:22,height:22)
                            .background(layout.pinned ? tint.opacity(0.2) : .white.opacity(0.085),in:Circle())
                            .overlay(Circle().strokeBorder(layout.pinned ? tint.opacity(0.4) : .white.opacity(0.1),lineWidth:0.65))
                            .frame(width:28,height:layout.bar)
                            .contentShape(Rectangle())
                    }.help(layout.pinned ? "Unpin" : "Keep open")
                } else {
                    if !wings.left.isEmpty { Indicators(activity:activity,items:wings.left,tint:tint) }
                    if art { Color.clear.frame(width:min(21,layout.bar-5)) }
                    if wave {
                        if count > 0 {
                            Levels(playing:player.playing,tint:theme.widget(.wave,tint)).transition(swap)
                        }
                    }
                    Spacer(minLength:0)
                    if !wings.right.isEmpty { Indicators(activity:activity,items:wings.right,tint:tint) }
                    if count > 0 {
                        HStack(spacing:-6) {
                            ForEach(Array(shelf.files.prefix(limit)),id:\.self) { file in
                                FilePreview(file:file,size:20)
                                    .shadow(color:.black,radius:2,x:-2)
                                    .transition(swap)
                            }
                        }.transition(swap)
                    } else if wave {
                        Levels(playing:player.playing,tint:theme.widget(.wave,tint)).frame(width:21).transition(swap)
                    }
                }
            }
            .padding(.horizontal,layout.expanded ? (mini ? 19 : 26) : 16)
            .frame(height:layout.bar).contentShape(Rectangle())
            .onTapGesture { if !layout.expanded { layout.toggle() } }
            if layout.expanded {
                VStack(spacing:0) {
                if layout.style == .side {
                    HStack(spacing:14) {
                        InlinePlayer(player:player,tint:tint,style:.side)
                        paneRow.frame(width:220)
                    }
                    .padding(.leading,layout.style.inset).padding(.trailing,20)
                    .padding(.top,4).padding(.bottom,12)
                } else {
                if layout.style == .classic {
                HStack(spacing:13) {
                    Color.clear.frame(width:58,height:58)
                    VStack(alignment:.leading,spacing:4) {
                        Text(player.volume.map { "Volume  \($0)%" } ?? (player.visible ? player.title : "Not Playing")).font(.system(size:17,weight:.semibold)).lineLimit(1)
                        Text(player.visible ? (player.artist.isEmpty ? player.source : player.artist) : "Spotify & Apple Music")
                            .lineLimit(1).font(.system(size:13,weight:.medium)).foregroundStyle(.white.opacity(0.58))
                    }.frame(maxWidth:.infinity,alignment:.leading)
                    .contentTransition(.opacity)
                    .animation(.easeInOut(duration:reduced ? 0.12 : 0.24),value:[player.title,player.artist])
                    HStack(spacing:10) {
                        transport("backward.fill","previous track","Previous")
                        Button { player.run("playpause") } label: {
                            Image(systemName:player.playing ? "pause.fill" : "play.fill").resizable().scaledToFit().frame(width:20,height:20).foregroundStyle(tint).offset(x:player.playing ? 0 : 1.5).frame(width:48,height:48).background(tint.opacity(0.16),in:Circle()).overlay(Circle().stroke(.white.opacity(0.11),lineWidth:0.6))
                        }.help(player.visible ? "Play or pause" : "Open player")
                        transport("forward.fill","next track","Next")
                    }
                }.padding(.horizontal,33).frame(height:70)
                Scrubber(player:player,tint:tint).padding(.horizontal,34).frame(height:30)
                } else if layout.style == .compact {
                    InlinePlayer(player:player,tint:tint,style:.compact).padding(.horizontal,layout.style.inset)
                }
                paneRow
                .padding(.horizontal,layout.style == .classic ? 27 : 20)
                .padding(.top,layout.style == .classic ? 5 : mini ? 2 : 4)
                .padding(.bottom,layout.style == .classic ? 17 : mini ? 14 : 12)
                }
                }.frame(width:layout.openWidth)
                .overlay(alignment:.topLeading) {
                    if layout.style == .classic && scroll && player.visible {
                        VolumeGesture { player.adjustVolume($0) }.frame(width:58,height:58).padding(.leading,33).padding(.top,6)
                    }
                }
                .coordinateSpace(name:"shelfPanel")
                .overlay { if !effects.isEmpty { RemovalLayer(effects:effects).transition(.identity) } }
                .transition(reduced ? .opacity : .opacity.combined(with:.offset(y:-14)))
            }
        }
        .buttonStyle(SoftPress()).frame(width:bounds.width,height:layout.height,alignment:.top)
         .background {
            ZStack {
                Color.black
                if layout.expanded {
                    RadialGradient(colors:[tint.opacity(0.3),tint.opacity(0.11),.clear],center:UnitPoint(x:0.14,y:0.31),startRadius:0,endRadius:198)
                        .mask(LinearGradient(stops:[.init(color:.clear,location:0.29),.init(color:.black,location:0.88)],startPoint:.top,endPoint:.center))
                }
            }
        }.clipShape(Outline())
        .overlay(Outline().stroke(layout.targeting ? theme.target(player,airDrop:false) : .white.opacity(layout.expanded ? 0.12 : 0),lineWidth:1).mask(Rectangle().padding(.top,layout.bar)))
        .background(alignment:.topLeading) {
            if layout.dropping && !layout.expanded {
                DropWing(layout:layout,air:true,tint:theme.target(player,airDrop:true))
            }
        }
        .background(alignment:.topTrailing) {
            if layout.dropping && !layout.expanded {
                DropWing(layout:layout,air:false,tint:theme.target(player,airDrop:false))
            }
        }
        .shadow(color:.black.opacity(layout.expanded ? 0.27 : 0),radius:10,y:5)
        .contentShape(Outline())
        .scaleEffect(x:1+abs(layout.pull)*0.016,y:1+abs(layout.pull)*0.045,anchor:.top)
        .offset(x:bounds.midX+layout.pull*2.5)
        .animation(.interactiveSpring(response:0.18,dampingFraction:0.9),value:layout.pull)
        .overlay(alignment:.top) {
            FloatingCover(image:player.cover,bar:layout.bar,gap:layout.gap,playing:player.playing,compact:art,
                style:layout.style,openWidth:layout.openWidth,fileOffset:count > 0 && wave ? 18 : 0,progress:layout.expanded ? 1 : 0)
                .opacity(mini && layout.expanded ? 0 : 1)
        }
        .animation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .easeInOut(duration:0.27),value:player.compactMusic)
        .animation(reduced ? .easeOut(duration:0.13) : .spring(response:0.33,dampingFraction:0.89),value:count)
        .animation(reduced ? nil : .spring(response:0.32,dampingFraction:0.84),value:layout.indicatorWidth)
        .animation(reduced ? nil : .easeInOut(duration:0.32),value:tint)
        .preferredColorScheme(.dark).environment(\.colorScheme,.dark)
        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
        .offset(y:layout.slide)
    }
    func drawerButton(_ target:Drawer) -> some View {
        Button {
            withAnimation(reduced ? .easeOut(duration:0.14) : .spring(response:0.32,dampingFraction:0.89)) {
                activity.select(activity.drawer == target && layout.style != .mini ? .files : target)
            }
        } label: {
            let active = activity.drawer == target
            Image(systemName:target.icon).font(.system(size:12,weight:.semibold))
                .foregroundStyle(active ? tint : .white.opacity(0.58))
                .frame(width:24,height:22).background(active ? tint.opacity(0.15) : .clear,in:Capsule())
                .overlay(alignment:.topTrailing) {
                    if (target == .downloads && !activity.downloads.isEmpty) || (target == .timer && activity.timerVisible) {
                        Circle().fill(theme.widget(target == .timer ? .timer : .downloads,tint)).frame(width:5,height:5)
                    }
                }
        }.help(target.rawValue)
    }
    func transport(_ icon:String,_ command:String,_ help:String) -> some View {
        Button { player.run(command) } label: { Image(systemName:icon).font(.system(size:16)).frame(width:30,height:32) }.help(help).disabled(!player.visible)
    }
}
struct FileFan: View {
    @ObservedObject var shelf:Shelf
    let tint:Color
    let dismiss:(URL,CGPoint)->Void
    @State private var spread = false
    @Environment(\.accessibilityReduceMotion) var reduced
    var body: some View {
        GeometryReader { area in
            let count = shelf.files.count
            let step = min(34,max(12,(area.size.width-74)/CGFloat(max(1,count-1))))
            let activeFiles = spread ? shelf.files : Array(shelf.files.prefix(max(1,Int((area.size.width-72)/step)+1)))
            ScrollView(.horizontal,showsIndicators:false) {
                HStack(spacing:spread ? 2 : step-72) {
                    ForEach(Array(activeFiles.enumerated()),id:\.element) { index,file in
                        FileTile(shelf:shelf,tint:tint,dismiss:dismiss,url:file,spread:spread)
                            .transition(.asymmetric(insertion:.opacity,removal:reduced ? .opacity : .identity))
                            .rotationEffect(.degrees(spread ? 0 : (index.isMultiple(of:2) ? -3 : 3)))
                            .zIndex(Double(-index))
                    }
                }.frame(height:78)
            }.scrollDisabled(!spread).allowsHitTesting(spread)
            if !spread && CGFloat(count-1)*step+156 < area.size.width {
                Text(count == 1 ? shelf.files[0].lastPathComponent : "\(count) files")
                    .lineLimit(1).font(.system(size:13,weight:.medium)).foregroundStyle(.white.opacity(0.7))
                    .padding(.leading,71+CGFloat(count-1)*step)
                    .frame(height:78)
                    .allowsHitTesting(false)
            }
        }.animation(reduced ? nil : .spring(response:0.32,dampingFraction:0.86),value:shelf.files)
        .contentShape(Rectangle()).onHover { over in
            if over || NSEvent.pressedMouseButtons == 0 {
                withAnimation(reduced ? nil : .spring(response:0.34,dampingFraction:0.82)) { spread = over }
            }
        }
    }
}
struct FileTile: View {
    @ObservedObject var shelf:Shelf
    let tint:Color
    let dismiss:(URL,CGPoint)->Void
    let url: URL
    let spread: Bool
    @State var hover = false
    var body: some View {
        let pinned = shelf.pinned(url)
        let exists = FileManager.default.fileExists(atPath:url.path)
        VStack(spacing:6) {
            FilePreview(file:url,size:spread ? 36 : 44).shadow(color:.black.opacity(0.45),radius:3,x:2,y:1)
            if spread { Text(exists ? url.lastPathComponent : "Missing").font(.caption).lineLimit(1).truncationMode(.middle) }
        }.padding(5).frame(width:72,height:68)
        .background(.white.opacity(hover ? 0.11 : 0),in:RoundedRectangle(cornerRadius:13))
        .overlay(alignment:.topLeading) {
            if pinned {
                Image(systemName:"pin.fill").font(.system(size:9,weight:.semibold))
                    .foregroundStyle(NotchColor.ink(tint)).frame(width:16,height:16).background(tint,in:Circle()).padding(2)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle()).help(url.path)
        .overlay {
            if spread {
                GeometryReader { proxy in
                    let rect = proxy.frame(in:.named("shelfPanel"))
                    let remove = { feedback(); dismiss(url,CGPoint(x:rect.midX,y:rect.midY-10)) }
                    NativeDrag(file:url,shelf:shelf,remove:remove)
                        .frame(width:proxy.size.width,height:proxy.size.height)
                        .overlay(alignment:.topTrailing) {
                            if hover && !pinned { Button(action:remove) { Image(systemName:"xmark.circle.fill").padding(4) }.help("Remove from shelf") }
                        }
                }
            }
        }.onHover { over in
            hover = over
            PreviewController.shared.hover(url,over && spread)
        }
        .onChange(of:spread) { _,open in if hover { PreviewController.shared.hover(url,open) } }
        .onDisappear { PreviewController.shared.hover(url,false) }
    }
}

struct Cover: View {
    let image:NSImage?
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        ZStack {
            Group {
                if let image { Image(nsImage:image).resizable().scaledToFill() }
                else {
                    LinearGradient(colors:[mint,Color.teal,Color.indigo.opacity(0.65)],startPoint:.topLeading,endPoint:.bottomTrailing)
                        .overlay(Image(systemName:"music.note").font(.system(size:size*0.5,weight:.semibold)).foregroundStyle(.white).shadow(color:.black.opacity(0.24),radius:3,y:2))
                }
            }
            .frame(width:size,height:size)
            .id(image.map(ObjectIdentifier.init))
            .transition(.asymmetric(
                insertion:.opacity.combined(with:.scale(scale:reduced ? 1 : 1.055)).combined(with:.offset(x:reduced ? 0 : size*0.36)),
                removal:.opacity.combined(with:.offset(x:reduced ? 0 : -size*0.16)).animation(.easeIn(duration:reduced ? 0.15 : 0.48))))
        }
        .frame(width:size,height:size)
        .clipShape(RoundedRectangle(cornerRadius:size*0.23,style:.continuous))
    }
}
struct Levels: View {
    @AppStorage("audioMeter") private var reactive = false
    @ObservedObject private var meter = Meter.shared
    let playing: Bool
    let tint: Color
    @Environment(\.accessibilityReduceMotion) var reduced
    var body: some View {
        TimelineView(.animation(minimumInterval:1/24,paused:!playing || reduced || (reactive && !meter.values.isEmpty))) { clock in
            HStack(spacing:2) {
                ForEach(0..<4) { i in
                    let wave = sin(clock.date.timeIntervalSinceReferenceDate * (7+Double(i)) + Double(i))
                    let live = reactive && playing && meter.values.count == 4 && !reduced
                    let height = live ? 3 + 13*meter.values[i] : (playing ? 9 + 5*wave : [4,9,6,4][i])
                    Capsule().fill(tint).frame(width:2,height:height)
                        .animation(live ? .linear(duration:0.055) : nil,value:height)
                }
            }.frame(height:16)
        }
    }
}
struct Scrubber: View {
    @ObservedObject var player: Player
    var tint:Color = mint
    var inline = false
    @AppStorage("waveTrack") var waveTrack = false
    @Environment(\.accessibilityReduceMotion) var reduced
    @State var drag: Double?
    @State var over = false
    func stamp(_ t:Double) -> String { String(format:"%d:%02d",Int(t)/60,Int(t)%60) }
    var body: some View {
        TimelineView(.periodic(from:.now,by:0.25)) { clock in
            let total = player.duration
            let elapsed = player.playing ? max(0,clock.date.timeIntervalSince(player.sampled)) : 0
            let t = drag ?? min(total,player.position+elapsed)
            HStack(spacing:10) {
                if !inline { Text(stamp(t)) }
                GeometryReader { box in
                    let width = box.size.width
                    let progress = total > 0 ? min(1,t/total) : 0
                    let active = drag != nil
                    let barHeight:CGFloat = active ? 9 : (over ? 6 : 4)
                    ZStack(alignment:.leading) {
                        if waveTrack {
                            WaveTrack(tint:tint,progress:progress,playing:player.playing,active:active || over)
                        } else {
                            Capsule().fill(.white.opacity(0.22)).frame(height:barHeight)
                            Capsule().fill(tint).frame(width:width*progress,height:barHeight)
                        }
                        GlassThumb(tint:tint)
                            .frame(width:32,height:20)
                            .scaleEffect(active ? 1 : 0.32)
                            .opacity(active ? 1 : 0)
                            .offset(x:min(max(0,width-32),max(0,width*progress-16)))
                    }
                    .animation(.easeOut(duration:0.14),value:over)
                    .animation(reduced ? nil : .spring(response:0.23,dampingFraction:0.78),value:active)
                    .frame(height:24).contentShape(Rectangle()).onHover { over = $0 }
                    .gesture(DragGesture(minimumDistance:0).onChanged { v in
                        drag = total * max(0,min(1,v.location.x/max(1,width)))
                    }.onEnded { _ in
                        if let drag { player.seek(drag) }
                        drag = nil
                    }).allowsHitTesting(total > 0)
                }.frame(height:24)
                if !inline { Text("−"+stamp(max(0,total-t))) }
            }.font(.system(size:11,weight:.medium,design:.rounded).monospacedDigit()).foregroundStyle(.secondary)
        }
    }
}


struct SoftPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) var reduced
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration:Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed && !reduced ? 0.9 : 1)
            .opacity(enabled ? (configuration.isPressed ? 0.72 : 1) : 0.45)
            .animation(.spring(response:0.23,dampingFraction:0.78),value:configuration.isPressed)
    }
}


struct GlassThumb:View {
    let tint:Color
    @Environment(\.accessibilityReduceTransparency) var opaque
    @ViewBuilder var body:some View {
        if opaque {
            Capsule().fill(tint).overlay(Capsule().strokeBorder(.white,lineWidth:1))
        } else if #available(macOS 26.0, *) {
            Capsule().fill(tint.opacity(0.15))
                .glassEffect(.regular.tint(tint.opacity(0.28)),in:Capsule())
                .overlay(Capsule().fill(LinearGradient(colors:[.white.opacity(0.32),.clear,tint.opacity(0.17)],startPoint:.top,endPoint:.bottom)))
                .overlay(Capsule().strokeBorder(LinearGradient(colors:[.white.opacity(0.9),.white.opacity(0.24),.white.opacity(0.6)],startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:0.8))
                .shadow(color:tint.opacity(0.24),radius:5,y:1)
        } else {
            Capsule().fill(.ultraThinMaterial)
                .overlay(Capsule().fill(tint.opacity(0.28)))
                .overlay(Capsule().strokeBorder(LinearGradient(colors:[.white.opacity(0.88),.white.opacity(0.16),.white.opacity(0.59)],startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:1))
                .shadow(color:.black.opacity(0.4),radius:3,y:2)
        }
    }
}
