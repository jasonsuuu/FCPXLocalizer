import AppKit
import Foundation

// 白底 + 黑色线条：中间是线条绘制的「地球」，代表语言与本地化。
let arguments = CommandLine.arguments
guard arguments.count > 1 else { fatalError("请提供 PNG 输出路径") }
let outputURL = URL(fileURLWithPath: arguments[1])
try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)

let canvas: CGFloat = 1024
let ink = NSColor(calibratedWhite: 0.10, alpha: 1)
/// macOS 应用图标规范：四周留白，避免在 Dock 里比别的图标大一圈。
let inset: CGFloat = 92

let image = NSImage(size: NSSize(width: canvas, height: canvas))
image.lockFocus()

// 圆角白底 + 轻微投影
let backgroundRect = NSRect(x: inset, y: inset, width: canvas - inset * 2, height: canvas - inset * 2)
let background = NSBezierPath(roundedRect: backgroundRect, xRadius: 186, yRadius: 186)

let shadow = NSShadow()
shadow.shadowColor = NSColor(calibratedWhite: 0, alpha: 0.16)
shadow.shadowBlurRadius = 26
shadow.shadowOffset = NSSize(width: 0, height: -12)
NSGraphicsContext.saveGraphicsState()
shadow.set()
NSColor.white.setFill()
background.fill()
NSGraphicsContext.restoreGraphicsState()

NSColor(calibratedWhite: 0, alpha: 0.05).setStroke()
background.lineWidth = 2
background.stroke()

// 地球：外圆 + 经线 + 赤道
let center = CGPoint(x: canvas / 2, y: canvas / 2)
let radius: CGFloat = 246
let lineWidth: CGFloat = 26

let globe = NSBezierPath(
    ovalIn: NSRect(
        x: center.x - radius,
        y: center.y - radius,
        width: radius * 2,
        height: radius * 2
    )
)
globe.lineWidth = lineWidth
ink.setStroke()
globe.stroke()

let meridian = NSBezierPath(
    ovalIn: NSRect(
        x: center.x - 82,
        y: center.y - radius,
        width: 164,
        height: radius * 2
    )
)
meridian.lineWidth = lineWidth - 4
meridian.stroke()

let equator = NSBezierPath()
equator.move(to: CGPoint(x: center.x - radius, y: center.y))
equator.line(to: CGPoint(x: center.x + radius, y: center.y))
equator.lineWidth = lineWidth - 4
equator.lineCapStyle = .round
equator.stroke()

image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let representation = NSBitmapImageRep(data: tiff),
      let data = representation.representation(using: .png, properties: [:]) else {
    fatalError("图标生成失败")
}
try data.write(to: outputURL)
