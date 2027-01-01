import AppKit
import ImageIO
import SwiftUI

enum SWTORPreview: String, CaseIterable {
  case readyDX9 = "ready-dx9"
  case readyDX12 = "ready-dx12"
  case scan, missing, retry, install, installing, installError, legacy, upgrade
  case ready, starting, shaders, minimumShaders, running, blocked, collecting, repair, fixed, broken
  case resetAsk, reset, rollbackAsk, rollback, uninstallAsk, remove
  case check, offer, update, restart, later, updated, current, offline
  case legacyTools, social, legal, patch, launcher, license, runningSettings, minimumGraphics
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
    for wallpaper in SWTORWallpaper.allCases {
      precondition(Kit.art(wallpaper.resourceName)?.isValid == true, "Missing or invalid wallpaper: \(wallpaper.title)")
      precondition(FileManager.default.isReadableFile(atPath: wallpaper.videoURL.path),
                   "Missing wallpaper video: \(wallpaper.title)")
    }
    for icon in SWTORDockIcon.allCases {
      precondition(icon.image?.isValid == true, "Missing or invalid Dock icon: \(icon.title)")
    }
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    let previewDefaults = UserDefaults(suiteName: UUID().uuidString)!
    var pictures = [(URL, Int, Int)]()
    for preview in SWTORPreview.allCases {
      let small = preview == .minimum || preview == .minimumGraphics || preview == .minimumShaders
      let width = small ? 760 : 1100
      let height = small ? 540 : 700
      let file = output.appendingPathComponent(preview.rawValue + ".png")
      let model = SWTORLauncherModel.preview(preview)
      KitPicture.write(
        SWTORWindow(model: model, navigation: model.navigation)
          .defaultAppStorage(previewDefaults)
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

extension SWTORLauncherModel {
  // Sparkle owns the interactive update prompts. I render their stage counterparts offline.
  func updateFixture(_ state: SWTORPreview, play: LauncherPrimaryAction, liveProgress: LauncherProgressBlock?) -> (LauncherStageState, LauncherActionBar) {
    func screen(_ status: String, _ heading: String, _ text: String, _ action: String,
                _ secondary: String? = nil, tone: LauncherTone = .good) -> (LauncherStageState, LauncherActionBar) {
      let stage = LauncherStageState(status: .init(indicator: state == .check ? .spinner : .dot, label: status, tone: tone),
                                     header: .heading(heading), bodyText: text)
      let target: SWTORPreview = state == .restart ? .updated : state == .offline ? .check : .ready
      let primary = state == .updated ? play : LauncherPrimaryAction.button(action) {
        self.debug?.show(target, animated: true, on: self)
      }
      let alternate = secondary.map { title in
        LauncherSecondaryAction(title: title) {
          self.debug?.show(state == .restart ? .later : .ready, animated: false, on: self)
        }
      }
      return (stage, .init(primary: primary, secondary: alternate))
    }
    switch state {
    case .check: return screen("Checking for updates", "Launcher updates", "Checking for a newer version of SWTOR on Mac.", "Cancel", tone: .accent)
    case .restart: return screen("Update ready", "Restart to finish", "Restart SWTOR on Mac to install version 0.3.0.", "Restart Now", "Later")
    case .update:
      let progress = LauncherProgressBlock(fraction: 0.55, detail: "Step 2 of 3", steps: [
        .init(id: "download", title: "Download update", state: .done),
        .init(id: "verify", title: "Verify signature", state: .current),
        .init(id: "restart", title: "Prepare to restart", state: .pending),
      ])
      return (.init(status: .init(indicator: .spinner, label: "Updating"), header: .heading("SWTOR on Mac 0.3.0"),
                    progress: liveProgress ?? progress), .init(primary: .busy("Updating")))
    case .updated: return screen("Update complete", "SWTOR on Mac is up to date", "Version 0.3.0 is installed and ready to play.", "Play")
    case .current: return screen("Up to date", "You’re up to date", "SWTOR on Mac 0.3.0 is the latest version.", "Done")
    default: return screen("Update failed", "Can’t reach the update server", "Check your internet connection and try again. Your installed version is still available.", "Try Again", "Not Now", tone: .danger)
    }
  }
}
