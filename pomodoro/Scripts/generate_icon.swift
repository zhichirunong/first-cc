import AppKit
import Foundation

// 用 AppKit 绘制 1024×1024 的应用图标：番茄色圆角底板 + 时钟 + 绿叶。
// 用法：swift Scripts/generate_icon.swift <输出 png 路径>

let arguments = CommandLine.arguments
guard arguments.count > 1 else {
    fputs("用法: swift generate_icon.swift <output.png>\n", stderr)
    exit(1)
}
let outputURL = URL(fileURLWithPath: arguments[1])
let canvas: CGFloat = 1024

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

guard let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(canvas),
    pixelsHigh: Int(canvas),
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else {
    fatalError("无法创建位图")
}
bitmap.size = NSSize(width: canvas, height: canvas)

guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
    fatalError("无法创建绘图上下文")
}
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context
context.imageInterpolation = .high
context.shouldAntialias = true

// MARK: - 圆角底板

let backgroundRect = NSRect(x: 100, y: 100, width: 824, height: 824)
let backgroundPath = NSBezierPath(roundedRect: backgroundRect, xRadius: 188, yRadius: 188)

NSGraphicsContext.saveGraphicsState()
let dropShadow = NSShadow()
dropShadow.shadowColor = NSColor.black.withAlphaComponent(0.30)
dropShadow.shadowBlurRadius = 46
dropShadow.shadowOffset = NSSize(width: 0, height: -20)
dropShadow.set()
rgb(0xD6373A).setFill()
backgroundPath.fill()
NSGraphicsContext.restoreGraphicsState()

NSGraphicsContext.saveGraphicsState()
backgroundPath.addClip()
if let gradient = NSGradient(colors: [rgb(0xFF9C70), rgb(0xF25E48), rgb(0xD6373A)]) {
    gradient.draw(in: backgroundPath, angle: -62)
}
if let sheen = NSGradient(colors: [NSColor.white.withAlphaComponent(0.24), NSColor.white.withAlphaComponent(0)]) {
    sheen.draw(
        in: NSBezierPath(ovalIn: NSRect(x: 20, y: 400, width: 800, height: 720)),
        relativeCenterPosition: NSPoint(x: 0.2, y: 0.4)
    )
}
NSGraphicsContext.restoreGraphicsState()

let borderPath = NSBezierPath(
    roundedRect: backgroundRect.insetBy(dx: 4, dy: 4),
    xRadius: 184,
    yRadius: 184
)
borderPath.lineWidth = 6
NSColor.white.withAlphaComponent(0.16).setStroke()
borderPath.stroke()

// MARK: - 钟面

let center = NSPoint(x: 512, y: 492)
let faceRadius: CGFloat = 262
let facePath = NSBezierPath(ovalIn: NSRect(
    x: center.x - faceRadius,
    y: center.y - faceRadius,
    width: faceRadius * 2,
    height: faceRadius * 2
))

NSGraphicsContext.saveGraphicsState()
let faceShadow = NSShadow()
faceShadow.shadowColor = NSColor.black.withAlphaComponent(0.26)
faceShadow.shadowBlurRadius = 34
faceShadow.shadowOffset = NSSize(width: 0, height: -14)
faceShadow.set()
rgb(0xFFF8F3).setFill()
facePath.fill()
NSGraphicsContext.restoreGraphicsState()

NSGraphicsContext.saveGraphicsState()
facePath.addClip()
if let faceGradient = NSGradient(colors: [rgb(0xFFFFFF), rgb(0xFFEFE6)]) {
    faceGradient.draw(in: facePath, angle: -90)
}
NSGraphicsContext.restoreGraphicsState()

// 进度环底轨
let ringRadius: CGFloat = 190
let trackPath = NSBezierPath()
trackPath.appendArc(withCenter: center, radius: ringRadius, startAngle: 0, endAngle: 360)
trackPath.lineWidth = 56
rgb(0xFFDCD3).setStroke()
trackPath.stroke()

// 进度弧：从 12 点方向顺时针走 72%
let progress: CGFloat = 0.72
let arcPath = NSBezierPath()
arcPath.appendArc(
    withCenter: center,
    radius: ringRadius,
    startAngle: 90,
    endAngle: 90 - 360 * progress,
    clockwise: true
)
arcPath.lineWidth = 56
arcPath.lineCapStyle = .round
rgb(0xEE5343).setStroke()
arcPath.stroke()

// 圆心
let dotRadius: CGFloat = 24
let dotPath = NSBezierPath(ovalIn: NSRect(
    x: center.x - dotRadius,
    y: center.y - dotRadius,
    width: dotRadius * 2,
    height: dotRadius * 2
))
rgb(0xE2433A).setFill()
dotPath.fill()

// MARK: - 番茄绿叶

func drawLeaf(center leafCenter: NSPoint, rotation: CGFloat) {
    let width: CGFloat = 172
    let height: CGFloat = 80
    let path = NSBezierPath(ovalIn: NSRect(x: -width / 2, y: -height / 2, width: width, height: height))
    var transform = AffineTransform.identity
    transform.translate(x: leafCenter.x, y: leafCenter.y)
    transform.rotate(byDegrees: rotation)
    path.transform(using: transform)

    NSGraphicsContext.saveGraphicsState()
    let leafShadow = NSShadow()
    leafShadow.shadowColor = NSColor.black.withAlphaComponent(0.22)
    leafShadow.shadowBlurRadius = 16
    leafShadow.shadowOffset = NSSize(width: 0, height: -8)
    leafShadow.set()
    rgb(0x2FA55C).setFill()
    path.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.saveGraphicsState()
    path.addClip()
    if let leafGradient = NSGradient(colors: [rgb(0x63DD83), rgb(0x239B54)]) {
        leafGradient.draw(in: path, angle: -70)
    }
    // 叶脉
    let vein = NSBezierPath()
    vein.move(to: CGPoint(x: -width * 0.34, y: 4))
    vein.line(to: CGPoint(x: width * 0.36, y: 4))
    vein.lineWidth = 6
    vein.lineCapStyle = .round
    rgb(0x1C8146, 0.45).setStroke()
    vein.stroke()
    NSGraphicsContext.restoreGraphicsState()
}

// 果柄
let stemPath = NSBezierPath()
stemPath.move(to: NSPoint(x: 512, y: 746))
stemPath.curve(
    to: NSPoint(x: 512, y: 842),
    controlPoint1: NSPoint(x: 500, y: 786),
    controlPoint2: NSPoint(x: 524, y: 812)
)
stemPath.lineWidth = 24
stemPath.lineCapStyle = .round
rgb(0x228C4E).setStroke()
stemPath.stroke()

drawLeaf(center: NSPoint(x: 444, y: 794), rotation: -27)
drawLeaf(center: NSPoint(x: 580, y: 794), rotation: 27)

NSGraphicsContext.restoreGraphicsState()

guard let png = bitmap.representation(using: .png, properties: [:]) else {
    fatalError("无法编码 PNG")
}
try png.write(to: outputURL)
print("已生成 \(outputURL.path)")
