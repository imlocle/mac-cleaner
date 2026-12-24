import Foundation

guard CommandLine.arguments.count == 3 else {
    fputs("Usage: create-icns.swift <iconset-directory> <output.icns>\n", stderr)
    exit(64)
}

let iconsetURL = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let outputURL = URL(fileURLWithPath: CommandLine.arguments[2])
let representations: [(String, String)] = [
    ("icp4", "icon_16x16.png"),
    ("icp5", "icon_16x16@2x.png"),
    ("icp6", "icon_32x32@2x.png"),
    ("ic07", "icon_128x128.png"),
    ("ic08", "icon_256x256.png"),
    ("ic09", "icon_512x512.png"),
    ("ic10", "icon_512x512@2x.png")
]

func appendBigEndian(_ value: UInt32, to data: inout Data) {
    var bigEndianValue = value.bigEndian
    withUnsafeBytes(of: &bigEndianValue) { data.append(contentsOf: $0) }
}

var iconData = Data("icns".utf8)
appendBigEndian(0, to: &iconData)
for (type, fileName) in representations {
    let pngURL = iconsetURL.appendingPathComponent(fileName)
    let pngData = try Data(contentsOf: pngURL)
    iconData.append(Data(type.utf8))
    appendBigEndian(UInt32(pngData.count + 8), to: &iconData)
    iconData.append(pngData)
}

var totalLength = UInt32(iconData.count).bigEndian
let totalLengthData = withUnsafeBytes(of: &totalLength) { Data($0) }
iconData.replaceSubrange(4..<8, with: totalLengthData)
try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
try iconData.write(to: outputURL, options: .atomic)
