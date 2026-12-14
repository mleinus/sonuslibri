// Cuts the rounded tile out of the person's icon picture and lays it on the macOS icon grid
// (824 px artwork centred on a 1024 px canvas) with transparent corners.
// Usage: swift tools/make-icon.swift <picture> <out.png>
import AppKit

let args = CommandLine.arguments
guard args.count == 3, let source = NSImage(contentsOfFile: args[1]),
      let image = source.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    FileHandle.standardError.write(Data("usage: make-icon.swift <picture> <out.png>\n".utf8))
    exit(1)
}
// The picture's inner rounded tile, in pixels from its top-left corner.
guard let tile = image.cropping(to: CGRect(x: 313, y: 313, width: 1411, height: 1411)) else { exit(1) }
let side = 1024
let content: CGFloat = 824
let margin = (CGFloat(side) - content) / 2
guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }
let frame = CGRect(x: margin, y: margin, width: content, height: content)
let radius = content * 296 / 1411
ctx.addPath(CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil))
ctx.clip()
ctx.interpolationQuality = .high
ctx.draw(tile, in: frame)
guard let cg = ctx.makeImage(),
      let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { exit(1) }
do {
    try png.write(to: URL(fileURLWithPath: args[2]))
} catch {
    FileHandle.standardError.write(Data("could not write \(args[2]): \(error.localizedDescription)\n".utf8))
    exit(1)
}
