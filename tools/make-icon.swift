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
/// "Rush hour" mark: four rounded orange bars like the in-app wait chart, peaking at "now"
/// (cream dot above the tallest bar). Drawn in a 100-unit box scaled to `s`, inset by `inset`.
func drawMark(_ ctx: CGContext, _ s: CGFloat, inset: CGFloat = 0) {
    let k = (s - 2 * inset) / 100
    func R(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
        CGRect(x: inset + (x + 2.5) * k, y: inset + y * k, width: w * k, height: h * k)
    }
    let bars: [(CGFloat, CGFloat)] = [(20, 22), (35, 40), (50, 54), (65, 34)]
    ctx.setFillColor(rgb(0xE5751F))
    for (x, h) in bars {
        let r = R(x, 20, 10, h)
        ctx.addPath(CGPath(roundedRect: r, cornerWidth: r.width / 2, cornerHeight: r.width / 2, transform: nil))
    }
    ctx.fillPath()
    ctx.setFillColor(rgb(0xFBF6EE))
    ctx.fillEllipse(in: R(50, 79, 10, 10))
}
let a = CommandLine.arguments
let S = 1024
let c = context(S, opaque: true)
let grad = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [rgb(0x861F41), rgb(0x5A1330)] as CFArray, locations: [0, 1])!
c.drawLinearGradient(grad, start: CGPoint(x: 0, y: CGFloat(S)), end: CGPoint(x: CGFloat(S), y: 0), options: [])
drawMark(c, CGFloat(S))
save(c, a[1])
let l = context(384, opaque: false)
drawMark(l, 384, inset: 48)
save(l, a[2])
