import AppKit
import ImageIO
import SwiftUI

enum SWTORPreview: String, CaseIterable {
  case readyDX9 = "ready-dx9"
  case readyDX12 = "ready-dx12"
  case ready, install, running, collecting
  case graphics = "settings-graphics"
  case input = "settings-input"
  case maintenance = "settings-maintenance"
  case unsupported = "unsupported-macos"
  case minimum = "min-ready"

  @MainActor
  static func render(to output: URL) throws {
    NSApplication.shared.setActivationPolicy(.prohibited)
    precondition(Kit.registerFonts(), "Missing Barlow Condensed")
    let profile = LauncherProfile.swtor
    precondition(Kit.art(profile.artwork.backgroundResource) != nil, "Missing SWTOR artwork")
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    var pictures = [(URL, Int, Int)]()
    for preview in SWTORPreview.allCases {
      let width = preview == .minimum ? 760 : 1100
      let height = preview == .minimum ? 540 : (preview == .collecting ? 800 : 700)
      let file = output.appendingPathComponent(preview.rawValue + ".png")
      let model = SWTORLauncherModel.preview(preview)
      KitPicture.write(
        LauncherShellView(profile: profile, snapshot: model.snapshot, navigation: model.navigation)
          .frame(width: CGFloat(width), height: CGFloat(height)),
        background: profile.palette.base, to: file
      )
      pictures.append((file, width, height))
    }

    // I let the kit encode the 2x images in parallel before I read them back.
    KitPicture.finish()
    for (file, width, height) in pictures {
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
