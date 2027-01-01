import AppKit

// A process-owned overlay independent of the user desktops. Resolve at runtime
// so a system without this interface can still use the ordinary AppKit panel.
final class DisplayOverlay {
    typealias Connection = @convention(c) () -> Int32
    typealias Create = @convention(c) (Int32, Int32, UnsafeRawPointer?) -> UInt64
    typealias Level = @convention(c) (Int32, UInt64, Int32) -> Void
    typealias Show = @convention(c) (Int32, CFArray) -> Void
    typealias Destroy = @convention(c) (Int32, UInt64) -> Void
    typealias Assign = @convention(c) (Int32, CFArray, CFArray) -> Void
    typealias Query = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private static let framework = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",RTLD_LAZY)
    static func lookup<T>(_ name:String,_ type:T.Type) -> T? {
        guard let lib = framework, let symbol = dlsym(lib,"SLS"+name) ?? dlsym(lib,"CGS"+name) else { return nil }
        return unsafeBitCast(symbol,to:type)
    }
    private let cid:Int32
    private let layer:UInt64
    private let destroy:Destroy
    private let membership:Query
    private let window:CFArray
    private var spaces:[NSNumber] {
        guard let result = membership(cid,15,window)?.takeRetainedValue() else { return [] }
        return result as? [NSNumber] ?? []
    }
    var independent:Bool { spaces == [NSNumber(value:layer)] }
    init?(_ panel:NSPanel) {
        guard let connect = Self.lookup("MainConnectionID",Connection.self),
              let create = Self.lookup("SpaceCreate",Create.self),
              let setLevel = Self.lookup("SpaceSetAbsoluteLevel",Level.self),
              let show = Self.lookup("ShowSpaces",Show.self),
              let add = Self.lookup("AddWindowsToSpaces",Assign.self),
              let remove = Self.lookup("RemoveWindowsFromSpaces",Assign.self),
              let query = Self.lookup("CopySpacesForWindows",Query.self),
              let end = Self.lookup("SpaceDestroy",Destroy.self),
              panel.windowNumber > 0 else { return nil }
        cid = connect()
        window = [NSNumber(value:panel.windowNumber)] as CFArray
        membership = query
        destroy = end
        layer = create(cid,1,nil)
        guard layer != 0 else { return nil }
        let target = [NSNumber(value:layer)] as CFArray
        let original = spaces
        setLevel(cid,layer,Int32(NSWindow.Level.statusBar.rawValue+1))
        add(cid,window,target)
        show(cid,target)
        guard spaces.contains(NSNumber(value:layer)) else { return nil }
        if !original.isEmpty { remove(cid,window,original as CFArray) }
        guard independent else {
            add(cid,window,original as CFArray)
            return nil
        }
    }
    deinit { if layer != 0 { destroy(cid,layer) } }
}
