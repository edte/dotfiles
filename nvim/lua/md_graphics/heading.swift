// Render TEXT with a horizontal gradient to a PNG on stdout, padded to whole terminal cells.
// usage: heading TEXT FONT LINE_PX MAX_W CELL_W CELL_H HEX1 HEX2 [HEX...]
// build: see lua/md_graphics/kitty.lua
import CoreGraphics
import CoreText
import Foundation
import ImageIO

let a = CommandLine.arguments
let n = a[3...6].map { CGFloat(Double($0)!) }
let (linePx, maxW, cellW, cellH) = (n[0], n[1], n[2], n[3])

func layout(_ size: CGFloat) -> (CTLine, CGFloat, CGFloat, CGFloat) {
    let font = CTFontCreateWithName(a[2] as CFString, size, nil)
    let str = CFAttributedStringCreate(nil, a[1] as CFString, [kCTFontAttributeName: font] as CFDictionary)!
    let line = CTLineCreateWithAttributedString(str)
    var asc: CGFloat = 0, desc: CGFloat = 0
    let w = CGFloat(CTLineGetTypographicBounds(line, &asc, &desc, nil))
    return (line, w, asc, desc)
}

// size the font so ascent + descent fills LINE_PX, then shrink to fit MAX_W
var size: CGFloat = 100
var (line, w, asc, desc) = layout(size)
size *= linePx / (asc + desc)
(line, w, asc, desc) = layout(size)
if w > maxW { (line, w, asc, desc) = layout(size * (maxW - 1) / w) }

let width = Int(ceil(w / cellW) * cellW), height = Int(ceil(linePx / cellH) * cellH)
let rgb = CGColorSpaceCreateDeviceRGB()
let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: rgb,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.textPosition = CGPoint(x: 0, y: (CGFloat(height) - asc - desc) / 2 + desc)
CTLineDraw(line, ctx)
ctx.setBlendMode(.sourceIn) // keep glyph alpha, take gradient color (.clip text mode gave an empty image)
let colors = a[7...].map { hex -> CGColor in
    let v = UInt32(hex.dropFirst(), radix: 16)!
    return CGColor(colorSpace: rgb, components: [CGFloat(v >> 16 & 255) / 255, CGFloat(v >> 8 & 255) / 255,
                                                 CGFloat(v & 255) / 255, 1])!
}
let grad = CGGradient(colorsSpace: rgb, colors: colors as CFArray, locations: nil)!
ctx.drawLinearGradient(grad, start: .zero, end: CGPoint(x: w, y: 0), options: [])
let data = CFDataCreateMutable(nil, 0)!
let dest = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)!
CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
CGImageDestinationFinalize(dest)
FileHandle.standardOutput.write(data as Data)
