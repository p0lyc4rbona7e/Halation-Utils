import Cocoa
import ScreenCaptureKit

/// WindowServer metadata is independent of AXWindows, which some applications
/// restrict to the front desktop. Only inspect Space membership, never move it.
struct SpaceWindow {
    let id:CGWindowID
    let frame:CGRect
    let title:String
    let visible:Bool
    let remote:Bool
    let full:Bool
    // nil means the OS did not supply a primary window list.
    var isTile:Bool?=nil
    var usable:Bool {frame.width>90 && frame.height>60}
    func include(otherSpaces:Bool, identified:Bool)->Bool {
        guard usable,isTile != false else{return false}
        if visible {return identified || !title.isEmpty}
        return otherSpaces && (remote || identified)
    }

    struct Membership {
        typealias Managed = @convention(c) (Int32)->Unmanaged<CFArray>?
        private let connection=DisplayOverlay.lookup("MainConnectionID",DisplayOverlay.Connection.self)?()
        private let query=DisplayOverlay.lookup("CopySpacesForWindows",DisplayOverlay.Query.self)
        private var current=Set<UInt64>()
        private var desktops=Set<UInt64>()
        private var fullscreen=Set<UInt64>()
        private var owners=[UInt64:Set<CGWindowID>]()
        static func tiles(_ space:[String:Any])->Set<CGWindowID> {
            let layout=space["TileLayoutManager"] as? [String:Any]
            let tiles=layout?["TileSpaces"] as? [[String:Any]] ?? []
            // fs_wid on the parent can refer to a transition surface.
            return Set(tiles.compactMap{($0["TileWindowID"] as? NSNumber)?.uint32Value}.filter{$0 != 0})
        }
        init(){
            guard let connection,let copy=DisplayOverlay.lookup("CopyManagedDisplaySpaces",Managed.self),
                  let displays=copy(connection)?.takeRetainedValue() as? [[String:Any]] else{return}
            for display in displays {
                if let active=display["Current Space"] as? [String:Any],let id=active["id64"] as? NSNumber {current.insert(id.uint64Value)}
                for space in display["Spaces"] as? [[String:Any]] ?? [] {
                    guard let id=space["id64"] as? NSNumber else{continue}
                    desktops.insert(id.uint64Value)
                    if space["type"] as? Int == 4 {
                        fullscreen.insert(id.uint64Value)
                        let ids=Self.tiles(space)
                        if !ids.isEmpty {owners[id.uint64Value]=ids}
                    }
                }
            }
        }
        func flags(_ id:CGWindowID)->(remote:Bool,full:Bool,tile:Bool)? {
            guard let connection,let query,!current.isEmpty,
                  let values=query(connection,15,[NSNumber(value:id)] as CFArray)?.takeRetainedValue() as? [NSNumber] else{return nil}
            let spaces=Set(values.map(\.uint64Value)).intersection(desktops)
            guard !spaces.isEmpty else{return nil}
            let fullSpaces=spaces.intersection(fullscreen)
            let tiled=fullSpaces.contains { owners[$0]?.contains(id)==true }
            let auxiliary=fullSpaces==spaces && fullSpaces.allSatisfy { owners[$0] != nil } && !tiled
            return (spaces.isDisjoint(with:current),!fullSpaces.isEmpty,!auxiliary)
        }
    }

    static func catalog(pids:Set<pid_t>, shared:[SCWindow], otherSpaces:Bool)->[pid_t:[SpaceWindow]] {
        var result=[pid_t:[SpaceWindow]]()
        let membership=Membership()
        let rows=CGWindowListCopyWindowInfo([.optionAll,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] ?? []
        var seen=Set<CGWindowID>()
        for row in rows {
            guard let pid=row[kCGWindowOwnerPID as String] as? pid_t,pids.contains(pid),
                  row[kCGWindowLayer as String] as? Int == 0,
                  let id=row[kCGWindowNumber as String] as? CGWindowID,
                  let bounds=row[kCGWindowBounds as String] as? [String:Any],
                  let frame=CGRect(dictionaryRepresentation:bounds as CFDictionary),
                  frame.width>90,frame.height>60 else{continue}
            let visible=row[kCGWindowIsOnscreen as String] as? Bool == true
            let flags=membership.flags(id)
            let title=row[kCGWindowName as String] as? String ?? ""
            let window=SpaceWindow(id:id,frame:frame,title:title,visible:visible,remote:flags?.remote ?? (!visible && !title.isEmpty),full:flags?.full ?? false,isTile:flags?.tile)
            result[pid,default:[]].append(window)
            seen.insert(id)
        }
        for w in shared where w.windowLayer==0 && !seen.contains(w.windowID) {
            guard let pid=w.owningApplication?.processID,pids.contains(pid) else{continue}
            let flags=membership.flags(w.windowID)
            let item=SpaceWindow(id:w.windowID,frame:w.frame,title:w.title ?? "",visible:w.isOnScreen,remote:flags?.remote ?? !w.isOnScreen,full:flags?.full ?? false,isTile:flags?.tile)
            if item.usable {result[pid,default:[]].append(item)}
        }
        // Drop auxiliary surfaces before AX matching so a same-sized helper
        // cannot consume the actual full-screen document's identity.
        return result.mapValues { $0.filter { $0.isTile != false } }
    }

    /// Match against the combined list once, consuming each window at most once.
    static func match(in pool:[SpaceWindow],title:String,frame:CGRect)->Int? {
        if let exact=pool.firstIndex(where:{$0.frame==frame && $0.title==title}) {return exact}
        if !title.isEmpty,let named=pool.firstIndex(where:{$0.title==title}) {return named}
        if let index=pool.firstIndex(where:{$0.frame==frame && ($0.title.isEmpty || title.isEmpty)}) {return index}
        let matches=pool.indices.filter{pool[$0].frame==frame && pool[$0].full}
        return matches.count==1 ? matches.first:nil
    }
}
