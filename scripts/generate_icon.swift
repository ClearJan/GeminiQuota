import Cocoa
import CoreGraphics

// Renders a crisp vector-based macOS Squircle App Icon directly into a native .icns file
let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Assets/AppIcon.icns"

func renderIcon(pixelSize: Int, to url: URL) throws {
    let size = CGFloat(pixelSize)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        fatalError("Failed to create CGContext")
    }

    ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))
    let scale = size / 1024.0
    ctx.scaleBy(x: scale, y: scale)

    let pad: CGFloat = 86
    let iconRect = CGRect(x: pad, y: pad, width: 1024 - pad * 2, height: 1024 - pad * 2)
    let radius: CGFloat = 198
    let squircle = CGPath(roundedRect: iconRect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Outer shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -18 * scale), blur: 42 * scale, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.45))
    ctx.addPath(squircle)
    ctx.setFillColor(CGColor(red: 0.09, green: 0.10, blue: 0.13, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Gradient dark slate body
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    let bgColors = [
        CGColor(red: 0.14, green: 0.16, blue: 0.22, alpha: 1.0),
        CGColor(red: 0.08, green: 0.09, blue: 0.12, alpha: 1.0)
    ] as CFArray
    if let bgGrad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(bgGrad, start: CGPoint(x: 512, y: iconRect.maxY), end: CGPoint(x: 512, y: iconRect.minY), options: [])
    }

    let glowColors = [
        CGColor(red: 0.294, green: 0.545, blue: 0.961, alpha: 0.34),
        CGColor(red: 0.294, green: 0.545, blue: 0.961, alpha: 0.0)
    ] as CFArray
    if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
        ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 512, y: 512), startRadius: 20, endCenter: CGPoint(x: 512, y: 512), endRadius: 380, options: [])
    }

    ctx.addPath(squircle)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.18))
    ctx.setLineWidth(8)
    ctx.strokePath()
    ctx.restoreGState()

    // Quota ring track + glowing blue arc
    let center = CGPoint(x: 512, y: 512)
    let ringRadius: CGFloat = 258
    let ringWidth: CGFloat = 62

    ctx.saveGState()
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.13))
    ctx.setLineWidth(ringWidth)
    ctx.addArc(center: center, radius: ringRadius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    ctx.strokePath()

    ctx.setShadow(offset: .zero, blur: 28 * scale, color: CGColor(red: 0.294, green: 0.545, blue: 0.961, alpha: 0.65))
    ctx.setStrokeColor(CGColor(red: 0.31, green: 0.56, blue: 0.98, alpha: 1.0))
    ctx.setLineWidth(ringWidth)
    ctx.setLineCap(.round)
    let startAngle = CGFloat.pi / 2
    let endAngle = startAngle - CGFloat.pi * 2 * 0.82
    ctx.addArc(center: center, radius: ringRadius, startAngle: startAngle, endAngle: endAngle, clockwise: true)
    ctx.strokePath()
    ctx.restoreGState()

    // Center Gemini 4-point sparkle
    let starR: CGFloat = 136
    let inner: CGFloat = 24
    let star = CGMutablePath()
    star.move(to: CGPoint(x: center.x, y: center.y + starR))
    star.addQuadCurve(to: CGPoint(x: center.x + starR, y: center.y), control: CGPoint(x: center.x + inner, y: center.y + inner))
    star.addQuadCurve(to: CGPoint(x: center.x, y: center.y - starR), control: CGPoint(x: center.x + inner, y: center.y - inner))
    star.addQuadCurve(to: CGPoint(x: center.x - starR, y: center.y), control: CGPoint(x: center.x - inner, y: center.y - inner))
    star.addQuadCurve(to: CGPoint(x: center.x, y: center.y + starR), control: CGPoint(x: center.x - inner, y: center.y + inner))
    star.closeSubpath()

    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 20 * scale, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.55))
    ctx.addPath(star)
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    guard let cgImage = ctx.makeImage() else { fatalError("Failed to render image") }
    let rep = NSBitmapImageRep(cgImage: cgImage)
    rep.size = NSSize(width: pixelSize, height: pixelSize)
    guard let pngData = rep.representation(using: .png, properties: [:]) else { fatalError("Failed to encode PNG") }
    try pngData.write(to: url)
}

let icnsSpecs: [(String, Int)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("icp6", 64),
    ("ic07", 128),
    ("ic08", 256),
    ("ic09", 512),
    ("ic10", 1024)
]

func renderIconData(pixelSize: Int) throws -> Data {
    let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("gq_\(pixelSize).png")
    try renderIcon(pixelSize: pixelSize, to: tmp)
    let data = try Data(contentsOf: tmp)
    try? FileManager.default.removeItem(at: tmp)
    return data
}

func appendUInt32BE(_ value: UInt32, to data: inout Data) {
    var be = value.bigEndian
    withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
}

var body = Data()
for (ostype, px) in icnsSpecs {
    let png = try renderIconData(pixelSize: px)
    body.append(contentsOf: ostype.utf8)
    appendUInt32BE(UInt32(8 + png.count), to: &body)
    body.append(png)
}

var icns = Data()
icns.append(contentsOf: "icns".utf8)
appendUInt32BE(UInt32(8 + body.count), to: &icns)
icns.append(body)

let outURL = URL(fileURLWithPath: outDir)
try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
try icns.write(to: outURL)
print("Generated native AppIcon.icns (\(icns.count) bytes) at \(outDir)")
