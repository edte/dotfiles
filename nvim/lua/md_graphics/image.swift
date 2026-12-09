// Decode any ImageIO format, fit it in MAX_W x MAX_H px (never upscale), round its corners by RADIUS px,
// pad to whole terminal cells, PNG on stdout.
// usage: image PATH MAX_W MAX_H CELL_W CELL_H RADIUS
// build: see lua/md_graphics/kitty.lua
import CoreGraphics
import Foundation
import ImageIO

let a = CommandLine.arguments
let n = a[2...6].map { Double($0)! }
let (maxW, maxH, cellW, cellH, radius) = (n[0], n[1], n[2], n[3], n[4])

guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: a[1]) as CFURL, nil),
      let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
      var w = props[kCGImagePropertyPixelWidth] as? Double,
      var h = props[kCGImagePropertyPixelHeight] as? Double
else {
    FileHandle.standardError.write("cannot decode \(a[1])\n".data(using: .utf8)!)
    exit(1)
}
if let o = props[kCGImagePropertyOrientation] as? Int, o >= 5 { swap(&w, &h) } // EXIF 5–8 rotate 90°

let scale = min(1, maxW / w, maxH / h)
let opts = [
    kCGImageSourceCreateThumbnailFromImageAlways: true,
    kCGImageSourceCreateThumbnailWithTransform: true, // apply EXIF orientation
    kCGImageSourceThumbnailMaxPixelSize: max(1, Int(max(w, h) * scale)),
] as CFDictionary
let img = CGImageSourceCreateThumbnailAtIndex(src, 0, opts)!

let width = Int(ceil(Double(img.width) / cellW) * cellW), height = Int(ceil(Double(img.height) / cellH) * cellH)
let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let rect = CGRect(x: 0, y: height - img.height, width: img.width, height: img.height) // top-left
let rad = min(radius, rect.width / 2, rect.height / 2) // CGPath traps when the radius exceeds half a side
ctx.addPath(CGPath(roundedRect: rect, cornerWidth: rad, cornerHeight: rad, transform: nil))
ctx.clip()
ctx.draw(img, in: rect)
let data = CFDataCreateMutable(nil, 0)!
let dest = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)!
CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
CGImageDestinationFinalize(dest)
FileHandle.standardOutput.write(data as Data)
