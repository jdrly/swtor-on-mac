import SwiftUI

struct SWTORStage: View {
  private enum ContentID: Hashable {
    case session
    case pinned
    case heading(String)
  }

  private enum PrimaryActionID: Hashable {
    case busy
    case button(String)
  }

  let stage: LauncherStageState
  let actions: LauncherActionBar
  let sessionStart: Date?
  let windowVisible: Bool
  let moving: Bool
  let decorativeMoving: Bool
  let reducedMotion: Bool
  let compact: Bool
  @FocusState private var buttonFocus: String?
  private let palette = LauncherPalette.swtor

  static func sessionElapsedText(fallback: String, start: Date?, at date: Date) -> String {
    guard let start else { return fallback }
    return SWTORMotion.elapsed(date.timeIntervalSince(start) + 1e-5)
  }

  private var motion: Animation? { moving ? .easeInOut(duration: 0.22) : nil }
  private var reveal: AnyTransition { moving ? .opacity.combined(with: .offset(y: 5)) : .identity }

  private var contentID: ContentID {
    switch stage.header {
    case .logo: stage.session != nil ? .session : .pinned
    case .heading(let title, _): .heading(title)
    }
  }

  private var primaryActionID: PrimaryActionID {
    switch actions.primary.kind {
    case .busy: .busy
    case .button(let label, _, _, _, _): .button(label)
    }
  }

  private var isShaderPrewarmStage: Bool {
    stage.progress?.steps.contains { $0.id == "shaders" } == true
  }

  private var showsProgressAboveActionBar: Bool {
    guard stage.progress != nil else { return false }
    if case .button = actions.primary.kind { return true }
    return isShaderPrewarmStage
  }

