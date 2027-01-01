import SwiftUI

enum NotchColor {
    static let presets:[(String,Int)] = [("Mint",0x78F0C2),("Sky",0x65CAFF),("Periwinkle",0x98A5FF),("Lilac",0xCD9FFF),("Rose",0xFF89AF),("Apricot",0xFFAE73),("Lemon",0xFBE478),("Pearl",0xEBEBF1)]
    static func color(_ rgb:Int) -> Color {
        Color(.sRGB,red:Double(rgb >> 16 & 255)/255,green:Double(rgb >> 8 & 255)/255,blue:Double(rgb & 255)/255)
    }
    static func rgb(_ color:Color) -> Int {
        guard let c = NSColor(color).usingColorSpace(.sRGB) else { return 0x78F0C2 }
        func byte(_ v:CGFloat) -> Int { Int((min(1,max(0,v))*255).rounded()) }
        return byte(c.redComponent)<<16 | byte(c.greenComponent)<<8 | byte(c.blueComponent)
    }
    static func ink(_ color:Color) -> Color {
        guard let c = NSColor(color).usingColorSpace(.sRGB) else { return .black }
        return c.redComponent*0.21+c.greenComponent*0.72+c.blueComponent*0.07 > 0.55 ? .black : .white
    }
}

extension SmallWidget {
    var accentBit:Int {
        switch self {
        case .wave:return 1
        case .timer:return 2
        case .focus:return 4
        case .meeting:return 8
        case .downloads:return 16
        case .battery:return 32
        case .art,.files:return 0
        }
    }
}

struct Theme:DynamicProperty {
    @AppStorage("widgetAccentMask") var mask = SmallWidget.wave.accentBit
    @AppStorage("focusHue") var hue = 0.71
    func follows(_ widget:SmallWidget) -> Bool { mask & widget.accentBit != 0 }
    func widget(_ widget:SmallWidget,_ accent:Color) -> Color {
        if follows(widget) { return accent }
        switch widget {
        case .timer,.meeting:return .orange
        case .focus:return Color(hue:hue,saturation:0.48,brightness:1)
        case .downloads:return .cyan
        case .battery:return .green
        default:return .white
        }
    }
    @AppStorage("albumColors") var matching = true
    @AppStorage("accentRGB") var base = 0x78F0C2
    @AppStorage("customDrops") var separate = false
    @AppStorage("airRGB") var air = 0x65CAFF
    @AppStorage("shelfRGB") var shelf = 0x78F0C2
    func accent(_ player:Player) -> Color {
        matching && player.playing && player.cover != nil ? player.accent : NotchColor.color(base)
    }
    func target(_ player:Player,airDrop:Bool) -> Color {
        separate ? NotchColor.color(airDrop ? air : shelf) : accent(player)
    }
}

struct ColorSettings:View {
    @ObservedObject var player:Player
    private func accentSwitch(_ item:SmallWidget) -> some View {
        Toggle(isOn:Binding(get:{ theme.follows(item) },set:{ on in
            if on { theme.mask |= item.accentBit } else { theme.mask &= ~item.accentBit }
        })) {
            HStack {
                Image(systemName:item.icon).foregroundStyle(theme.widget(item,theme.accent(player)))
                    .frame(width:32,height:26).background(.black,in:RoundedRectangle(cornerRadius:8))
                Text(item.rawValue)
            }.frame(maxWidth:.infinity,alignment:.leading)
        }.frame(maxWidth:.infinity)
    }

    var theme = Theme()
    private func picker(_ title:String,_ value:Binding<Int>) -> some View {
        ColorPicker(title,selection:Binding(get:{NotchColor.color(value.wrappedValue)},set:{value.wrappedValue = NotchColor.rgb($0)}),supportsOpacity:false)
    }
    var body:some View {
        Section {
            picker("Accent color",theme.$base)
            HStack {
                ForEach(NotchColor.presets,id:\.1) { name,rgb in
                    let color = NotchColor.color(rgb)
                    Button { theme.base = rgb } label: {
                        Circle().fill(color).frame(width:26,height:26)
                            .overlay(Circle().strokeBorder(.black.opacity(0.1),lineWidth:1))
                            .overlay {
                                if theme.base == rgb {
                                    Image(systemName:"checkmark").font(.system(size:12,weight:.bold)).foregroundStyle(NotchColor.ink(color))
                                }
                            }
                    }.buttonStyle(.plain).help(name).accessibilityLabel(name)
                    if name != "Pearl" { Spacer() }
                }
            }.padding(.vertical,3)
            Toggle("Match album artwork during playback",isOn:theme.$matching)
        } header:{ Text("Notch") } footer:{
            Text("Your accent is used when music is paused, there’s no artwork, or album matching is off.")
        }
        Section {
            HStack(spacing:18) { accentSwitch(.timer); accentSwitch(.meeting) }
            HStack(spacing:18) { accentSwitch(.focus); accentSwitch(.downloads) }
            HStack(spacing:18) { accentSwitch(.battery); accentSwitch(.wave) }
        } header:{ Text("Use accent for widgets") } footer:{
            Text("Each selected widget follows the current accent. Switch it off to use its own color.")
        }
        Section {
            Toggle("Use separate drop colors",isOn:theme.$separate)
            if theme.separate {
                picker("AirDrop · left",theme.$air)
                picker("File shelf · right",theme.$shelf)
            }
        } header:{ Text("Drag targets") } footer:{
            if !theme.separate { Text("Both targets follow the notch accent, including album colors.") }
        }
        Button("Restore Default Colors") {
            theme.mask = SmallWidget.wave.accentBit
            theme.base = 0x78F0C2
            theme.air = 0x65CAFF
            theme.shelf = 0x78F0C2
            theme.matching = true
            theme.separate = false
        }
    }
}
