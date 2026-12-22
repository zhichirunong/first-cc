import AppKit
import Foundation

// 绘制 1024×1024 应用图标：夜空靛蓝圆角底板 + 弯月 + 星星。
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
rgb(0x3A32B8).setFill()
backgroundPath.fill()
NSGraphicsContext.restoreGraphicsState()

NSGraphicsContext.saveGraphicsState()
backgroundPath.addClip()
if let gradient = NSGradient(colors: [rgb(0x8F98FF), rgb(0x5B5FEF), rgb(0x3428A8)]) {
    gradient.draw(in: backgroundPath, angle: -62)
}
if let glow = NSGradient(colors: [rgb(0xFFFFFF, 0.22), rgb(0xFFFFFF, 0)]) {
    glow.draw(
        in: NSBezierPath(ovalIn: NSRect(x: 40, y: 500, width: 700, height: 560)),
        relativeCenterPosition: NSPoint(x: 0.5, y: 0.5)
    )
}
// 底部一团淡淡的紫色星云
if let nebula = NSGradient(colors: [rgb(0xB388FF, 0.35), rgb(0xB388FF, 0)]) {
    nebula.draw(
        in: NSBezierPath(ovalIn: NSRect(x: 420, y: 120, width: 560, height: 420)),
        relativeCenterPosition: NSPoint(x: 0.5, y: 0.5)
    )
}
NSGraphicsContext.restoreGraphicsState()

let borderPath = NSBezierPath(
    roundedRect: backgroundRect.insetBy(dx: 4, dy: 4),
    xRadius: 184,
    yRadius: 184
)
borderPath.lineWidth = 6
NSColor.white.withAlphaComponent(0.18).setStroke()
borderPath.stroke()

// MARK: - 弯月

let moonFull = NSBezierPath(ovalIn: NSRect(x: 250, y: 272, width: 460, height: 460))
let moonCut = NSBezierPath(ovalIn: NSRect(x: 352, y: 342, width: 416, height: 416))

let crescent = NSBezierPath()
crescent.append(moonFull)
crescent.append(moonCut)
crescent.windingRule = .evenOdd

NSGraphicsContext.saveGraphicsState()
let moonShadow = NSShadow()
moonShadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
moonShadow.shadowBlurRadius = 36
moonShadow.shadowOffset = NSSize(width: 0, height: -14)
moonShadow.set()
rgb(0xFFF2C9).setFill()
crescent.fill()
NSGraphicsContext.restoreGraphicsState()

NSGraphicsContext.saveGraphicsState()
crescent.addClip()
if let moonGradient = NSGradient(colors: [rgb(0xFFFBE8), rgb(0xFFE7A8)]) {
    moonGradient.draw(in: moonFull, angle: -60)
}
NSGraphicsContext.restoreGraphicsState()

// MARK: - 星星

func drawSparkle(center: NSPoint, radius: CGFloat, color: NSColor) {
    let path = NSBezierPath()
    let pinch: CGFloat = radius * 0.22
    path.move(to: NSPoint(x: center.x, y: center.y + radius))
    path.curve(
        to: NSPoint(x: center.x + radius, y: center.y),
        controlPoint1: NSPoint(x: center.x + pinch, y: center.y + pinch),
        controlPoint2: NSPoint(x: center.x + pinch, y: center.y + pinch)
    )
    path.curve(
        to: NSPoint(x: center.x, y: center.y - radius),
        controlPoint1: NSPoint(x: center.x + pinch, y: center.y - pinch),
        controlPoint2: NSPoint(x: center.x + pinch, y: center.y - pinch)
    )
    path.curve(
        to: NSPoint(x: center.x - radius, y: center.y),
        controlPoint1: NSPoint(x: center.x - pinch, y: center.y - pinch),
        controlPoint2: NSPoint(x: center.x - pinch, y: center.y - pinch)
    )
    path.curve(
        to: NSPoint(x: center.x, y: center.y + radius),
        controlPoint1: NSPoint(x: center.x - pinch, y: center.y + pinch),
        controlPoint2: NSPoint(x: center.x - pinch, y: center.y + pinch)
    )
    path.close()

    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = color.withAlphaComponent(0.55)
    shadow.shadowBlurRadius = 18
    shadow.shadowOffset = .zero
    shadow.set()
    color.setFill()
    path.fill()
    NSGraphicsContext.restoreGraphicsState()
}

drawSparkle(center: NSPoint(x: 712, y: 746), radius: 54, color: rgb(0xFFD86B))
drawSparkle(center: NSPoint(x: 792, y: 594), radius: 26, color: rgb(0xFFE7A8))
drawSparkle(center: NSPoint(x: 636, y: 836), radius: 18, color: rgb(0xFFFFFF, 0.9))
drawSparkle(center: NSPoint(x: 756, y: 340), radius: 16, color: rgb(0xFFFFFF, 0.75))

// 小圆点星星
for (x, y, r) in [(268.0, 760.0, 7.0), (330.0, 818.0, 5.0), (806.0, 470.0, 6.0), (704.0, 268.0, 5.0)] {
    let dot = NSBezierPath(ovalIn: NSRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
    rgb(0xFFFFFF, 0.7).setFill()
    dot.fill()
}

NSGraphicsContext.restoreGraphicsState()

guard let png = bitmap.representation(using: .png, properties: [:]) else {
    fatalError("无法编码 PNG")
}
try png.write(to: outputURL)
print("已生成 \(outputURL.path)")
