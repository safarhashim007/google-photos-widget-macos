import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// The native app icon, drawn at each macOS scale.
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let dim = size * scale
        let space = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(data: nil, width: dim, height: dim, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.scaleBy(x: CGFloat(dim)/1024, y: CGFloat(dim)/1024)
        func rgb(_ hex: Int) -> CGColor {
            CGColor(red: CGFloat(hex >> 16)/255, green: CGFloat((hex >> 8) & 255)/255, blue: CGFloat(hex & 255)/255, alpha: 1)
        }
        func box(_ inset: CGFloat, _ radius: CGFloat) -> CGPath {
            CGPath(roundedRect: CGRect(x: inset, y: inset, width: 1024-2*inset, height: 1024-2*inset),
                   cornerWidth: radius, cornerHeight: radius, transform: nil)
        }
        func gradient(_ colors: [Int]) {
            ctx.drawLinearGradient(CGGradient(colorsSpace: space, colors: colors.map(rgb) as CFArray, locations: nil)!,
                                   start: CGPoint(x: 320,y: 860), end: CGPoint(x: 625,y: 130), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 28, color: CGColor(gray: 0, alpha: 0.28))
        ctx.addPath(box(92, 194)); ctx.setFillColor(rgb(0xffffff)); ctx.fillPath()
        ctx.restoreGState()
        ctx.addPath(box(92,194)); ctx.clip()
        gradient([0x102d48, 0x186669, 0x6ec6a5])
        ctx.translateBy(x: 512, y: 512)
        ctx.rotate(by: 0.14)
        ctx.translateBy(x: -512, y: -512)
        ctx.addPath(box(233, 95)); ctx.setFillColor(rgb(0xfff7de)); ctx.fillPath()
        ctx.addPath(box(271, 66)); ctx.clip()
        gradient([0x2e7797, 0x9ccdb8, 0xffe599])
        ctx.setFillColor(rgb(0xffdb83)); ctx.fillEllipse(in: CGRect(x: 539, y: 509, width: 164, height: 164))
        for (x, y, c) in [(370,530,0x237c79),(658,467,0x14405c)] {
            ctx.move(to: CGPoint(x: x-390,y: y-390))
            ctx.addLine(to: CGPoint(x: x-30,y: y-30))
            ctx.addQuadCurve(to: CGPoint(x: x+30,y: y-30), control: CGPoint(x: x,y: y))
            ctx.addLine(to: CGPoint(x: x+390,y: y-390))
            ctx.closePath(); ctx.setFillColor(rgb(c)); ctx.fillPath()
        }
        let name = "build/Dayframe.iconset/icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        let output = CGImageDestinationCreateWithURL(URL(fileURLWithPath: name) as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(output, ctx.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(output))
    }
}

func record(_ key: String, _ data: Data) -> Data {
    var length = UInt32(8 + data.count).bigEndian
    return Data(key.utf8) + withUnsafeBytes(of: &length) { Data($0) } + data
}
var icons = Data()
for (key, size) in [("icp4",16), ("icp5",32), ("icp6",64), ("ic07",128), ("ic08",256), ("ic09",512), ("ic10",1024)] {
    let file = size == 64 || size == 1024 ? "icon_\(size/2)x\(size/2)@2x" : "icon_\(size)x\(size)"
    let data = try Data(contentsOf: URL(fileURLWithPath: "build/Dayframe.iconset/\(file).png"))
    icons.append(record(key, data))
}
try record("icns", icons).write(to: URL(fileURLWithPath: "build/Dayframe.icns"))
