import AppKit
import ImageIO
import UniformTypeIdentifiers

// A single procedural contour keeps the icon independent of reference artwork.
guard (2...4).contains(CommandLine.arguments.count) else {
    fatalError("Usage: swift scripts/generate-app-icon.swift <rounded.png> [foreground.png] [ios-opaque.png]")
}
let side = 1024
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

func rainbow(_ hue: Double) -> (Double, Double, Double) {
    let h = (hue - floor(hue)) * 6
    let x = 1 - abs(h.truncatingRemainder(dividingBy: 2) - 1)
    switch Int(h) {
    case 0: return (1, x, 0.06)
    case 1: return (x, 1, 0.06)
    case 2: return (0.06, 1, x)
    case 3: return (0.06, x, 1)
    case 4: return (x, 0.06, 1)
    default: return (1, 0.06, x)
    }
}

func renderIcon(includeBackground: Bool, opaqueSquare: Bool = false) -> CGImage {
    let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                            bytesPerRow: side * 4, space: colorSpace,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    if includeBackground {
        context.setFillColor(CGColor(srgbRed: 0.035, green: 0.052, blue: 0.070, alpha: 1))
        if opaqueSquare {
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        } else {
            let background = CGPath(roundedRect: CGRect(x: 3, y: 3, width: 1018, height: 1018),
                                    cornerWidth: 224, cornerHeight: 224, transform: nil)
            context.addPath(background)
            context.fillPath()
        }
    }

    var pixels = [UInt8](repeating: 0, count: side * side * 4)
    for y in 0..<side {
        for x in 0..<side {
            let dx = Double(x) + 0.5 - 512
            let dy = 512 - Double(y) - 0.5
            let angle = atan2(dy, dx)
            // Integer harmonics make one gently rippled, seamlessly closed ring.
            let radius = 235 + 8 * sin(3 * angle + 0.4) + 4 * sin(5 * angle - 0.7)
            let distance = abs(hypot(dx, dy) - radius)
            let core = exp(-pow(distance / 3.1, 2))
            let body = exp(-pow(distance / 8.5, 2))
            let halo = exp(-pow(distance / 22, 2))
            let aura = exp(-pow(distance / 43, 2))
            let alpha = min(1, core + body * 0.85 + halo * 0.38 + aura * 0.09)
            if alpha < 1.0 / 255 { continue }
            let (r, g, b) = rainbow(0.95 + angle / (2 * Double.pi))
            let white = core * 0.68
            let offset = (y * side + x) * 4
            for (channel, value) in [r, g, b].enumerated() {
                pixels[offset + channel] = UInt8((min(1, value * (1 - white) + white) * alpha * 255).rounded())
            }
            pixels[offset + 3] = UInt8((alpha * 255).rounded())
        }
    }
    let data = Data(pixels)
    let provider = CGDataProvider(data: data as CFData)!
    let ring = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: side * 4, space: colorSpace,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    context.draw(ring, in: CGRect(x: 0, y: 0, width: side, height: side))
    return context.makeImage()!
}

func writePNG(_ image: CGImage, to path: String) {
    let output = URL(fileURLWithPath: path)
    let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, nil)
    precondition(CGImageDestinationFinalize(destination), "Could not write PNG at \(path)")
}

func withoutAlpha(_ image: CGImage) -> CGImage {
    let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                            bytesPerRow: side * 4, space: colorSpace,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
    let source = context.data!.assumingMemoryBound(to: UInt8.self)
    var rgb = [UInt8](repeating: 0, count: side * side * 3)
    for pixel in 0..<(side * side) {
        for channel in 0..<3 { rgb[pixel * 3 + channel] = source[pixel * 4 + channel] }
    }
    let provider = CGDataProvider(data: Data(rgb) as CFData)!
    return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 24,
                   bytesPerRow: side * 3, space: colorSpace,
                   bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                   provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
}

writePNG(renderIcon(includeBackground: true), to: CommandLine.arguments[1])
if CommandLine.arguments.count >= 3 {
    writePNG(renderIcon(includeBackground: false), to: CommandLine.arguments[2])
}
if CommandLine.arguments.count == 4 {
    writePNG(withoutAlpha(renderIcon(includeBackground: true, opaqueSquare: true)), to: CommandLine.arguments[3])
}
