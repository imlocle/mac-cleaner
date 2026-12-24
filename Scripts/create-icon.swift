import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count == 2 else {
    fputs("Usage: create-icon.swift <output.png>\n", stderr)
    exit(64)
}

let outputURL = URL(fileURLWithPath: CommandLine.arguments[1])
let size = 1024
let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()
guard let context = NSGraphicsContext.current?.cgContext else {
    fputs("Could not create the icon drawing context.\n", stderr)
    exit(1)
}
context.setAllowsAntialiasing(true)
context.setShouldAntialias(true)

let bounds = CGRect(x: 0, y: 0, width: size, height: size)
let background = CGPath(
    roundedRect: bounds.insetBy(dx: 16, dy: 16),
    cornerWidth: 220,
    cornerHeight: 220,
    transform: nil
)
context.addPath(background)
context.clip()
let gradientColors = [NSColor(calibratedRed: 0.16, green: 0.48, blue: 0.96, alpha: 1).cgColor,
                      NSColor(calibratedRed: 0.34, green: 0.28, blue: 0.86, alpha: 1).cgColor] as CFArray
if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: gradientColors, locations: [0, 1]) {
    context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: size), end: CGPoint(x: size, y: 0), options: [])
}

let drivePath = CGPath(
    roundedRect: CGRect(x: 180, y: 270, width: 664, height: 470),
    cornerWidth: 74,
    cornerHeight: 74,
    transform: nil
)
context.addPath(drivePath)
context.setFillColor(NSColor(calibratedWhite: 1, alpha: 0.96).cgColor)
context.fillPath()

context.setStrokeColor(NSColor(calibratedWhite: 0.40, alpha: 0.22).cgColor)
context.setLineWidth(8)
context.move(to: CGPoint(x: 238, y: 420))
context.addLine(to: CGPoint(x: 786, y: 420))
context.strokePath()

context.setFillColor(NSColor(calibratedRed: 0.14, green: 0.50, blue: 0.95, alpha: 1).cgColor)
context.fillEllipse(in: CGRect(x: 722, y: 326, width: 30, height: 30))

context.setFillColor(NSColor(calibratedWhite: 0.92, alpha: 0.95).cgColor)
context.fill(CGRect(x: 260, y: 334, width: 360, height: 16))
image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff),
      let png = bitmap.representation(using: .png, properties: [:]) else {
    fputs("Could not encode the application icon.\n", stderr)
    exit(1)
}
try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
try png.write(to: outputURL, options: .atomic)
