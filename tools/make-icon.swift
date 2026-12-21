// Usage: swift tools/make-icon.swift <icon.png> <launchmark.png>
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

func rgb(_ h: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((h >> 16) & 255) / 255, green: CGFloat((h >> 8) & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a)
}
func save(_ ctx: CGContext, _ path: String) {
    let img = ctx.makeImage()!
    let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(d, img, nil)
    CGImageDestinationFinalize(d)
}
func context(_ s: Int, opaque: Bool) -> CGContext {
    CGContext(data: nil, width: s, height: s, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
              bitmapInfo: (opaque ? CGImageAlphaInfo.noneSkipLast : CGImageAlphaInfo.premultipliedLast).rawValue)!
}
/// Draws "HQ" monogram + three queue bars, centered in a square of size s.
func drawMark(_ ctx: CGContext, _ s: CGFloat) {
    let orange = rgb(0xE5751F)
    let font = NSFont.systemFont(ofSize: s * 0.46, weight: .black)
    let para = NSMutableParagraphStyle(); para.alignment = .center
    let str = NSAttributedString(string: "HQ", attributes: [.font: font, .foregroundColor: NSColor(cgColor: orange)!, .kern: -s * 0.012, .paragraphStyle: para])
    let g = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    str.draw(in: CGRect(x: 0, y: s * 0.36, width: s, height: s * 0.5))
    NSGraphicsContext.restoreGraphicsState()
    // queue bars, decreasing width
    let widths: [CGFloat] = [0.46, 0.34, 0.22]
    let h = s * 0.045, gap = s * 0.035
    for (i, w) in widths.enumerated() {
        let r = CGRect(x: (s - w * s) / 2, y: s * 0.30 - CGFloat(i) * (h + gap), width: w * s, height: h)
        ctx.setFillColor(rgb(0xE5751F, 1 - CGFloat(i) * 0.25))
        ctx.addPath(CGPath(roundedRect: r, cornerWidth: h / 2, cornerHeight: h / 2, transform: nil)); ctx.fillPath()
    }
}
let a = CommandLine.arguments
let S = 1024
let c = context(S, opaque: true)
let grad = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [rgb(0x861F41), rgb(0x5A1330)] as CFArray, locations: [0, 1])!
c.drawLinearGradient(grad, start: CGPoint(x: 0, y: CGFloat(S)), end: CGPoint(x: CGFloat(S), y: 0), options: [])
drawMark(c, CGFloat(S))
save(c, a[1])
let l = context(384, opaque: false)
drawMark(l, 384)
save(l, a[2])
