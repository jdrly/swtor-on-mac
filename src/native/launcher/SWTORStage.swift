import SwiftUI

enum SWTORStageIdentity {
  enum Content: Hashable, Sendable {
    case session
    case pinned
    case heading(String)
  }

  enum ActionBar: Hashable, Sendable {
    case busy
    case button(String)
  }

  static func content(for stage: LauncherStageState) -> Content {
    switch stage.header {
    case .logo:
      stage.session != nil ? .session : .pinned
    case .heading(let title, _):
      .heading(title)
    }
  }

  static func actionBar(for actions: LauncherActionBar) -> ActionBar {
    switch actions.primary.kind {
    case .busy:
      .busy
    case .button(let title, _, _, _, _):
      .button(title)
    }
  }
}

struct SWTORStage: View {
  let stage: LauncherStageState
  let actions: LauncherActionBar
  let moving: Bool
  let compact: Bool
  private let palette = LauncherPalette.swtor

  private var motion: Animation? { moving ? .easeInOut(duration: 0.22) : nil }
  private var reveal: AnyTransition { moving ? .opacity.combined(with: .offset(y: 5)) : .identity }
  private var contentID: SWTORStageIdentity.Content { SWTORStageIdentity.content(for: stage) }
  private var actionBarID: SWTORStageIdentity.ActionBar { SWTORStageIdentity.actionBar(for: actions) }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 8) {
        marker
        Text(stage.status.label.uppercased()).font(.custom(Kit.displayFont, fixedSize: 15)).tracking(1.7)
      }
      .id(stage.status.label).transition(.opacity)
      .frame(height: 26).padding(.top, compact ? 4 : 18)
      .accessibilityElement(children: .combine).accessibilityLabel(stage.status.label)
      .animation(motion, value: stage.status.label)
      if let logo = Kit.art(LauncherProfile.swtor.artwork.logoResource) {
        Image(nsImage: logo).resizable().scaledToFit()
          .frame(width: 364, height: compact ? 80 : 104, alignment: .leading)
          .padding(.top, compact ? 8 : 22).accessibilityHidden(true)
      }
      content.id(contentID).transition(reveal)
      if let progress = stage.progress {
        progressBar(progress).padding(.bottom, 20).transition(reveal)
      }
      actionBar.frame(height: actions.secondary == nil ? 52 : 114)
        .id(actionBarID).transition(reveal)
    }
    .animation(motion, value: contentID)
    .animation(motion, value: actionBarID)
    .animation(motion, value: actions.secondary?.title)
    .animation(motion, value: stage.progress != nil)
    .animation(motion, value: stage.progress?.steps)
  }

  @ViewBuilder
  private var content: some View {
    switch stage.header {
    case .logo:
      if let session = stage.session {
        HStack(spacing: 16) {
          Text(session.elapsedText).font(.inter(22, .medium)).monospacedDigit().tracking(-0.4)
            .lineLimit(1).minimumScaleFactor(0.75).frame(width: 96, alignment: .leading)
            .contentTransition(.numericText()).animation(motion, value: session.elapsedText)
            .accessibilityLabel("Elapsed time").accessibilityValue(session.elapsedText)
          TimelineView(.animation(minimumInterval: 1 / 24, paused: !moving)) { context in
            waveform(time: moving ? context.date.timeIntervalSinceReferenceDate : 0)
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
    let spinner = stage.status.indicator == .spinner
    if SWTORMotion.statusMarkerAnimates(status: stage.status, hasSession: stage.session != nil) {
      let active = SWTORMotion.statusTimelineActive(status: stage.status, hasSession: stage.session != nil, moving: moving)
      TimelineView(.animation(minimumInterval: 1 / 24, paused: !active)) { context in
        let time = active ? context.date.timeIntervalSinceReferenceDate : 0
        if spinner {
          SWTORIcon("loader-circle", 15).foregroundStyle(palette.accent)
            .rotationEffect(.degrees(time.truncatingRemainder(dividingBy: 1) * 360))
        } else {
          Circle().fill(stage.status.tone.color(in: palette)).frame(width: 7, height: 7)
            .opacity(active ? 0.75 + 0.25 * cos(time * 2 * .pi / 1.6) : 1)
        }
      }.accessibilityHidden(true)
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
        }
        Spacer()
        if let fraction = progress.fraction {
          Text(fraction, format: .percent.precision(.fractionLength(0))).font(.inter(15, .medium))
            .monospacedDigit().contentTransition(.numericText(value: fraction))
        }
      }.frame(height: 20)
      if let fraction = progress.fraction {
        Capsule().fill(.white.opacity(0.16)).frame(height: 6)
          .overlay(alignment: .leading) {
            GeometryReader { proxy in
              Capsule().fill(LinearGradient(colors: [palette.buttonMid, palette.accent],
                                            startPoint: .leading, endPoint: .trailing))
                .frame(width: proxy.size.width * fraction)
            }
          }
          .accessibilityElement().accessibilityLabel("Progress").accessibilityValue(Text(fraction, format: .percent))
      }
    }
    .animation(moving ? .linear(duration: 0.15) : nil, value: progress.fraction)
  }

  @ViewBuilder
  private var actionBar: some View {
    switch actions.primary.kind {
    case .busy:
      Color.clear.frame(height: 52)
    case .button(let title, let icon, _, let enabled, let action):
      VStack(spacing: 12) {
        if let secondary = actions.secondary {
          SWTORFocusableButton(action: secondary.action) {
            HStack(spacing: 6) {
              if secondary.title.hasPrefix("Update to ") { SWTORIcon("download") }
              Text(secondary.title.uppercased())
            }
          }
          .buttonStyle(StageButton(primary: false, moving: moving)).disabled(!secondary.enabled)
          .transition(reveal)
        }
        SWTORFocusableButton(action: action) {
          HStack(spacing: 8) {
            if let icon { SWTORIcon(icon.symbolName) }
            Text(title.uppercased())
          }
        }
        .buttonStyle(StageButton(primary: true, moving: moving))
        .disabled(!enabled)
      }
    }
  }
}

private struct StageButton: ButtonStyle {
  let primary: Bool
  let moving: Bool

  func makeBody(configuration: Configuration) -> some View {
    Content(configuration: configuration, primary: primary, moving: moving)
  }

  private struct Content: View {
    let configuration: Configuration
    let primary: Bool
    let moving: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hovered = false
    private let palette = LauncherPalette.swtor

    var body: some View {
      let activeHover = hovered && enabled
      let scale: CGFloat = !moving ? 1 : configuration.isPressed ? 0.97 : primary && activeHover ? 1.015 : 1
      let secondaryFill = activeHover ? 0.14 : 0.09
      let secondaryStroke = contrast == .increased ? 0.45 : activeHover ? 0.32 : 0.22
      configuration.label.font(.custom(Kit.displayFont, fixedSize: primary ? 20 : 19)).tracking(0.65)
        .lineLimit(1).minimumScaleFactor(0.65).foregroundStyle(.white)
        .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: primary ? 52 : 50)
        .background {
          if primary {
            Capsule().fill(LinearGradient(colors: [palette.buttonTop, palette.buttonMid, palette.buttonBottom],
                                          startPoint: .top, endPoint: .bottom))
              .shadow(color: palette.buttonShadow, radius: 16, y: 6)
          } else {
            Capsule().fill(.white.opacity(secondaryFill))
          }
        }
        .overlay(Capsule().strokeBorder(primary ? palette.buttonStroke : .white.opacity(secondaryStroke)))
        .contentShape(Capsule())
        .scaleEffect(scale)
        .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.55)
        .onHover { hovered = enabled && $0 }
        .onChange(of: enabled) { _, isEnabled in
          if !isEnabled { hovered = false }
        }
        .animation(moving ? .easeOut(duration: 0.13) : nil, value: activeHover)
    }
  }
}
