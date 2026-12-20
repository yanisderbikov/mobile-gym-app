// Draws the GYM app icon: a white dumbbell on a black background.
// Usage: swift Tools/make_icon.swift GYM/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let outputPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon-1024.png"

guard let context = CGContext(
    data: nil,
    width: size,
    height: size,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
) else {
    fatalError("Cannot create bitmap context")
}

// Black background.
context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
context.fill(CGRect(x: 0, y: 0, width: size, height: size))

// White dumbbell, centred, slightly tilted.
context.translateBy(x: CGFloat(size) / 2, y: CGFloat(size) / 2)
context.rotate(by: .pi / 4)
context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))

func roundedRect(centerX: CGFloat, width: CGFloat, height: CGFloat, radius: CGFloat) {
    let rect = CGRect(x: centerX - width / 2, y: -height / 2, width: width, height: height)
    context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
    context.fillPath()
}

// Handle.
roundedRect(centerX: 0, width: 360, height: 60, radius: 0)
for side in [CGFloat(-1), 1] {
    // Inner (big) plate.
    roundedRect(centerX: side * 196, width: 96, height: 400, radius: 30)
    // Outer (smaller) plate.
    roundedRect(centerX: side * 302, width: 88, height: 290, radius: 28)
    // End of the bar.
    roundedRect(centerX: side * 372, width: 44, height: 88, radius: 16)
}

guard let image = context.makeImage(),
      let destination = CGImageDestinationCreateWithURL(
        URL(fileURLWithPath: outputPath) as CFURL,
        UTType.png.identifier as CFString,
        1,
        nil
      ) else {
    fatalError("Cannot create PNG destination")
}
CGImageDestinationAddImage(destination, image, nil)
guard CGImageDestinationFinalize(destination) else {
    fatalError("Cannot write \(outputPath)")
}
print("Wrote \(outputPath)")
