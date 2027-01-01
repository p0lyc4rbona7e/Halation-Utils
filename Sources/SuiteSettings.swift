import SwiftUI
import ServiceManagement

enum Halo {
    static let symbol:NSImage = {
        let icon=NSImage(size:NSSize(width:19,height:19),flipped:false) { _ in
            for (inset,width,opacity) in [(1.0,1.0,0.43),(4.0,1.8,1.0)] {
                NSColor.black.withAlphaComponent(opacity).setStroke()
                let ring=NSBezierPath(ovalIn:CGRect(x:inset,y:inset,width:19-inset*2,height:19-inset*2))
                ring.lineWidth=width;ring.stroke()
            }
            return true
        }
        icon.isTemplate=true;icon.accessibilityDescription="Halation Utils"
        return icon
    }()
}
struct SuiteSettings:View {
    let app:App
    @ObservedObject var dock:DockController
    @AppStorage("notchEnabled") var notch=true
    @AppStorage("dockEnabled") var enabled=true
    @AppStorage("dockDelay") var delay=0.34
    @AppStorage("dockOtherSpaces") var spaces=true
    @AppStorage("previewSize") var size=0
    @AppStorage("dockTitles") var titles=true
    @AppStorage("dockCadence") var cadence=1.0
    @AppStorage("dockRefraction") var refraction=false
    @AppStorage("dockMotion") var motion=true
    @State var page=0
    @State var login=SMAppService.mainApp.status

    func row(_ id:Int,_ title:String,_ symbol:String,_ state:Bool?=nil)->some View {
        Button {page=id} label:{
            HStack(spacing:10) {
                Image(systemName:symbol).frame(width:17).foregroundStyle(page==id ? Color.accentColor:Color.secondary)
                Text(title).lineLimit(1).minimumScaleFactor(0.88).fontWeight(page==id ? .medium:.regular)
                Spacer()
                if let state {Circle().fill(state ? Color.mint:Color.secondary.opacity(0.3)).frame(width:7,height:7).accessibilityLabel(state ? "On":"Off")}
            }.padding(.horizontal,10).frame(height:34).contentShape(Rectangle())
             .background(page==id ? Color.primary.opacity(0.09):.clear,in:RoundedRectangle(cornerRadius:9))
        }.buttonStyle(.plain)
    }
    var body:some View {
        HStack(spacing:0) {
            VStack(alignment:.leading,spacing:4) {
                HStack(spacing:8) {
                    Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:36,height:36)
                    Text("Halation Utils").font(.headline)
                }.padding(.bottom,20)
                row(0,"General","gearshape")
                Text("Modules").font(.caption).foregroundStyle(.secondary).padding(.top,15).padding(.leading,10)
                row(1,"Dynamic Notch","rectangle.topthird.inset.filled",notch)
                row(2,"Dynamic Dock","dock.rectangle",enabled)
                Spacer()
                Text("Version 1.0.0").font(.caption).foregroundStyle(.secondary).padding(.leading,10)
            }.padding(.horizontal,10).padding(.vertical,20).frame(width:189).background(.thinMaterial)
            Divider()
            if page==1 && notch {
                NotchSettings(player:app.player,layout:app.layout){app.toggleLogin()}
            } else {
                VStack(alignment:.leading,spacing:0) {
                    Text(["General","Dynamic Notch","Dynamic Dock"][page]).font(.title2.bold()).padding(.top,24).padding(.horizontal,22)
                    if page==2 && enabled {
                        DockSettingsPreview(live:dock.model,dock:dock)
                            .padding(.horizontal,20).padding(.top,12)
                    }
                    Form {
                        if page==0 {
                            Section("Modules") {
                                Toggle("Dynamic Notch",isOn:Binding(get:{notch},set:app.setNotch))
                                Toggle("Dynamic Dock",isOn:Binding(get:{enabled},set:app.setDock))
                            }
                            Section("Startup") {
                                if login == .requiresApproval {Button("Approve in Login Items…"){app.toggleLogin()}}
                                else {Toggle("Open at login",isOn:Binding(get:{login == .enabled},set:{on in app.setLogin(on);login=app.login.status}))}
                            }
                            if enabled {access}
                        } else if page==1 {
                            Toggle("Enable Dynamic Notch",isOn:Binding(get:{notch},set:app.setNotch))
                            Text("Your Notch settings are saved while the module is off.").foregroundStyle(.secondary)
                        } else {
                            Toggle("Enable Dynamic Dock",isOn:Binding(get:{enabled},set:app.setDock))
                            Section("Window previews") {
                                Toggle("Edge refraction",isOn:$refraction).onChange(of:refraction){dock.dismiss()}
                                    .help("Samples the screen behind the preview while open. The edge is processed in memory.")
                                Picker("Size",selection:Binding(get:{size},set:dock.resize)) {
                                    Text("Compact").tag(0);Text("Medium").tag(1);Text("Large").tag(2)
                                }
                                Picker("Hover delay",selection:$delay) {
                                    Text("Short").tag(0.16);Text("Standard").tag(0.34);Text("Long").tag(0.6)
                                }
                                Picker("Thumbnail refresh",selection:$cadence) {
                                    Text("Every half second").tag(0.5)
                                    Text("Every second").tag(1.0)
                                    Text("Every 3 seconds").tag(3.0)
                                }
                                Toggle("Show window titles",isOn:$titles).onChange(of:titles){dock.dismiss()}
                                Toggle("Animate placeholders",isOn:$motion)
                                Toggle("Include windows from other Spaces",isOn:$spaces).onChange(of:spaces){dock.indexSpace()}
                            }.disabled(!enabled)
                            if enabled {access}
                        }
                    }.formStyle(.grouped).toggleStyle(.switch)
                }.frame(width:540,height:640)
            }
        }.frame(width:730,height:640)
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)){_ in
            login=app.login.status;if enabled {dock.updateAccess()}
        }
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("NotchPreferencesTab"))){ note in
            if page != 1 {
                page=1
                let index=note.object as? Int ?? 0
                DispatchQueue.main.async {NotificationCenter.default.post(name:note.name,object:index)}
            }
        }
    }
    var access:some View {
        Section {
            permission("Accessibility",dock.accessibility,false)
            permission("Screen & System Audio Recording",dock.recording,true)
            if !dock.recording {
                VStack(alignment:.leading,spacing:6) {
                    Text("Missing from the list?").fontWeight(.medium)
                    Text("Use + under Screen & System Audio Recording and choose this copy of Halation Utils.").font(.callout).foregroundStyle(.secondary)
                    HStack {
                        Button("Open System Settings"){dock.openRecordingSettings()}
                        Button("Show App in Finder"){NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])}
                    }
                }
            }
        } header:{Text("Dynamic Dock access")} footer:{
            Text("Accessibility identifies Dock icons and switches windows. Screen access supplies thumbnails on hover. Images stay in memory. If macOS asks, quit and reopen Halation Utils.")
        }
    }
    func permission(_ label:String,_ granted:Bool,_ screen:Bool)->some View {
        HStack {
            Text(label); Spacer()
            if granted {Label("Allowed",systemImage:"checkmark.circle.fill").foregroundStyle(.green)}
            else {Button("Allow…"){dock.requestAccess(screen)}.accessibilityLabel("Allow "+label)}
        }
    }
}
