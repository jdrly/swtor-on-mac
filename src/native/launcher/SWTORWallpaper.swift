import AVFoundation
import Combine
import QuartzCore
import SwiftUI

enum SWTORWallpaper: String, CaseIterable, Identifiable {
  case revan, nihilus, jadus, lana, theron, rikan, sahar, nul

  static let key = "LauncherWallpaper"
  var id: String { rawValue }

  static func resolved(_ rawValue: String?) -> Self {
    rawValue.flatMap(Self.init(rawValue:)) ?? .revan
  }

  var title: String {
    switch self {
    case .revan: "Darth Revan"
    case .nihilus: "Darth Nihilus"
    case .jadus: "Darth Jadus"
    case .lana: "Lana Beniko"
    case .theron: "Theron Shan"
    case .rikan: "Ri'kan"
    case .sahar: "Sa'har Kateen"
    case .nul: "Darth Nul"
    }
  }

  var resourceName: String {
    self == .revan ? "swtor-background.jpg" : "wallpaper-\(rawValue).jpg"
  }

  var videoResourceName: String { "wallpaper-\(rawValue).mp4" }
  @MainActor var videoURL: URL { Kit.resources.appendingPathComponent("Art/\(videoResourceName)") }

  var previewFocus: UnitPoint {
    switch self {
    case .revan: .init(x: 0.70, y: 0.25)
    case .nihilus: .init(x: 0.72, y: 0.22)
    case .jadus: .init(x: 0.70, y: 0.20)
    case .lana, .nul: .init(x: 0.74, y: 0.18)
    case .theron, .sahar: .init(x: 0.72, y: 0.18)
    case .rikan: .init(x: 0.70, y: 0.18)
    }
  }

  @MainActor var image: NSImage? { Kit.art(resourceName) ?? Kit.art(Self.revan.resourceName) }
}

struct SWTORWallpaperVideoView: NSViewRepresentable {
  let wallpaper: SWTORWallpaper
  let model: SWTORLauncherModel
  let reduceMotion: Bool

  final class VideoView: NSView {
    private var playback: AnyCancellable?
    private var readiness: NSKeyValueObservation?
    private var looper: AVPlayerLooper?
    private let video = AVPlayerLayer()

    func start(url: URL, model: SWTORLauncherModel, reduceMotion: Bool) {
      wantsLayer = true
      video.videoGravity = .resizeAspectFill
      video.opacity = 0
      video.frame = bounds
      video.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
      layer?.addSublayer(video)

      // Occluded windows can stop drawing before SwiftUI updates the view.
      playback = model.$windowVisible.combineLatest(model.$windowFocused, model.$animations)
        .map { SWTORMotion.videoActive(visible: $0, focused: $1, enabled: $2, reduceMotion: reduceMotion) }
        .removeDuplicates()
        .sink { [weak self] playing in
          guard let self else { return }
          guard playing else { video.player?.pause(); return }
          if video.player == nil { prepare(url) }
          video.player?.play()
        }
    }

    private func prepare(_ url: URL) {
      let player = AVQueuePlayer()
      player.isMuted = true
      player.preventsDisplaySleepDuringVideoPlayback = false
      player.audiovisualBackgroundPlaybackPolicy = .pauses
      player.actionAtItemEnd = .none
      looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
      video.player = player
      readiness = video.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] _, _ in
        Task { @MainActor [weak self] in
          guard let self, video.player != nil else { return }
          CATransaction.begin()
          CATransaction.setDisableActions(true)
          video.opacity = video.isReadyForDisplay ? 1 : 0
          CATransaction.commit()
        }
      }
    }

    func stop() {
      playback = nil
      readiness?.invalidate()
      readiness = nil
      video.player?.pause()
      looper?.disableLooping()
      looper = nil
      (video.player as? AVQueuePlayer)?.removeAllItems()
      video.player = nil
      video.removeFromSuperlayer()
    }
  }

  func makeNSView(context: Context) -> VideoView {
    let view = VideoView()
    view.start(url: wallpaper.videoURL, model: model, reduceMotion: reduceMotion)
    return view
  }

  func updateNSView(_ view: VideoView, context: Context) {}

  static func dismantleNSView(_ view: VideoView, coordinator: ()) { view.stop() }
}

