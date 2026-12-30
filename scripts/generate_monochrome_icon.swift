#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Generates an original, high-contrast monochrome (pure #000000 & #FFFFFF), zero-EXIF
// multi-resolution AppIcon.iconset for Tesselfold and compiles Resources/AppIcon.icns.

let fileManager = FileManager.default
let rootDir = URL(fileURLWithPath: fileManager.currentDirectoryPath)
let resourcesDir = rootDir.appendingPathComponent("Resources", isDirectory: true)
let iconsetDir = resourcesDir.appendingPathComponent("AppIcon.iconset", isDirectory: true)
let icnsOutput = resourcesDir.appendingPathComponent("AppIcon.icns")

try? fileManager.removeItem(at: iconsetDir)
try fileManager.createDirectory(at: iconsetDir, withIntermediateDirectories: true)

func renderIcon(size: Int) -> CGImage? {
    let s = CGFloat(size)
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue

    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: bitmapInfo
    ) else { return nil }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    let pureBlack = CGColor(red: 0, green: 0, blue: 0, alpha: 1)
    let pureWhite = CGColor(red: 1, green: 1, blue: 1, alpha: 1)

    // 1. Rounded macOS squircle-like monochrome background (#000000) with crisp white outer rim
    let inset = s * 0.06
    let bgRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = s * 0.21
    let bgPath = CGPath(roundedRect: bgRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
    ctx.setFillColor(pureBlack)
    ctx.addPath(bgPath)
    ctx.fillPath()

    ctx.setStrokeColor(pureWhite)
    ctx.setLineWidth(max(1.0, s * 0.018))
    ctx.addPath(bgPath)
    ctx.strokePath()

    // 2. Original Tesselfold Motif:
    //    Three tessellated folded document panes + asymmetric 4-node weighted graph bridge
    let paneLineWidth = max(1.0, s * 0.028)
    ctx.setStrokeColor(pureWhite)
    ctx.setLineWidth(paneLineWidth)

    // Top-left folded pane (solid white outline)
    let tlPane = CGRect(x: s * 0.18, y: s * 0.54, width: s * 0.28, height: s * 0.28)
    let tlPath = CGPath(roundedRect: tlPane, cornerWidth: s * 0.045, cornerHeight: s * 0.045, transform: nil)
    ctx.addPath(tlPath)
    ctx.strokePath()

    // Bottom-right folded pane (solid white outline)
    let brPane = CGRect(x: s * 0.54, y: s * 0.18, width: s * 0.28, height: s * 0.28)
    let brPath = CGPath(roundedRect: brPane, cornerWidth: s * 0.045, cornerHeight: s * 0.045, transform: nil)
    ctx.addPath(brPath)
    ctx.strokePath()

    // Top-right stepped fold corner (tessellated split accent)
    let trPane = CGRect(x: s * 0.54, y: s * 0.54, width: s * 0.28, height: s * 0.28)
    let trPath = CGPath(roundedRect: trPane, cornerWidth: s * 0.045, cornerHeight: s * 0.045, transform: nil)
    ctx.setLineDash(phase: 0, lengths: [max(2.0, s * 0.05), max(1.5, s * 0.035)])
    ctx.addPath(trPath)
    ctx.strokePath()

    // Bottom-left stepped fold corner (tessellated split accent)
    let blPane = CGRect(x: s * 0.18, y: s * 0.18, width: s * 0.28, height: s * 0.28)
    let blPath = CGPath(roundedRect: blPane, cornerWidth: s * 0.045, cornerHeight: s * 0.045, transform: nil)
    ctx.addPath(blPath)
    ctx.strokePath()
    ctx.setLineDash(phase: 0, lengths: [])

    // 3. Connected 4-node Knowledge Graph Constellation (varying edge lengths)
    let n1 = CGPoint(x: s * 0.32, y: s * 0.68) // center of top-left pane
    let n2 = CGPoint(x: s * 0.68, y: s * 0.68) // center of top-right pane
    let n3 = CGPoint(x: s * 0.32, y: s * 0.32) // center of bottom-left pane
    let n4 = CGPoint(x: s * 0.68, y: s * 0.32) // center of bottom-right pane
    let hub = CGPoint(x: s * 0.50, y: s * 0.50) // central bridge hub

    ctx.setStrokeColor(pureWhite)
    ctx.setLineWidth(max(1.0, s * 0.030))
    let edges: [(CGPoint, CGPoint)] = [
        (n1, hub), (hub, n4), (hub, n2), (hub, n3), (n1, n3)
    ]
    for (a, b) in edges {
        ctx.move(to: a)
        ctx.addLine(to: b)
        ctx.strokePath()
    }

    // Draw nodes (hub largest, primary panes solid white, secondary panes black-filled with white ring)
    func drawNode(center: CGPoint, radius: CGFloat, filledWhite: Bool) {
        let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        ctx.setFillColor(filledWhite ? pureWhite : pureBlack)
        ctx.fillEllipse(in: rect)
        ctx.setStrokeColor(pureWhite)
        ctx.setLineWidth(max(1.0, s * 0.026))
        ctx.strokeEllipse(in: rect)
    }

    drawNode(center: hub, radius: s * 0.088, filledWhite: true)
    drawNode(center: n1, radius: s * 0.062, filledWhite: true)
    drawNode(center: n4, radius: s * 0.062, filledWhite: true)
    drawNode(center: n2, radius: s * 0.052, filledWhite: false)
    drawNode(center: n3, radius: s * 0.052, filledWhite: false)

    return ctx.makeImage()
}

func pngData(for image: CGImage) throws -> Data {
    let mutableData = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(
        mutableData as CFMutableData,
        UTType.png.identifier as CFString,
        1,
        nil
    ) else {
        throw NSError(domain: "IconGen", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to create PNG destination"])
    }
    let cleanOptions: [CFString: Any] = [:]
    CGImageDestinationAddImage(dest, image, cleanOptions as CFDictionary)
    guard CGImageDestinationFinalize(dest) else {
        throw NSError(domain: "IconGen", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to finalize PNG"])
    }
    return mutableData as Data
}

// Standard Apple ICNS PNG chunk types (16px through 1024px @2x Retina)
let icnsChunks: [(String, Int)] = [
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

var bodyData = Data()
for (fourCC, px) in icnsChunks {
    guard let img = renderIcon(size: px) else {
        fatalError("Failed to render \(px)px icon")
    }
    let png = try pngData(for: img)
    let chunkLength = UInt32(8 + png.count).bigEndian
    bodyData.append(contentsOf: fourCC.utf8)
    withUnsafeBytes(of: chunkLength) { bodyData.append(contentsOf: $0) }
    bodyData.append(png)
}

var icnsData = Data()
icnsData.append(contentsOf: "icns".utf8)
let totalLength = UInt32(8 + bodyData.count).bigEndian
withUnsafeBytes(of: totalLength) { icnsData.append(contentsOf: $0) }
icnsData.append(bodyData)

try? fileManager.removeItem(at: iconsetDir)
try icnsData.write(to: icnsOutput, options: .atomic)
print("Generated clean zero-EXIF monochrome icon: \(icnsOutput.path) (\(icnsData.count) bytes)")
