#!/usr/bin/env swift
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate-icon.swift <output_icns_path>\n", stderr)
    exit(1)
}

let outputICNSPath = CommandLine.arguments[1]

func renderIconPNG(size: Int) -> Data {
    let s = CGFloat(size)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)

    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: bitmapInfo.rawValue
    ) else {
        fatalError("Failed to create CGContext")
    }

    ctx.clear(CGRect(x: 0, y: 0, width: s, height: s))
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // macOS squircle inset (~10% margin)
    let margin = s * 0.095
    let cardRect = CGRect(x: margin, y: margin, width: s - margin * 2, height: s - margin * 2)
    let radius = cardRect.width * 0.225
    let cardPath = CGPath(roundedRect: cardRect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Soft ambient shadow
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.02),
        blur: s * 0.045,
        color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.28)
    )
    ctx.addPath(cardPath)
    ctx.setFillColor(CGColor(red: 0.14, green: 0.42, blue: 0.96, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    // Gradient background: sleek modern macOS cobalt-to-indigo
    ctx.saveGState()
    ctx.addPath(cardPath)
    ctx.clip()

    let bgColors = [
        CGColor(red: 0.22, green: 0.62, blue: 1.0, alpha: 1.0),
        CGColor(red: 0.11, green: 0.36, blue: 0.92, alpha: 1.0),
        CGColor(red: 0.16, green: 0.22, blue: 0.72, alpha: 1.0)
    ] as CFArray
    let bgGrad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 0.55, 1.0])!
    ctx.drawLinearGradient(
        bgGrad,
        start: CGPoint(x: cardRect.minX, y: cardRect.maxY),
        end: CGPoint(x: cardRect.maxX, y: cardRect.minY),
        options: []
    )

    // Inner glass multi-pane window tiles
    let pad = cardRect.width * 0.135
    let gap = cardRect.width * 0.055
    let innerX = cardRect.minX + pad
    let innerY = cardRect.minY + pad
    let innerW = cardRect.width - pad * 2
    let innerH = cardRect.height - pad * 2
    let tileRadius = cardRect.width * 0.075

    let leftW = (innerW - gap) * 0.48
    let rightW = innerW - gap - leftW
    let rightH = (innerH - gap) * 0.5

    let leftPane = CGRect(x: innerX, y: innerY, width: leftW, height: innerH)
    let topRightPane = CGRect(x: innerX + leftW + gap, y: innerY + rightH + gap, width: rightW, height: rightH)
    let bottomRightPane = CGRect(x: innerX + leftW + gap, y: innerY, width: rightW, height: rightH)

    func drawGlassTile(_ rect: CGRect, topAlpha: CGFloat, bottomAlpha: CGFloat) {
        let path = CGPath(roundedRect: rect, cornerWidth: tileRadius, cornerHeight: tileRadius, transform: nil)
        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -s * 0.01),
            blur: s * 0.025,
            color: CGColor(red: 0.03, green: 0.08, blue: 0.26, alpha: 0.25)
        )
        ctx.addPath(path)
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: topAlpha))
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        let tileColors = [
            CGColor(red: 1, green: 1, blue: 1, alpha: topAlpha),
            CGColor(red: 0.88, green: 0.94, blue: 1.0, alpha: bottomAlpha)
        ] as CFArray
        let grad = CGGradient(colorsSpace: colorSpace, colors: tileColors, locations: [0, 1])!
        ctx.drawLinearGradient(
            grad,
            start: CGPoint(x: rect.minX, y: rect.maxY),
            end: CGPoint(x: rect.maxX, y: rect.minY),
            options: []
        )
        ctx.restoreGState()

        ctx.addPath(path)
        ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.55))
        ctx.setLineWidth(max(1, s * 0.006))
        ctx.strokePath()
    }

    drawGlassTile(leftPane, topAlpha: 0.95, bottomAlpha: 0.86)
    drawGlassTile(topRightPane, topAlpha: 0.88, bottomAlpha: 0.74)
    drawGlassTile(bottomRightPane, topAlpha: 0.74, bottomAlpha: 0.58)

    // Subtle folder-line accents inside left pane
    let lineX = leftPane.minX + leftPane.width * 0.16
    let lineW = leftPane.width * 0.68
    let lineH = max(2, s * 0.018)
    for idx in 0..<4 {
        let y = leftPane.maxY - leftPane.height * (0.24 + CGFloat(idx) * 0.17)
        let widthFactor: CGFloat = idx == 0 ? 0.55 : (idx == 2 ? 0.82 : 0.95)
        let r = CGRect(x: lineX, y: y, width: lineW * widthFactor, height: lineH)
        let p = CGPath(roundedRect: r, cornerWidth: lineH / 2, cornerHeight: lineH / 2, transform: nil)
        ctx.addPath(p)
        ctx.setFillColor(
            idx == 0
                ? CGColor(red: 0.14, green: 0.45, blue: 0.96, alpha: 0.85)
                : CGColor(red: 0.14, green: 0.45, blue: 0.96, alpha: 0.25)
        )
        ctx.fillPath()
    }

    // Subtle top glossy rim on outer card
    ctx.addPath(cardPath)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.3))
    ctx.setLineWidth(max(1.5, s * 0.008))
    ctx.strokePath()

    ctx.restoreGState()

    guard let image = ctx.makeImage() else {
        fatalError("Failed to create CGImage")
    }

    let mutableData = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(
        mutableData as CFMutableData,
        UTType.png.identifier as CFString,
        1,
        nil
    ) else {
        fatalError("Failed to create PNG destination")
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else {
        fatalError("Failed to encode PNG")
    }
    return mutableData as Data
}

// Standard macOS ICNS PNG chunk types
let chunks: [(fourCC: String, size: Int)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("ic11", 32),
    ("icp6", 64),
    ("ic12", 64),
    ("ic07", 128),
    ("ic08", 256),
    ("ic13", 256),
    ("ic09", 512),
    ("ic14", 512),
    ("ic10", 1024)
]

var renderedCache: [Int: Data] = [:]
var body = Data()

for (fourCC, px) in chunks {
    let png = renderedCache[px] ?? {
        let data = renderIconPNG(size: px)
        renderedCache[px] = data
        return data
    }()

    guard let tagData = fourCC.data(using: .ascii), tagData.count == 4 else {
        fatalError("Invalid FourCC \(fourCC)")
    }
    var chunkLength = UInt32(8 + png.count).bigEndian
    body.append(tagData)
    withUnsafeBytes(of: &chunkLength) { body.append(contentsOf: $0) }
    body.append(png)
}

var icns = Data()
icns.append("icns".data(using: .ascii)!)
var totalLength = UInt32(8 + body.count).bigEndian
withUnsafeBytes(of: &totalLength) { icns.append(contentsOf: $0) }
icns.append(body)

let outURL = URL(fileURLWithPath: outputICNSPath)
try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
try icns.write(to: outURL)
print("Generated AppIcon.icns (\(icns.count) bytes) at \(outputICNSPath)")
