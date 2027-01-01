import AppKit
import SwiftUI

// Pick a colorful region rather than averaging complementary colors into gray.
enum Palette {
    static func accent(_ image:NSImage) -> Color {
        guard let cg = image.cgImage(forProposedRect:nil,context:nil,hints:nil),
              let ctx = CGContext(data:nil,width:16,height:16,bitsPerComponent:8,bytesPerRow:64,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue),
              let pixels = ctx.data?.assumingMemoryBound(to:UInt8.self) else { return mint }
        ctx.interpolationQuality = .high
        ctx.draw(cg,in:CGRect(x:0,y:0,width:16,height:16))
        var bins = [CGFloat](repeating:0,count:12)
        var hues = bins, saturations = bins
        for i in stride(from:0,to:1024,by:4) {
            let c = NSColor(deviceRed:CGFloat(pixels[i])/255,green:CGFloat(pixels[i+1])/255,blue:CGFloat(pixels[i+2])/255,alpha:1)
            let h = c.hueComponent, s = c.saturationComponent, b = c.brightnessComponent
            let k = min(11,Int(h*12))
            let weight = s*s*b
            bins[k] += weight
            hues[k] += h*weight
            saturations[k] += s*weight
        }
        guard let k = bins.indices.max(by:{bins[$0]<bins[$1]}),bins[k] > 0.45 else { return Color(white:0.89) }
        return Color(hue:Double(hues[k]/bins[k]),saturation:Double(min(0.62,max(0.28,saturations[k]/bins[k]*0.7))),brightness:1)
    }
    static func musicCover() -> Data? {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath:"/usr/bin/osascript")
        process.arguments = ["-e","if application \"Music\" is running then tell application \"Music\" to get raw data of artwork 1 of current track"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let bytes = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard bytes.starts(with:"«data ".utf8),bytes.count > 20 else { return nil }
        var result = Data()
        var first:UInt8?
        for ch in bytes.dropFirst("«data ".utf8.count+4) {
            let n:UInt8
            switch ch {
            case 48...57: n = ch-48
            case 65...70: n = ch-55
            case 97...102: n = ch-87
            default: return result
            }
            if let high = first { result.append(high*16+n); first = nil } else { first = n }
        }
        return result
    }
}
