import AppKit
import CoreGraphics

guard CommandLine.arguments.count == 3 else {
    fputs("usage: make-icon.swift <source-image> <output-1024-png>\n", stderr)
    exit(2)
}
let sourceURL = URL(fileURLWithPath: CommandLine.arguments[1])
let outputURL = URL(fileURLWithPath: CommandLine.arguments[2])

guard let source = NSImage(contentsOf: sourceURL) else {
    fatalError("Не удалось открыть исходник иконки: \(sourceURL.path)")
}
var proposed = NSRect(origin: .zero, size: source.size)
guard let cgImage = source.cgImage(forProposedRect: &proposed, context: nil, hints: nil) else {
    fatalError("Не удалось декодировать исходник иконки")
}

let canvas = 1024
// The artwork's card spans about x=100...925, y=137...919, while the handle reaches
// up to y~100. An 848pt rounded square inset by 88 keeps the handle and card inside
// the mask and leaves the usual transparent margin around a macOS app icon.
let inset: CGFloat = 88
let side: CGFloat = CGFloat(canvas) - inset * 2
let cornerRadius: CGFloat = 195

guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(
          data: nil,
          width: canvas,
          height: canvas,
          bitsPerComponent: 8,
          bytesPerRow: 0,
          space: colorSpace,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      ) else {
    fatalError("Не удалось создать графический контекст")
}

context.clear(CGRect(x: 0, y: 0, width: canvas, height: canvas))
let mask = CGPath(
    roundedRect: CGRect(x: inset, y: inset, width: side, height: side),
    cornerWidth: cornerRadius,
    cornerHeight: cornerRadius,
    transform: nil
)
context.addPath(mask)
context.clip()
context.interpolationQuality = .high
context.draw(cgImage, in: CGRect(x: 0, y: 0, width: canvas, height: canvas))

guard let output = context.makeImage() else {
    fatalError("Не удалось отрендерить иконку")
}
let representation = NSBitmapImageRep(cgImage: output)
guard let png = representation.representation(using: .png, properties: [:]) else {
    fatalError("Не удалось закодировать PNG")
}
try png.write(to: outputURL)