  private var isActivelyWorking: Bool {
    stage.status.indicator == .spinner || stage.progress != nil
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 8) {
        marker
        Text(stage.status.label.uppercased()).font(.custom(Kit.displayFont, fixedSize: 15)).tracking(1.7)
          .lineLimit(1)
        if reducedMotion && isActivelyWorking {
          Spacer(minLength: 8)
          Text("IN PROGRESS")
            .font(.custom(Kit.displayFont, fixedSize: 12)).tracking(1.1)
            .foregroundStyle(palette.accent)
            .padding(.horizontal, 9).frame(height: 20)
            .background(Capsule().fill(palette.accent.opacity(0.14)))
            .overlay(Capsule().strokeBorder(palette.accent.opacity(0.45), lineWidth: 1))
            .fixedSize()
        }
      }
      .id(stage.status.label).transition(.opacity)
      .frame(height: 26).padding(.top, compact ? 4 : 18)
      .accessibilityElement(children: .combine).accessibilityLabel(stage.status.label)
      if let logo = Kit.art(LauncherProfile.swtor.artwork.logoResource) {
        Image(nsImage: logo).resizable().scaledToFit()
          .frame(width: 364, height: compact ? 80 : 104, alignment: .leading)
          .padding(.top, compact ? 8 : 22).accessibilityHidden(true)
      }
      content.id(contentID).transition(reveal)
      if showsProgressAboveActionBar, let progress = stage.progress {
        progressBar(progress).padding(.bottom, 20).transition(reveal)
      }
      actionBar.frame(height: actions.secondary == nil ? 52 : 114)
        .id(primaryActionID).transition(reveal)
    }
    .animation(motion, value: stage.status.label)
    .animation(motion, value: contentID)
    .animation(motion, value: primaryActionID)
    .animation(motion, value: actions.secondary?.title)
    .animation(motion, value: stage.progress?.steps)
  }

  @ViewBuilder
  private var content: some View {
    switch stage.header {
    case .logo:
      if let session = stage.session {
        HStack(spacing: 16) {
          SessionClock(fallbackText: session.elapsedText, sessionStart: sessionStart,
                       windowVisible: windowVisible, motion: motion)
          TimelineView(.animation(minimumInterval: 1 / 24, paused: !decorativeMoving)) { context in
            waveform(time: decorativeMoving ? context.date.timeIntervalSinceReferenceDate : 0)
          }.frame(height: 28).accessibilityHidden(true)
        }.padding(.top, 22)
      } else {
        stage.pinnedContent.padding(.top, 18)
      }
      Spacer(minLength: 0)
    case .heading(let title, _):
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          Text(title).font(.custom(Kit.displayFont, fixedSize: 34)).tracking(-0.4)
            .accessibilityAddTraits(.isHeader)
          if let text = stage.bodyText {
            Text(verbatim: text).font(.inter(15)).lineSpacing(4).foregroundStyle(palette.textMuted)
          }
          if let progress = stage.progress {
            ForEach(progress.steps) { step in
              HStack(spacing: 12) {
                stepMarker(step.state)
                  .id(step.state).transition(.scale(scale: 0.7).combined(with: .opacity))
                Text(step.title).font(.inter(14, step.state == .current ? .medium : .regular))
              }
              .foregroundStyle(step.state == .current ? palette.textPrimary : palette.textMuted)
              .accessibilityElement(children: .combine)
              .accessibilityValue(String(describing: step.state))
              .transition(reveal)
            }
          }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 10)
      }
      .scrollBounceBehavior(.basedOnSize)
      .modifier(SWTORScrollIndicator(trailing: 1))
      .padding(.top, compact ? 18 : 67).padding(.bottom, 10)
    }
  }

  @ViewBuilder
  private var marker: some View {
    if stage.status.indicator == .spinner {
      if reducedMotion {
        ZStack {
          Circle().fill(palette.accent.opacity(0.22))
          Circle().strokeBorder(palette.accent, lineWidth: 1.5)
          Circle().fill(palette.accent).frame(width: 5, height: 5)
        }
        .frame(width: 14, height: 14)
        .accessibilityHidden(true)
      } else if moving {
        TimelineView(.animation(minimumInterval: 1 / 24, paused: false)) { context in
          let time = context.date.timeIntervalSinceReferenceDate
          SWTORIcon("loader-circle", 15).foregroundStyle(palette.accent)
            .rotationEffect(.degrees(time.truncatingRemainder(dividingBy: 1) * 360))
        }
        .accessibilityHidden(true)
      } else {
        SWTORIcon("loader-circle", 15).foregroundStyle(palette.accent)
          .accessibilityHidden(true)
      }
    } else if stage.status.tone == .good && stage.session != nil && decorativeMoving {
      TimelineView(.animation(minimumInterval: 1 / 24, paused: false)) { context in
        let time = context.date.timeIntervalSinceReferenceDate
        Circle().fill(stage.status.tone.color(in: palette)).frame(width: 7, height: 7)
          .opacity(0.75 + 0.25 * cos(time * 2 * .pi / 1.6))
      }
      .accessibilityHidden(true)
    } else {
      Circle().fill(stage.status.tone.color(in: palette)).frame(width: 7, height: 7)
        .accessibilityHidden(true)
    }
  }

  private func waveform(time: Double) -> some View {
    Canvas { context, size in
      for (i, bar) in SWTORMotion.bars.enumerated() {
        let factor = time == 0 ? 1 : 0.78 + 0.22 * sin(4 * time + Double(i) * 0.7)
        let h = Double(bar) * factor
        let rect = CGRect(x: Double(i) * (size.width - 2) / 45, y: (size.height - h) / 2, width: 2, height: h)
        context.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(palette.accent.opacity(0.45 + Double(i) / 100)))
      }
    }
  }

  @ViewBuilder
  private func stepMarker(_ state: StepState) -> some View {
    switch state {
    case .done: SWTORIcon("circle-check", 15).foregroundStyle(palette.good)
    case .current: SWTORIcon("circle-dot", 15).foregroundStyle(palette.accent)
    case .pending: SWTORIcon("circle", 15)
    case .failed: Image(systemName: "xmark.circle").foregroundStyle(palette.danger)
    }
  }

  private func progressBar(_ progress: LauncherProgressBlock) -> some View {
    VStack(spacing: 12) {
      HStack {
        if let detail = progress.distinctDetail {
          Text(detail).font(.inter(13)).foregroundStyle(palette.textMuted).lineLimit(1)
            .monospacedDigit().contentTransition(.numericText())
        } else if reducedMotion && progress.fraction == nil {
          Text("Working…").font(.inter(13)).foregroundStyle(palette.textMuted).lineLimit(1)
        }
        Spacer()
        if let fraction = progress.fraction {
          Text(fraction, format: .percent.precision(.fractionLength(0))).font(.inter(15, .medium))
            .monospacedDigit().contentTransition(.numericText(value: fraction))
        }
      }.frame(height: 20)
      if let fraction = progress.fraction {
        let clamped = min(1, max(0, fraction))
        Capsule().fill(.white.opacity(0.16)).frame(height: 6)
          .overlay(alignment: .leading) {
            GeometryReader { proxy in
              Capsule().fill(LinearGradient(colors: [palette.buttonMid, palette.accent],
                                            startPoint: .leading, endPoint: .trailing))
                .frame(width: proxy.size.width * clamped)
                .animation(moving ? .linear(duration: 0.15) : nil, value: clamped)
            }
          }
          .accessibilityElement().accessibilityLabel("Progress").accessibilityValue(Text(clamped, format: .percent))
      } else if reducedMotion {
        Capsule().fill(.white.opacity(0.16)).frame(height: 6)
          .overlay(alignment: .leading) {
            GeometryReader { proxy in
              Capsule().fill(LinearGradient(colors: [palette.buttonMid, palette.accent],
                                            startPoint: .leading, endPoint: .trailing))
                .frame(width: proxy.size.width * 0.35)
                .offset(x: proxy.size.width * 0.15)
            }
          }
          .accessibilityElement().accessibilityLabel("Progress").accessibilityValue("In progress")
      }
    }
  }

  @ViewBuilder
  private var actionBar: some View {
    switch actions.primary.kind {
    case .busy:
      if !showsProgressAboveActionBar, let progress = stage.progress {
        progressBar(progress)
      } else { Color.clear.frame(height: 52) }
    case .button(let title, let icon, _, let enabled, let action):
      VStack(spacing: 12) {
        if let secondary = actions.secondary {
          SWTORFocusableButton(action: secondary.action) {
            HStack(spacing: 6) {
              if secondary.title.hasPrefix("Update to ") { SWTORIcon("download") }
              Text(secondary.title.uppercased())
            }
          }
          .buttonStyle(StageButton(primary: false, moving: moving, focused: buttonFocus == "secondary"))
          .focused($buttonFocus, equals: "secondary")
          .disabled(!secondary.enabled)
        }
        SWTORFocusableButton(action: action) {
          HStack(spacing: 8) {
            if let icon { SWTORIcon(icon.symbolName) }
            Text(title.uppercased())
          }
        }
        .buttonStyle(StageButton(primary: true, moving: moving, focused: buttonFocus == "primary"))
        .focused($buttonFocus, equals: "primary")
        .disabled(!enabled)
      }
    }
  }
}

