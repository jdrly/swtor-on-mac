import AVFoundation
import Combine
import ImageIO
import QuartzCore
import SwiftUI

enum SWTORWallpaper: String, CaseIterable, Identifiable {
  case revan, nihilus, jadus, lana, theron, rikan, sahar, nul

  static let key = "LauncherWallpaper"
  static let thumbnailMaxPixelSize = 480
  static let heroCacheLimit = 2
  var id: String { rawValue }

  @MainActor private static let heroCache: NSCache<NSString, NSImage> = {
    let cache = NSCache<NSString, NSImage>()
    cache.countLimit = heroCacheLimit
    return cache
  }()

  @MainActor private static let thumbnailCache: NSCache<NSString, NSImage> = {
    let cache = NSCache<NSString, NSImage>()
    cache.countLimit = allCases.count
    return cache
  }()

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

  @MainActor private static func cacheKey(for resourceName: String) -> NSString {
    "\(Kit.resources.path)\u{0}\(resourceName)" as NSString
  }

  @MainActor private static func fullImage(named resourceName: String) -> NSImage? {
    let key = cacheKey(for: resourceName)
    if let cached = heroCache.object(forKey: key) { return cached }
    let url = Kit.resources.appendingPathComponent("Art/\(resourceName)")
    guard let image = NSImage(contentsOf: url) else { return nil }
    heroCache.setObject(image, forKey: key)
    return image
  }

  @MainActor private static func downsampledThumbnail(named resourceName: String) -> NSImage? {
    let key = cacheKey(for: resourceName)
    if let cached = thumbnailCache.object(forKey: key) { return cached }
    let url = Kit.resources.appendingPathComponent("Art/\(resourceName)")
    let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
    guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else { return nil }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
      kCGImageSourceThumbnailMaxPixelSize: thumbnailMaxPixelSize,
    ]
    guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
          cgImage.width > 0, cgImage.height > 0 else { return nil }
    let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    thumbnailCache.setObject(image, forKey: key)
    return image
  }

  @MainActor static var heroCacheCountLimit: Int { heroCache.countLimit }

  @MainActor static func hasCachedHero(for wallpaper: SWTORWallpaper) -> Bool {
    heroCache.object(forKey: cacheKey(for: wallpaper.resourceName)) != nil
  }

  @MainActor var image: NSImage? {
    Self.fullImage(named: resourceName) ?? (self == .revan ? nil : Self.fullImage(named: Self.revan.resourceName))
  }

  @MainActor var thumbnailImage: NSImage? {
    Self.downsampledThumbnail(named: resourceName)
      ?? (self == .revan ? nil : Self.downsampledThumbnail(named: Self.revan.resourceName))
  }
}

struct SWTORWallpaperVideoView: NSViewRepresentable {
  let wallpaper: SWTORWallpaper
  let model: SWTORLauncherModel
  let reduceMotion: Bool

  final class VideoView: NSView {
    private final class PlaybackResources: @unchecked Sendable {
      let video = AVPlayerLayer()
      var looper: AVPlayerLooper?
      var prepareTask: Task<Void, Never>?
      var prepareGeneration: UInt64 = 0
      var readiness: NSKeyValueObservation?
      var looperStatus: NSKeyValueObservation?
      var playerStatus: NSKeyValueObservation?
      var currentItem: NSKeyValueObservation?
      var itemStatus: NSKeyValueObservation?

      var hasActivePlayer: Bool { video.player != nil }

      @discardableResult
      func teardown() -> Bool {
        let hadPlayer = video.player != nil || looper != nil || prepareTask != nil
        prepareGeneration &+= 1
        prepareTask?.cancel()
        prepareTask = nil
        readiness?.invalidate()
        readiness = nil
        looperStatus?.invalidate()
        looperStatus = nil
        playerStatus?.invalidate()
        playerStatus = nil
        currentItem?.invalidate()
        currentItem = nil
        itemStatus?.invalidate()
        itemStatus = nil
        video.player?.pause()
        looper?.disableLooping()
        looper = nil
        (video.player as? AVQueuePlayer)?.removeAllItems()
        video.player = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        video.opacity = 0
        CATransaction.commit()
        return hadPlayer
      }
    }

