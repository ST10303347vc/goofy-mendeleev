import AppKit
import ImageIO
import UniformTypeIdentifiers

// Original typographic artwork. The opaque RGB context contains no alpha channel.
let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "native/ios/App/Assets.xcassets/AppIcon.appiconset", isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let context = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 4096, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
context.setFillColor(CGColor(red: 248/255, green: 247/255, blue: 243/255, alpha: 1))
context.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
let font = NSFont(name: "Georgia", size: 700) ?? NSFont(name: "Times-Roman", size: 700)!
let letter = NSAttributedString(string: "G", attributes: [.font: font, .foregroundColor: NSColor(red: 32/255, green: 33/255, blue: 36/255, alpha: 1)])
let size = letter.size()
letter.draw(at: NSPoint(x: (1024 - size.width)/2 - 24, y: (1024 - size.height)/2 + 26))
context.setFillColor(CGColor(red: 57/255, green: 75/255, blue: 182/255, alpha: 1))
context.fillEllipse(in: CGRect(x: 756, y: 233, width: 78, height: 78))
NSGraphicsContext.restoreGraphicsState()
let destination = CGImageDestinationCreateWithURL(output.appendingPathComponent("Goofy-1024.png") as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(destination, context.makeImage()!, nil)
precondition(CGImageDestinationFinalize(destination))