private struct SessionClock: View {
  let fallbackText: String
  let sessionStart: Date?
  let windowVisible: Bool
  let motion: Animation?

  var body: some View {
    if let sessionStart, windowVisible {
      TimelineView(.periodic(from: sessionStart, by: 1)) { context in
        elapsedLabel(SWTORStage.sessionElapsedText(fallback: fallbackText, start: sessionStart, at: context.date))
      }
    } else {
      elapsedLabel(SWTORStage.sessionElapsedText(fallback: fallbackText, start: sessionStart, at: Date()))
    }
  }

  private func elapsedLabel(_ text: String) -> some View {
    Text(text).font(.inter(22, .medium)).monospacedDigit().tracking(-0.4)
      .lineLimit(1).minimumScaleFactor(0.75).frame(width: 96, alignment: .leading)
      .contentTransition(.numericText()).animation(motion, value: text)
      .accessibilityLabel("Elapsed time").accessibilityValue(text)
  }
}

private struct StageButton: ButtonStyle {
  @Environment(\.isEnabled) private var enabled
  @Environment(\.launcherInteractionBlocked) private var blocked
  @Environment(\.colorSchemeContrast) private var contrast
  let primary: Bool
  let moving: Bool
  let focused: Bool
  private let palette = LauncherPalette.swtor

  func makeBody(configuration: Configuration) -> some View {
    let interactive = enabled && !blocked
    SWTORHoverBox { hovered in
      let hovering = hovered && interactive
      let secondaryFill = Color.white.opacity(hovering ? 0.15 : 0.09)
      let secondaryStroke = Color.white.opacity(contrast == .increased ? (hovering ? 0.55 : 0.45) : (hovering ? 0.34 : 0.22))
      configuration.label.font(.custom(Kit.displayFont, fixedSize: primary ? 20 : 19)).tracking(0.65)
        .lineLimit(1).minimumScaleFactor(0.65).foregroundStyle(.white)
        .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: primary ? 52 : 50)
        .background {
          if primary {
            Capsule().fill(LinearGradient(colors: [palette.buttonTop, palette.buttonMid, palette.buttonBottom],
                                          startPoint: .top, endPoint: .bottom))
              .shadow(color: palette.buttonShadow, radius: 16, y: 6)
          } else { Capsule().fill(secondaryFill) }
        }
        .brightness(primary && hovering ? 0.04 : 0)
        .overlay(Capsule().strokeBorder(primary ? palette.buttonStroke : secondaryStroke))
        .contentShape(Capsule())
        .swtorFocusRing(focused, in: Capsule(), inset: primary ? -3 : 0)
        .scaleEffect(moving && configuration.isPressed ? 0.97 : (primary && moving && hovering ? 1.015 : 1))
        .animation(moving ? .easeOut(duration: 0.13) : nil, value: hovering)
        .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.55)
    }
  }
}
