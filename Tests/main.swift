import Cocoa

let state = StateModel()
state.limit = 800
for size in 0...2 {
    state.size = size
    state.shots = []
    precondition(state.total == 0)
    for count in 1...20 {
        let old = state.width
        let frame = CGRect(x:0,y:0,width:count.isMultiple(of:2) ? 900:1600,height:1000)
        state.shots.append(Shot(id:UInt32(count),image:nil,offscreen:true,frame:frame,title:"Sample",fullscreen:true))
        precondition(state.width > old || state.width == state.limit+20)
        precondition(state.width <= state.limit+20)
        if count == 2 {precondition(state.tile(state.shots[0]) > state.tile(state.shots[1]))}
    }
}
print("Dock sizing checks passed")
