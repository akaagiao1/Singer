#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate_icon.swift <output_icns_path>\n", stderr)
    exit(1)
}

let outputICNS = URL(fileURLWithPath: CommandLine.arguments[1])
let tempIconset = FileManager.default.temporaryDirectory.appendingPathComponent("Singer_\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: tempIconset, withIntermediateDirectories: true)

func renderIcon(size: Int) -> Data? {
    let s = CGFloat(size)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    let inset = s * 0.08
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = rect.width * 0.225
    let path = CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()

    let colors = [
        CGColor(red: 0.06, green: 0.13, blue: 0.30, alpha: 1.0),
        CGColor(red: 0.09, green: 0.37, blue: 0.78, alpha: 1.0),
        CGColor(red: 0.18, green: 0.74, blue: 0.88, alpha: 1.0)
    ] as CFArray
    let locations: [CGFloat] = [0.0, 0.52, 1.0]
    if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: locations) {
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: rect.minX, y: rect.minY),
            end: CGPoint(x: rect.maxX, y: rect.maxY),
            options: []
        )
    }

    // Subtle top gloss
    let glossRect = CGRect(x: rect.minX, y: rect.midY, width: rect.width, height: rect.height * 0.5)
    let glossColors = [
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.0),
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.16)
    ] as CFArray
    if let gloss = CGGradient(colorsSpace: colorSpace, colors: glossColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            gloss,
            start: CGPoint(x: glossRect.midX, y: glossRect.minY),
            end: CGPoint(x: glossRect.midX, y: glossRect.maxY),
            options: []
        )
    }
    ctx.restoreGState()

    // Crisp outer border
    ctx.saveGState()
    ctx.addPath(path)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.28))
    ctx.setLineWidth(max(1.0, s * 0.015))
    ctx.strokePath()
    ctx.restoreGState()

    // Stylized Surge-like lightning/wave mark in center
    ctx.saveGState()
    let cx = s * 0.5
    let cy = s * 0.5
    let r = rect.width * 0.29

    let bolt = CGMutablePath()
    bolt.move(to: CGPoint(x: cx + r * 0.16, y: cy + r * 0.92))
    bolt.addLine(to: CGPoint(x: cx - r * 0.62, y: cy + r * 0.02))
    bolt.addLine(to: CGPoint(x: cx - r * 0.06, y: cy + r * 0.02))
    bolt.addLine(to: CGPoint(x: cx - r * 0.22, y: cy - r * 0.92))
    bolt.addLine(to: CGPoint(x: cx + r * 0.62, y: cy - r * 0.02))
    bolt.addLine(to: CGPoint(x: cx + r * 0.06, y: cy - r * 0.02))
    bolt.closeSubpath()

    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.02), blur: s * 0.04, color: CGColor(red: 0, green: 0.08, blue: 0.22, alpha: 0.45))
    ctx.addPath(bolt)
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.96))
    ctx.fillPath()
    ctx.restoreGState()

    guard let image = ctx.makeImage() else { return nil }
    let rep = NSBitmapImageRep(cgImage: image)
    return rep.representation(using: .png, properties: [:])
}

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (filename, px) in specs {
    if let data = renderIcon(size: px) {
        try data.write(to: tempIconset.appendingPathComponent(filename))
    }
}

try FileManager.default.createDirectory(at: outputICNS.deletingLastPathComponent(), withIntermediateDirectories: true)

let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", tempIconset.path, "-o", outputICNS.path]
try process.run()
process.waitUntilExit()

try? FileManager.default.removeItem(at: tempIconset)
if process.terminationStatus != 0 {
    fputs("iconutil failed with status \(process.terminationStatus)\n", stderr)
    exit(process.terminationStatus)
}
print("Generated icon at \(outputICNS.path)")
