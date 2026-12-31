import SwiftUI

final class Feedback: ObservableObject {
  static let shared = Feedback()
  @Published var escaped = false
  @Published var percent = 0
  @Published var keyboard = false
  @Published var volume = false
  @Published var apps: [String] = []
  @Published var top = true
  private var icons: [String: NSImage] = [:]
  func prepare(_ paths: [String]) {
    let used = Set(paths.filter { !$0.isEmpty })
    icons = icons.filter { used.contains($0.key) }
    for path in used where icons[path] == nil {
      let source = NSWorkspace.shared.icon(forFile: path)
      let size = NSSize(width: 64, height: 64)
      let image = NSImage(size: size)
      image.lockFocus()
      source.draw(in: NSRect(origin: .zero, size: size))
      image.unlockFocus()
      icons[path] = image
    }
  }
  func icon(_ path: String) -> NSImage { icons[path] ?? NSWorkspace.shared.icon(forFile: path) }
  @Published var index = 0
  @Published var position: Float = 0
  @Published var style = StripStyle()
  func hover(_ x: Float, index: Int) {
    let next = min(Float(index) + 0.5, max(Float(index) - 0.5, x))
    if abs(position - next) > 0.005 { position = next }
  }
  private var dismissal: Timer?
  private lazy var panel: NSPanel = {
    let p = NSPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    p.level = .statusBar
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
    p.isOpaque = false
    p.backgroundColor = .clear
    p.hidesOnDeactivate = false
    p.ignoresMouseEvents = true
    p.isReleasedWhenClosed = false
    let content = NSHostingView(rootView: FeedbackView(hud: self))
    if #available(macOS 26.0, *) {
      let glass = NSGlassEffectView()
      glass.style = .clear
      glass.cornerRadius = 26
      glass.contentView = content
      p.contentView = glass
    } else {
      let effect = NSVisualEffectView()
      effect.material = .hudWindow
      effect.blendingMode = .behindWindow
      effect.state = .active
      effect.wantsLayer = true
      effect.layer?.cornerRadius = 26
      effect.layer?.masksToBounds = true
      content.frame = effect.bounds
      content.autoresizingMask = [.width, .height]
      effect.addSubview(content)
      p.contentView = effect
    }
    return p
  }()
  func hide() {
    dismissal?.invalidate()
    dismissal = nil
    if panel.isVisible { panel.orderOut(nil) }
  }
  private func present(top: Bool, size: NSSize) {
    guard
      let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
        ?? NSScreen.main
    else { return }
    let frame = screen.visibleFrame
    let rect = NSRect(
      x: frame.midX - size.width / 2, y: top ? frame.maxY - size.height - 24 : frame.minY + 40,
      width: size.width, height: size.height)
    if panel.frame != rect { panel.setFrame(rect, display: true) }
    if !panel.isVisible { panel.orderFrontRegardless() }
  }
  func show(volume: Bool, value: Float, keyboard: Bool = false) {
    if self.keyboard != keyboard { self.keyboard = keyboard }
    if escaped { escaped = false }
    if !apps.isEmpty { apps = [] }
    if self.volume != volume { self.volume = volume }
    let next = Int((min(1, max(0, value)) * 100).rounded())
    if percent != next { percent = next }
    if let dismissal, dismissal.isValid, panel.isVisible && panel.frame.width == 310 {
      dismissal.fireDate = Date().addingTimeInterval(0.95)
      return
    }
    present(top: true, size: NSSize(width: 310, height: 58))
    dismissal?.invalidate()
    dismissal = Timer.scheduledTimer(withTimeInterval: 0.95, repeats: false) { [weak self] _ in
      self?.hide()
    }
  }
  func cancelled() {
    dismissal?.invalidate()
    escaped = true
    present(top: true, size: NSSize(width: 218, height: 52))
    dismissal = Timer.scheduledTimer(withTimeInterval: 0.65, repeats: false) { [weak self] _ in
      self?.hide()
    }
  }
  func choose(_ paths: [String], _ selected: Int, top: Bool, style: StripStyle) {
    dismissal?.invalidate()
    if escaped {
      escaped = false
      apps = []
    }

    if panel.isVisible && self.top == top && apps == paths {
      index = selected
      return
    }
    self.top = top
    self.style = style
    apps = paths
    index = selected
    present(
      top: top,
      size: NSSize(
        width: CGFloat(paths.count) * (style.size + style.spacing) + 24, height: style.size + 70))
  }
}

struct FeedbackView: View {
  @ObservedObject var hud: Feedback
  @Environment(\.accessibilityReduceMotion) var reduceMotion
  var body: some View {
    Group {
      if hud.escaped {
        Label("Selection cancelled", systemImage: "xmark.circle.fill").font(.headline)
      } else if hud.apps.isEmpty {
        HStack(spacing: 14) {
          Image(
            systemName: hud.keyboard
              ? "keyboard.fill"
              : hud.volume
                ? (hud.percent == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill") : "sun.max.fill"
          ).font(.title2).frame(width: 26)
          GeometryReader { geo in
            Capsule().fill(.primary.opacity(0.24)).overlay(alignment: .leading) {
              Capsule().fill(.primary).frame(width: geo.size.width * CGFloat(hud.percent) / 100)
            }
          }.frame(height: 7).animation(
            reduceMotion ? nil : .linear(duration: 0.075), value: hud.percent)
          Text("\(hud.percent)%").monospacedDigit().frame(width: 44)
        }.padding(.horizontal, 18)
      } else {
        HStack(spacing: 4) {
          ForEach(hud.apps.indices, id: \.self) { i in
            let distance = abs(Double(i) - Double(hud.position))
            let focus = reduceMotion ? 0.0 : max(0, 1 - distance / 1.4)
            let path = hud.apps[i]
            VStack(spacing: 4) {
              if path.isEmpty {
                Image(systemName: "minus.circle").font(.title).frame(height: hud.style.size)
              } else {
                Image(nsImage: hud.icon(path)).resizable().frame(
                  width: hud.style.size, height: hud.style.size)
              }
              Text(
                path.isEmpty
                  ? "Empty" : URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
              ).lineLimit(1).truncationMode(.middle).font(.subheadline.weight(.medium)).frame(
                width: hud.style.size + hud.style.spacing - 10)
            }.frame(minWidth: 0, maxWidth: .infinity).scaleEffect(1 + 0.14 * focus)
              .offset(y: (hud.top ? 1 : -1) * focus * 8)
              .animation(
                reduceMotion ? nil : .interactiveSpring(response: 0.115, dampingFraction: 0.94),
                value: hud.position
              )
              .frame(maxWidth: .infinity, maxHeight: .infinity).background(
                i == hud.index ? Color.primary.opacity(0.12) : .clear,
                in: RoundedRectangle(cornerRadius: 16))
          }
        }.padding(12)
      }
    }.frame(maxWidth: .infinity, maxHeight: .infinity).foregroundStyle(.primary)
      .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
  }
}