    private weak var model: SWTORLauncherModel?
    private var videoURL: URL?
    private var reduceMotion = false
    private var playback: AnyCancellable?
    private var prerolled = false
    private var wantsPlay = false
    private var hasBeenPresented = false
    private var hasTornDown = false
    private let resources = PlaybackResources()

    var hasActivePlayer: Bool { resources.hasActivePlayer }

    deinit {
      let resources = self.resources
      if Thread.isMainThread {
        resources.teardown()
        resources.video.removeFromSuperlayer()
      } else {
        DispatchQueue.main.async {
          resources.teardown()
          resources.video.removeFromSuperlayer()
        }
      }
    }

    override func layout() {
      super.layout()
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      resources.video.frame = bounds
      CATransaction.commit()
    }

    func start(url: URL, model: SWTORLauncherModel, reduceMotion: Bool) {
      playback = nil
      teardownPlayer()
      self.model = model
      videoURL = url
      self.reduceMotion = reduceMotion
      hasBeenPresented = model.isWindowPresented || model.windowVisible
      hasTornDown = false
      wantsLayer = true
      resources.video.videoGravity = .resizeAspectFill
      resources.video.opacity = 0
      resources.video.frame = bounds
      if resources.video.superlayer == nil { layer?.addSublayer(resources.video) }

      // Track presentation on visibility updates so makeKeyAndOrderFront focus callbacks
      // do not tear down the startup pre-warm before windowVisible becomes true.
      let visibility = model.$windowVisible.map { [weak model] visible in
        (visible: visible, presented: visible || model?.isWindowPresented == true)
      }
      playback = visibility
        .combineLatest(model.$windowFocused, model.$animations, model.sessionActivePublisher)
        .sink { [weak self] visibility, focused, animations, sessionActive in
          self?.applyPlaybackState(visible: visibility.visible, presented: visibility.presented,
                                   focused: focused, animations: animations, sessionActive: sessionActive)
        }
    }

    private func applyPlaybackState(visible: Bool, presented: Bool, focused: Bool,
                                    animations: Bool, sessionActive: Bool) {
      if presented { hasBeenPresented = true }
      let shouldRetain = (visible || !hasBeenPresented) && !sessionActive && animations && !reduceMotion
      guard shouldRetain else {
        wantsPlay = false
        if !hasBeenPresented { model?.noteWallpaperReady() }
        teardownPlayer()
        return
      }
      if !resources.hasActivePlayer, let videoURL {
        prepare(videoURL)
      }
      let shouldPlay = !sessionActive && SWTORMotion.videoActive(
        visible: visible, focused: focused, enabled: animations, reduceMotion: reduceMotion
      )
      wantsPlay = shouldPlay
      if shouldPlay { resources.video.player?.play() }
      else { resources.video.player?.pause() }
    }

