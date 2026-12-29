import SwiftUI

extension LauncherPalette {
  static let swtor = LauncherPalette(
    baseRGB: LauncherRGB(hex: 0x09080B),
    drawerTopRGB: LauncherRGB(hex: 0x161217),
    drawerBottomRGB: LauncherRGB(hex: 0x0B090D),
    textPrimary: Color(rgba: 0xF4F1EEFF),
    textMuted: Color(rgba: 0xBDB6B2FF),
    accent: Color(rgba: 0xFF3D2EFF),
    buttonTop: Color(rgba: 0xE34030FF),
    buttonMid: Color(rgba: 0xC42A1EFF),
    buttonBottom: Color(rgba: 0x9F1F16FF),
    buttonText: .white,
    buttonStroke: Color(rgba: 0xFF907D90),
    buttonShadow: Color(rgba: 0x991E143D),
    toggleOn: Color(rgba: 0xC42A1EFF),
    good: Color(rgba: 0x76D698FF),
    warning: Color(rgba: 0xFFBE69FF),
    danger: Color(rgba: 0xFF6556FF),
    horizontalOverlay: [
      .init(color: Color(rgba: 0x09080BF2), location: 0),
      .init(color: Color(rgba: 0x09080BD9), location: 0.25),
      .init(color: Color(rgba: 0x09080BB3), location: 0.39),
      .init(color: Color(rgba: 0x09080B00), location: 0.60),
    ],
    verticalOverlay: [
      .init(color: Color(rgba: 0x09080B50), location: 0),
      .init(color: Color(rgba: 0x09080B00), location: 0.20),
      .init(color: Color(rgba: 0x09080B00), location: 0.86),
      .init(color: Color(rgba: 0x09080BA0), location: 1),
    ]
  )
}

extension LauncherProfile {
  static let swtor = LauncherProfile(
    key: "swtor", gameID: nil, displayName: "THE OLD REPUBLIC", releasePrefix: "v",
    repository: "jdrly/swtor-on-mac", footerDomain: "swonmac.com", footerAttribution: "Jan Drlý",
    legalDisclaimerTitle: "SWTOR on Mac",
    legalDisclaimerBody: "SWTOR on Mac is an independent fan-made wrapper. I’m not affiliated with Broadsword or Lucasfilm.",
    artwork: LauncherArtwork(
      backgroundResource: "swtor-background.jpg", logoResource: "swtor-logo.png",
      backgroundRect: CGRect(x: -20, y: 0, width: 1120, height: 700),
      logoBox: CGSize(width: 364, height: 104), logoCropRect: nil
    ),
    palette: .swtor,
    discordLinks: [
      .init(id: "discord", title: "Discord", url: URL(string: "https://discord.gg/AnV3fZWz2b")!,
            symbolName: "messages-square", actionLabel: "Join"),
    ],
    websiteLinks: [
      .init(id: "website", title: "Website", url: URL(string: "https://swonmac.com")!,
            symbolName: "globe", actionLabel: "Visit"),
      .init(id: "github", title: "GitHub", url: URL(string: "https://github.com/jdrly/swtor-on-mac")!,
            symbolName: "code-xml", actionLabel: "View"),
    ]
  )
}

extension LauncherLegalModel {
  @MainActor static let swtor = LauncherLegalModel(
    sectionTitle: "Disclaimer",
    notices: LauncherLicenseLoader.loadNotices(specs: [
      .init(id: "swtor", title: "SWTOR on Mac", subtitle: "zlib", filenames: ["SWTOR-on-Mac-LICENSE.txt"]),
      .init(id: "kit", title: "Launcher Kit", subtitle: "MIT", filenames: ["LICENSE-onmac-kit.txt"]),
      .init(id: "barlow", title: "Barlow Condensed", subtitle: "SIL OFL 1.1", filenames: ["BarlowCondensed-OFL.txt"]),
      .init(id: "inter", title: "Inter", subtitle: "SIL OFL 1.1", filenames: ["Inter-OFL.txt"]),
      .init(id: "lucide", title: "Lucide", subtitle: "ISC and MIT", filenames: ["lucide-icons.txt"]),
      .init(id: "tabler", title: "Tabler Icons", subtitle: "MIT", filenames: ["tabler.txt"]),
      .init(id: "phosphor", title: "Phosphor Icons", subtitle: "MIT", filenames: ["phosphor-icons.txt"]),
      .init(id: "sparkle", title: "Sparkle", subtitle: "MIT", filenames: ["sparkle/LICENSE"]),
    ])
  )
}
