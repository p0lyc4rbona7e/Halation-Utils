import CoreAudio
import AppKit

// The tap reports amplitudes only. No audio buffers leave the callback.
final class Meter: ObservableObject {
    static let shared = Meter()
    @Published var values:[Double] = []
    @Published var message = ""
    private var device = AudioObjectID(0)
    private var tap = AudioObjectID(0)
    private var proc:AudioDeviceIOProcID?
    private var sequence = 0
    private let queue = DispatchQueue(label:"com.kayla.dynamicnotch.meter",qos:.userInitiated)
    func stop() {
        sequence += 1
        if let proc {
            AudioDeviceStop(device,proc)
            AudioDeviceDestroyIOProcID(device,proc)
        }
        if device != 0 { AudioHardwareDestroyAggregateDevice(device) }
        if #available(macOS 14.2,*),tap != 0 { AudioHardwareDestroyProcessTap(tap) }
        device = 0; proc = nil; tap = 0
        values = []
        message = ""
    }
    func configure() {
        let prefs = UserDefaults.standard
        if prefs.bool(forKey:"audioMeter") || prefs.bool(forKey:"artPulse") {
            start()
        } else { stop() }
    }
    func start() {
        guard tap == 0 else { return }
        guard #available(macOS 14.2,*) else { message = "Requires macOS 14.2 or later."; return }
        let desc = CATapDescription(monoGlobalTapButExcludeProcesses:[])
        desc.name = "Dynamic Notch Levels"
        desc.isPrivate = true
        desc.muteBehavior = .unmuted
        guard AudioHardwareCreateProcessTap(desc,&tap) == noErr else { fail(); return }
        let config:[String:Any] = [
            kAudioAggregateDeviceNameKey:"Dynamic Notch Meter",
            kAudioAggregateDeviceUIDKey:UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey:true,
            kAudioAggregateDeviceTapAutoStartKey:true,
            kAudioAggregateDeviceTapListKey:[[kAudioSubTapUIDKey:desc.uuid.uuidString,kAudioSubTapDriftCompensationKey:true]]
        ]
        guard AudioHardwareCreateAggregateDevice(config as CFDictionary,&device) == noErr else { fail(); return }
        let generation = sequence
        let analyzer = Analyzer()
        let result = AudioDeviceCreateIOProcIDWithBlock(&proc,device,queue) { [weak self] _,input,_,_,_ in
            let buffer = input.pointee.mBuffers
            guard let ptr = buffer.mData?.assumingMemoryBound(to:Float.self),
                  let bars = analyzer.measure(ptr,Int(buffer.mDataByteSize)/4) else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self,self.sequence == generation else { return }
                self.values = bars
            }
        }
        guard result == noErr, AudioDeviceStart(device,proc) == noErr else { fail(); return }
        message = "Measuring Mac audio locally. No audio is saved."
    }
    private func fail() {
        stop()
        message = "Audio unavailable. Check System Audio Recording access and toggle again."
    }
}
final class Analyzer {
    private var last = 0.0
    private var peak = 0.0
    private var history = [Double](repeating:0,count:4)
    func measure(_ samples:UnsafePointer<Float>,_ count:Int) -> [Double]? {
        guard count > 0 else { return nil }
        var sum = 0.0
        for i in 0..<count { let v = Double(samples[i]); sum += v*v }
        peak = max(peak,sqrt(sum/Double(count)))
        let now = ProcessInfo.processInfo.systemUptime
        guard now-last > 0.05 else { return nil }
        last = now
        history.removeFirst()
        history.append(min(1,sqrt(peak)*2.2))
        peak = 0
        return history
    }
}
