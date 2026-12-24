import AppKit
import ImageIO
import SwiftUI

@main
enum SWTORRenderMain {
  @MainActor
  static func main() throws {
    precondition(CommandLine.arguments.count == 3 && CommandLine.arguments[1] == "--render")
    NSApplication.shared.setActivationPolicy(.prohibited)
    precondition(Kit.registerFonts(), "Missing Barlow Condensed")
    let profile = LauncherProfile.swtor
    precondition(Kit.art(profile.artwork.backgroundResource) != nil, "Missing SWTOR artwork")
    let output = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
    for preview in SWTORPreview.allCases {
      let width = preview == .minimum ? 760 : 1100
      let height = preview == .minimum ? 540 : 700
      let file = output.appendingPathComponent(preview.rawValue + ".png")
      KitPicture.write(
        preview.shell().frame(width: CGFloat(width), height: CGFloat(height)),
        background: profile.palette.base, to: file
      )

      // KitPicture writes at 2x. Keep the requested window size in pixels.
      let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceThumbnailMaxPixelSize: width,
      ]
      guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
            let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
        fatalError("Cannot resize \(file.path)")
      }
      try png.write(to: file)
      guard let result = NSBitmapImageRep(data: try Data(contentsOf: file)),
            result.pixelsWide == width, result.pixelsHigh == height,
            let first = result.colorAt(x: 0, y: 0),
            (1..<width).contains(where: { result.colorAt(x: $0, y: height / 2) != first }) else {
        fatalError("Invalid or blank preview: \(file.path)")
      }
      print("\(file.lastPathComponent) \(width)x\(height)")
    }
  }
}