    private func prepare(_ url: URL) {
      guard FileManager.default.isReadableFile(atPath: url.path) else {
        model?.noteWallpaperReady()
        return
      }
      prerolled = false
      let player = AVQueuePlayer()
      player.isMuted = true
      player.preventsDisplaySleepDuringVideoPlayback = false
      player.audiovisualBackgroundPlaybackPolicy = .pauses
      player.actionAtItemEnd = .none
      resources.video.player = player
      resources.readiness = resources.video.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] _, _ in
        Task { @MainActor [weak self] in self?.updateReadiness() }
      }
      resources.playerStatus = player.observe(\.status, options: [.initial, .new]) { [weak self] _, _ in
        Task { @MainActor [weak self] in self?.updatePlaybackState() }
      }
      resources.currentItem = player.observe(\.currentItem, options: [.initial, .new]) { [weak self] _, _ in
        Task { @MainActor [weak self] in self?.observeCurrentItem() }
      }
      resources.prepareGeneration &+= 1
      let generation = resources.prepareGeneration
      resources.prepareTask = Task { @MainActor [weak self] in
        let asset = AVURLAsset(url: url)
        do {
          _ = try await asset.load(.duration)
        } catch {
          guard let self, !Task.isCancelled, self.resources.prepareGeneration == generation else { return }
          self.resources.prepareTask = nil
          self.model?.noteWallpaperReady()
          return
        }
        guard let self, !Task.isCancelled,
              self.resources.prepareGeneration == generation,
              self.resources.video.player === player else { return }
        let looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(asset: asset))
        self.resources.looper = looper
        self.resources.looperStatus = looper.observe(\.status, options: [.initial, .new]) { [weak self] _, _ in
          Task { @MainActor [weak self] in self?.updatePlaybackState() }
        }
        self.resources.prepareTask = nil
        if self.wantsPlay {
          player.play()
        } else {
          player.pause()
          self.updatePlaybackState()
        }
      }
    }

    private func updateReadiness() {
      guard resources.hasActivePlayer else { return }
      let ready = resources.video.isReadyForDisplay
      CATransaction.begin()
      if ready && hasTornDown {
        CATransaction.setAnimationDuration(0.18)
      } else {
        CATransaction.setDisableActions(true)
      }
      resources.video.opacity = ready ? 1 : 0
      CATransaction.commit()
      if ready { model?.noteWallpaperReady() }
    }

    private func observeCurrentItem() {
      resources.itemStatus?.invalidate()
      resources.itemStatus = nil
      guard let item = resources.video.player?.currentItem else { return }
      resources.itemStatus = item.observe(\.status, options: [.initial, .new]) { [weak self] _, _ in
        Task { @MainActor [weak self] in self?.updatePlaybackState() }
      }
    }

    private func updatePlaybackState() {
      guard let player = resources.video.player as? AVQueuePlayer else { return }
      if resources.looper?.status == .failed || player.status == .failed || player.currentItem?.status == .failed {
        model?.noteWallpaperReady()
        return
      }
      guard !prerolled,
            player.status == .readyToPlay,
            player.currentItem?.status == .readyToPlay,
            player.rate == 0,
            !resources.video.isReadyForDisplay else { return }
      prerolled = true
      player.preroll(atRate: 1)
    }

    private func teardownPlayer() {
      prerolled = false
      if resources.teardown() {
        hasTornDown = true
      }
    }

    func stop() {
      playback = nil
      videoURL = nil
      model = nil
      wantsPlay = false
      teardownPlayer()
      resources.video.removeFromSuperlayer()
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
  @State private var hovered: SWTORWallpaper?
  private let palette = LauncherPalette.swtor

  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      LauncherDrawerSectionHeader(title: "Wallpapers")
      LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
        ForEach(SWTORWallpaper.allCases) { wallpaper in
          let current = selection == wallpaper
          let hovering = hovered == wallpaper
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
              .overlay(Color.white.opacity(hovering && !current ? 0.05 : 0))
              .overlay(alignment: .bottomLeading) {
                Text(wallpaper.title).font(.inter(13.5, .semibold)).tracking(-0.25)
                  .foregroundStyle(palette.textPrimary).lineLimit(1)
                  .padding(.leading, 12).padding(.bottom, 9)
              }
              .overlay(alignment: .topTrailing) { badge(current).padding(10) }
              .clipShape(shape)
              .overlay(shape.strokeBorder(
                current ? Color(rgba: 0xFF5749FF) : .white.opacity(contrast == .increased ? (hovering ? 0.5 : 0.4) : hovering ? 0.28 : 0.12),
                lineWidth: current ? 1.5 : 1
              ))
              .swtorFocusRing(focus == wallpaper, in: shape, inset: 3)
              .contentShape(shape)
          }
          .buttonStyle(.plain).pointerStyle(.link)
          .focused($focus, equals: wallpaper)
          .onHover { inside in
            if inside { hovered = wallpaper }
            else if hovered == wallpaper { hovered = nil }
          }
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
      if let image = wallpaper.thumbnailImage {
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
