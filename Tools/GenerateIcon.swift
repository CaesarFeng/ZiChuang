// From the project root, run: swift Tools/GenerateIcon.swift
// The 1024-pixel PNG is the source of truth for both native icon bundles.
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let resources = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    .appendingPathComponent("Resources", isDirectory: true)
let original = try Data(contentsOf: resources.appendingPathComponent("AppIcon.png"))
guard let source = CGImageSourceCreateWithData(original as CFData, nil),
      CGImageSourceGetType(source) as String? == UTType.png.identifier,
      let master = CGImageSourceCreateImageAtIndex(source, 0, nil),
      master.width == 1024, master.height == 1024,
      [.first, .last, .premultipliedFirst, .premultipliedLast].contains(master.alphaInfo)
else { fatalError("Resources/AppIcon.png must be a 1024 × 1024 PNG with transparency") }

func scaledPNG(_ side: Int) throws -> Data {
    guard let canvas = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                 bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        throw CocoaError(.fileWriteUnknown)
    }
    canvas.interpolationQuality = .high
    canvas.draw(master, in: CGRect(x: 0, y: 0, width: side, height: side))
    let bytes = NSMutableData()
    guard let image = canvas.makeImage(),
          let writer = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil)
    else { throw CocoaError(.fileWriteUnknown) }
    CGImageDestinationAddImage(writer, image, nil)
    guard CGImageDestinationFinalize(writer) else { throw CocoaError(.fileWriteUnknown) }
    return bytes as Data
}

var images = [1024: original]
for side in [16, 24, 32, 48, 64, 128, 256, 512] {
    images[side] = try scaledPNG(side)
}

// Use Apple's native writer so the 16- and 32-point non-Retina icons use
// the legacy formats required by some macOS readers.
let build = URL(fileURLWithPath: ".build/AppIcon.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: build, withIntermediateDirectories: true)
for side in [16, 32, 128, 256, 512] {
    let base = "icon_\(side)x\(side)"
    try images[side]!.write(to: build.appendingPathComponent(base + ".png"), options: .atomic)
    try images[side * 2]!.write(to: build.appendingPathComponent(base + "@2x.png"), options: .atomic)
}
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", "-o", resources.appendingPathComponent("AppIcon.icns").path, build.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }

// ICO uses a little-endian directory of absolute file offsets. A zero dimension
// denotes 256 pixels. Each image is a 32-bit RGBA PNG.
extension Data {
    mutating func appendLE<T: FixedWidthInteger>(_ value: T) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}
let windowsSizes = [16, 24, 32, 48, 64, 128, 256]
var ico = Data()
ico.appendLE(UInt16(0))
ico.appendLE(UInt16(1))
ico.appendLE(UInt16(windowsSizes.count))
var offset = 6 + 16 * windowsSizes.count
for side in windowsSizes {
    let dimension = UInt8(side == 256 ? 0 : side)
    ico.append(contentsOf: [dimension, dimension, 0, 0])
    ico.appendLE(UInt16(1))
    ico.appendLE(UInt16(32))
    let length = images[side]!.count
    ico.appendLE(UInt32(length))
    ico.appendLE(UInt32(offset))
    offset += length
}
for side in windowsSizes { ico.append(images[side]!) }
try ico.write(to: resources.appendingPathComponent("AppIcon.ico"), options: .atomic)