struct SWTORStoredWallpaperPicker: View {
  @AppStorage(SWTORWallpaper.key) private var selection = SWTORWallpaper.revan

  var body: some View { SWTORWallpaperPicker(selection: $selection) }
}

struct DebugWallpaperPicker: View {
  @ObservedObject var debug: SWTORDebugFlows

  var body: some View { SWTORWallpaperPicker(selection: $debug.wallpaper) }
}

private struct SWTORWallpaperPicker: View {
  @Binding var selection: SWTORWallpaper
  @Environment(\.colorSchemeContrast) private var contrast
  @FocusState private var focus: SWTORWallpaper?
  private let palette = LauncherPalette.swtor

  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      LauncherDrawerSectionHeader(title: "Wallpapers")
      LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
        ForEach(SWTORWallpaper.allCases) { wallpaper in
          let current = selection == wallpaper
          let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
          SWTORFocusableButton {
            selection = wallpaper
          } label: {
            Color(rgba: 0x161217FF)
              .frame(height: 100)
              .overlay { thumbnail(wallpaper) }
              .overlay(LinearGradient(stops: [
                .init(color: Color(rgba: 0x09080B00), location: 0.38),
                .init(color: Color(rgba: 0x09080BFF).opacity(0.9), location: 1),
              ], startPoint: .top, endPoint: .bottom))
              .overlay(alignment: .bottomLeading) {
                Text(wallpaper.title).font(.inter(13.5, .semibold)).tracking(-0.25)
                  .foregroundStyle(palette.textPrimary).lineLimit(1)
                  .padding(.leading, 12).padding(.bottom, 9)
              }
              .overlay(alignment: .topTrailing) { badge(current).padding(10) }
              .clipShape(shape)
              .overlay(shape.strokeBorder(current ? Color(rgba: 0xFF5749FF) : .white.opacity(contrast == .increased ? 0.4 : 0.12),
                                          lineWidth: current ? 1.5 : 1))
              .overlay {
                if focus == wallpaper {
                  shape.inset(by: 3).strokeBorder(palette.accent, lineWidth: 2).allowsHitTesting(false)
                }
              }
              .contentShape(shape)
          }
          .buttonStyle(.plain).pointerStyle(.link)
          .focused($focus, equals: wallpaper)
          .accessibilityLabel(wallpaper.title)
          .accessibilityAddTraits(current ? .isSelected : [])
        }
      }
      Text("Choose the artwork shown behind the launcher.")
        .font(.inter(12.5)).tracking(-0.16).foregroundStyle(palette.textMuted).frame(height: 18)
    }
  }

  private func thumbnail(_ wallpaper: SWTORWallpaper) -> some View {
    GeometryReader { proxy in
      if let image = wallpaper.image {
        let size = proxy.size
        let scale = max(size.width / image.size.width, size.height / image.size.height)
        let width = image.size.width * scale
        let height = image.size.height * scale
        let focus = wallpaper.previewFocus
        Image(nsImage: image).resizable()
          .frame(width: width, height: height)
          .offset(x: (size.width - width) * focus.x, y: (size.height - height) * focus.y)
          .accessibilityHidden(true)
      }
    }
  }

  private func badge(_ current: Bool) -> some View {
    ZStack {
      Circle().fill(Color(rgba: current ? 0xD82D21FF : 0x09080B66))
      Circle().strokeBorder(current ? Color(rgba: 0xFF756B77) : .white.opacity(contrast == .increased ? 0.55 : 0.28))
      if current { SWTORIcon("check", 13).foregroundStyle(.white) }
    }
    .frame(width: 20, height: 20)
  }
}
