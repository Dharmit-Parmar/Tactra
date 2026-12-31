import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
  func applicationDidFinishLaunching(_ notification: Notification) {
    Updates.shared.start()
    if let url = Bundle.main.url(forResource: "Tactra", withExtension: "icns"),
      let icon = NSImage(contentsOf: url)
    {
      NSApp.applicationIconImage = icon
      NSApp.dockTile.display()
    }
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

@main struct Tactra: App {
  @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
  @StateObject var store = Store()
  @Environment(\.openWindow) var openWindow
  var body: some Scene {
    Window("Tactra", id: "main") {
      Group {
        if store.editorVisible {
          Editor(s: store)
        } else {
          Color.clear.frame(width: 857, height: 658)
        }
      }
      .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) {
        note in
        if (note.object as? NSWindow)?.title == "Tactra" { store.editorVisible = false }
      }
      .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) {
        note in
        if (note.object as? NSWindow)?.title == "Tactra", !store.editorVisible {
          store.editorVisible = true
          Updates.shared.opened()
        }
      }
      .onAppear {
        store.editorVisible = true
        DispatchQueue.main.async {
          store.startTest()
          Updates.shared.opened()
          NSApp.windows.first(where: { $0.title == "Tactra" })?.makeKeyAndOrderFront(nil)
        }
      }
      .onDisappear {
        if store.teaching {
          store.teaching = false
          store.configure()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
          malloc_zone_pressure_relief(nil, 0)
        }
      }
    }.windowResizability(.contentSize)
    MenuBarExtra {
      Button("Open Tactra") {
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
      }
      Button(store.enabled ? "Pause gestures" : "Enable gestures") {
        store.enabled.toggle()
        store.teaching = false
        store.configure()
      }
      Divider()
      Button("Quit Tactra") { NSApp.terminate(nil) }.keyboardShortcut("q")
    } label: {
      Image(nsImage: Self.trayIcon).accessibilityLabel("Tactra")
    }
  }
  private static let trayIcon: NSImage = {
    let icon = NSImage(named: "Tactra") ?? NSApp.applicationIconImage!
    let image = NSImage(size: NSSize(width: 22, height: 22), flipped: false) { rect in
      icon.draw(in: rect)
      return true
    }
    image.isTemplate = false
    return image
  }()
}

private struct GestureMark: View, Equatable {
  let trace: Trace
  var body: some View {
    Canvas { context, size in
      var path = Path()
      for i in 0..<trace.count {
        let point = CGPoint(x: CGFloat(trace.xy[2 * i]), y: CGFloat(trace.xy[2 * i + 1]))
        if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
      }
      let bounds = path.boundingRect
      let scale = min(
        (size.width - 6) / max(bounds.width, 0.1), (size.height - 6) / max(bounds.height, 0.1))
      let transform = CGAffineTransform(translationX: size.width / 2, y: size.height / 2).scaledBy(
        x: scale, y: scale
      ).translatedBy(x: -bounds.midX, y: -bounds.midY)
      let line = path.applying(transform)
      context.stroke(
        line, with: .foreground, style: .init(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
      if let end = line.currentPoint {
        context.fill(
          Path(ellipseIn: CGRect(x: end.x - 2.5, y: end.y - 2.5, width: 5, height: 5)),
          with: .foreground)
      }
    }.frame(width: 30, height: 26)
  }
}

extension Regions {
  func frames(_ size: CGSize) -> [String: CGRect] {
    let w = size.width
    let h = size.height
    let l = w * CGFloat(left)
    let r = w * CGFloat(right)
    let t = h * CGFloat(top)
    let b = h * CGFloat(bottom)
    return [
      "Left": CGRect(x: 0, y: 0, width: l, height: h),
      "Right": CGRect(x: w - r, y: 0, width: r, height: h),
      "Top": CGRect(x: l, y: 0, width: w - l - r, height: t),
      "Bottom": CGRect(x: l, y: h - b, width: w - l - r, height: b),
      "Center": CGRect(x: l, y: t, width: w - l - r, height: h - t - b),
    ]
  }
}

struct Ink: View {
  var regions: Regions
  var trace: Trace
  var zone: String
  var body: some View {
    Canvas { c, size in
      let w = size.width
      let h = size.height
      let zones = regions.frames(size)
      if let rect = zones[zone] { c.fill(Path(rect), with: .color(.mint.opacity(0.17))) }
      for x in stride(from: CGFloat(12), to: w, by: 22) {
        for y in stride(from: CGFloat(12), to: h, by: 22) {
          c.fill(
            Path(ellipseIn: .init(x: x, y: y, width: 2, height: 2)),
            with: .color(.white.opacity(0.22)))
        }
      }
      var line = Path()
      for i in 0..<trace.count {
        let p = CGPoint(x: CGFloat(trace.xy[i * 2]) * w, y: CGFloat(trace.xy[i * 2 + 1]) * h)
        if i == 0 {
          line.move(to: p)
          c.stroke(
            Path(ellipseIn: .init(x: p.x - 8, y: p.y - 8, width: 16, height: 16)),
            with: .color(.white), lineWidth: 2)
        } else {
          line.addLine(to: p)
        }
      }
      c.stroke(
        line, with: .color(.black.opacity(0.16)),
        style: .init(lineWidth: 8, lineCap: .round, lineJoin: .round))
      c.stroke(
        line,
        with: .linearGradient(
          .init(colors: [.white, Color(red: 0.45, green: 1, blue: 0.96)]), startPoint: .zero,
          endPoint: .init(x: w, y: h)),
        style: .init(lineWidth: 5.5, lineCap: .round, lineJoin: .round))
      if let p = line.currentPoint {
        c.fill(
          Path(ellipseIn: .init(x: p.x - 5, y: p.y - 5, width: 10, height: 10)),
          with: .color(.white))
      }
    }.background(PadBackground())
  }
}

private struct PadBackground: View {
  var body: some View {
    LinearGradient(
      colors: [
        Color(red: 0.10, green: 0.19, blue: 0.29), Color(red: 0.09, green: 0.28, blue: 0.34),
      ], startPoint: .topLeading, endPoint: .bottomTrailing
    )
    .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.14)))
  }
}

extension View {
  @ViewBuilder fileprivate func primaryAction() -> some View {
    if #available(macOS 26, *) {
      buttonStyle(.glassProminent)
    } else {
      buttonStyle(.borderedProminent)
    }
  }

  @ViewBuilder fileprivate func sidebarGlass() -> some View {
    let shape = RoundedRectangle(cornerRadius: 22)
    if #available(macOS 26, *) {
      background { Color.clear.glassEffect(.regular, in: shape) }
    } else {
      background(.regularMaterial, in: shape)
    }
  }
}

private struct ActionIcon: View, Equatable {
  let action: String
  let app: String
  private var symbol: String {
    switch action {
    case "Volume up": return "speaker.wave.3.fill"
    case "Volume down": return "speaker.wave.1.fill"
    case "Mute": return "speaker.slash.fill"
    case "Brightness up": return "sun.max.fill"
    case "Brightness down": return "sun.min.fill"
    case "Play or pause": return "playpause.fill"
    case "Next track": return "forward.fill"
    case "Previous track": return "backward.fill"
    case "Open app": return "square.grid.2x2.fill"
    default: return "hand.draw.fill"
    }
  }
  var body: some View {
    if action == "Open app" && !app.isEmpty {
      Image(nsImage: NSWorkspace.shared.icon(forFile: app)).resizable().frame(width: 34, height: 34)
    } else {
      let tint: Color =
        action.hasPrefix("Brightness")
        ? .orange : action.contains("track") || action == "Play or pause" ? .pink : .blue
      Image(systemName: symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(.white)
        .frame(width: 30, height: 30).background(
          tint.gradient, in: RoundedRectangle(cornerRadius: 8)
        )
        .frame(width: 34, height: 34)
    }
  }
}

struct Editor: View {
  @ObservedObject var s: Store
  @ObservedObject private var updates = Updates.shared
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityReduceTransparency) private var opaque
  var existing: Bool { s.rules.contains { $0.id == s.draft.id } }
  private var paper: Color { Color(nsColor: .controlBackgroundColor) }
  var body: some View {
    HStack(spacing: 0) {
      sidebar.frame(width: 236).sidebarGlass()
        .overlay(
          RoundedRectangle(cornerRadius: 22).strokeBorder(.primary.opacity(0.08)).allowsHitTesting(
            false)
        )
        .padding(8)
      Spacer().frame(width: 1)
      Group {
        if s.page == "Gestures" { gestureEditor } else { preferences }
      }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: s.page)
        .padding(.horizontal, 28).padding(.vertical, 24).frame(width: 604)
    }.frame(height: 658)
      .background {
        if !opaque {
          RadialGradient(
            colors: [.teal.opacity(0.14), .clear], center: .topLeading, startRadius: 0,
            endRadius: 460)
        }
      }
      .background(.regularMaterial)
  }

  private var gestureEditor: some View {
    VStack(alignment: .leading, spacing: 14) {
      heading
      VStack(alignment: .leading, spacing: 9) {
        trackpad.frame(height: 260)
        Label(
          s.message,
          systemImage: s.teaching
            ? "record.circle" : s.missed == nil ? "info.circle" : "exclamationmark.circle"
        )
        .foregroundStyle(.secondary).lineLimit(2).frame(height: 32, alignment: .leading).help(
          s.message)
      }
      settings
      HStack {
        if existing {
          Button(role: .destructive) {
            s.deleting = true
          } label: {
            Label("Delete", systemImage: "trash")
          }
          .buttonStyle(.borderless).confirmationDialog(
            "Delete this gesture?", isPresented: $s.deleting
          ) {
            Button("Delete", role: .destructive) { s.save(delete: true) }
          }
        }
        Spacer()
        Button("Save gesture") { s.save() }.primaryAction().controlSize(.large)
          .keyboardShortcut("s").disabled(!s.draft.valid || s.teaching)
      }

    }
  }

  private var sidebar: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 9) {
        Image(nsImage: NSImage(named: "Tactra") ?? NSApp.applicationIconImage).resizable().frame(
          width: 38, height: 38
        )
        .accessibilityHidden(true)
        Text("Tactra").font(.title2.weight(.semibold))
        Spacer()
        Toggle("Enable gestures", isOn: $s.enabled).labelsHidden().toggleStyle(.switch)
          .help("Enable or pause gestures").onChange(of: s.enabled) { _, _ in s.configure() }
      }.padding(.horizontal, 6)
      VStack(spacing: 3) {
        nav("App strips", "rectangle.split.3x1", .indigo)
        nav("Volume", "speaker.wave.2.fill", .blue)
        nav("Brightness", "sun.max.fill", .orange)
        nav("Keyboard lights", "keyboard.fill", .purple)
      }
      Divider()
      HStack {
        Text("My gestures").font(.headline).foregroundStyle(.secondary)
        Spacer()
        Button {
          s.page = "Gestures"
          s.select(Rule())
        } label: {
          Label("New gesture", systemImage: "plus.circle.fill").labelStyle(.iconOnly).font(.title3)
        }
        .buttonStyle(.borderless).help("New gesture (⌘N)").keyboardShortcut("n")
      }.padding(.horizontal, 8).padding(.top, 8)
      ScrollView {
        LazyVStack(spacing: 4) {
          ForEach(
            s.rules.filter { !$0.action.hasPrefix("Volume") && !$0.action.hasPrefix("Brightness") }
          ) { rule in
            let selected = s.page == "Gestures" && rule.id == s.draft.id
            Button {
              s.page = "Gestures"
              s.select(rule)
            } label: {
              HStack(spacing: 9) {
                ActionIcon(action: rule.action, app: rule.app).equatable().accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                  Text(rule.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                  Text(
                    "\(rule.zone) · \(rule.trace.fingers) finger\(rule.trace.fingers == 1 ? "" : "s")"
                  ).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                GestureMark(trace: rule.trace).equatable().foregroundStyle(
                  selected ? Color.accentColor : Color.secondary
                ).accessibilityHidden(true)
              }.padding(.horizontal, 8).padding(.vertical, 6).background(
                selected ? Color.accentColor.opacity(scheme == .dark ? 0.32 : 0.16) : .clear,
                in: RoundedRectangle(cornerRadius: 12)
              )
              .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : []).help(
              rule.name)
          }
          if s.rules.isEmpty {
            Button("Create a gesture") { s.select(Rule()) }
          }
        }
      }
      Divider()
      nav(
        "Updates", "arrow.triangle.2.circlepath",
        updates.available == nil ? .secondary : .accentColor)
      nav("General", "gearshape.fill", .secondary)
        .keyboardShortcut(",", modifiers: .command)
    }.padding(.horizontal, 12).padding(.vertical, 16)
  }

  private func nav(_ name: String, _ icon: String, _ color: Color) -> some View {
    Button {
      if s.teaching {
        s.teaching = false
        s.configure()
      }
      if name == "Keyboard lights" { s.keyboardLevel = Levels.keyboard(0) }
      s.page = name
    } label: {
      HStack(spacing: 10) {
        Image(systemName: icon).font(.title3).foregroundStyle(color).frame(width: 24)
        Text(name).fontWeight(s.page == name ? .semibold : .regular)
        Spacer()
        if name == "Updates", updates.available != nil {
          Text("New").font(.caption.bold()).foregroundStyle(.white).padding(.horizontal, 8).padding(
            .vertical, 3
          ).background(Color.accentColor, in: Capsule())
        }
      }.padding(10).background(
        s.page == name ? Color.accentColor.opacity(0.17) : Color.clear,
        in: RoundedRectangle(cornerRadius: 10)
      ).contentShape(Rectangle()).animation(
        reduceMotion ? nil : .easeOut(duration: 0.14), value: s.page)
    }.buttonStyle(.plain).accessibilityAddTraits(s.page == name ? .isSelected : [])
  }

  private var preferences: some View {
    VStack(alignment: .leading, spacing: 20) {
      Text(s.page).font(.system(size: 23, weight: .semibold))
      if s.page == "Updates" {
        settingsGroup {
          HStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 4) {
              Text("Tactra").font(.title2.weight(.semibold))
              Text("Installed build · " + updates.installed.prefix(7)).foregroundStyle(.secondary)
            }
            Spacer()

          }
          Divider()
          Text(updates.status).font(.headline).fixedSize(horizontal: false, vertical: true)
          if updates.total > 0 { TransferMeter(bytes: updates.received, total: updates.total) }
          HStack {
            Button("Check for Updates") { updates.run() }
            Spacer()
            Button("Update the App") { updates.run(.install) }
              .primaryAction().disabled(updates.available == nil || s.teaching || s.keyDown)
          }.disabled(updates.busy)
        }
        Text(
          "Tactra checks GitHub when you open the app or reconnect. Updates download a published release and restart Tactra. Save any gesture edits first."
        ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        settingsGroup {
          HStack {
            Text("Version history").font(.headline)
            Spacer()
            Button(updates.versions.isEmpty ? "Load Versions" : "Refresh") {
              updates.run(.versions)
            }
          }
          Text("Rollback starts at 92c6ca1, the first build with in-app updates.").font(.callout).foregroundStyle(.secondary)
          if !updates.versions.isEmpty {
            Picker("Build", selection: $updates.selected) {
              ForEach(updates.versions, id: \.self) { line in
                let id = String(line.prefix(40))
                let date = String(line.dropFirst(41).prefix(10))
                let suffix = id == updates.installed ? " · Installed" : ""
                Text("\(date) · \(id.prefix(7))\(suffix)").tag(id)
              }
            }.frame(maxWidth: 490)
            Text(
              "Installing a version replaces this copy of Tactra. Your preferences are shared across versions."
            ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button(updates.rollingBack ? "Roll Back to Selected Version" : "Install Selected Version") { updates.run(.history) }.disabled(
              s.keyDown || s.teaching || updates.selected.isEmpty || updates.selected == updates.installed)
          }
        }.disabled(updates.busy)
        Link(
          "View changes on GitHub",
          destination: URL(string: "https://github.com/Dharmit-Parmar/Tactra/commits/main/")!)
      } else if s.page == "General" {
        settingsGroup {
          Picker("Modifier", selection: $s.modifier) {
            ForEach(Store.keys.keys.sorted(), id: \.self) { Text($0) }
          }.frame(maxWidth: 320)
          Divider()
          Toggle("Pause pointer while drawing", isOn: $s.pausePointer)
          Text(
            "Turn this off to keep moving the pointer while holding the modifier. Click-drags cancel the gesture."
          ).font(.subheadline).foregroundStyle(.secondary)
        }
        settingsGroup {
          VStack(spacing: 5) {
            Text("Match tolerance").fontWeight(.medium).frame(
              maxWidth: .infinity, alignment: .leading)
            Slider(value: $s.tolerance, in: 0.07...0.2).accessibilityLabel("Match tolerance")
            HStack {
              Text("Strict")
              Spacer()
              Text("Relaxed")
            }.font(.caption).foregroundStyle(.secondary)
          }
          Divider()
          feel("Gestures", "Haptics on gesture match")
        }
        settingsGroup {
          HStack {
            Label("Accessibility", systemImage: "hand.raised").font(.headline)
            Spacer()
            Text(s.trusted ? "Allowed" : "Off").foregroundStyle(.secondary)
            Button("Open Accessibility Settings…") { s.requestAccess() }
          }
          if !s.trusted {
            Label("Foreground only", systemImage: "lock.fill").font(.headline)
            Text("Allow Accessibility to use gestures in other apps and control media.").font(
              .subheadline
            ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

          } else if s.localOnly {
            Button("Retry background control") { s.refreshAccess() }
          } else {
            Label(
              s.enabled || s.teaching ? "Background control active" : "Gestures paused",
              systemImage: s.enabled || s.teaching ? "checkmark.circle.fill" : "pause.circle.fill"
            )
            .symbolRenderingMode(.multicolor).font(.subheadline).help("Accessibility allowed")
          }
        }
      } else if s.page == "Keyboard lights" {
        if let level = s.keyboardLevel {
          settingsGroup {
            HStack {
              Label("Backlight", systemImage: "keyboard.fill")
              Slider(
                value: Binding(
                  get: { s.keyboardLevel ?? level },
                  set: { s.adjustKeyboard($0 - (s.keyboardLevel ?? level)) }), in: 0...1
              ).accessibilityLabel("Keyboard backlight")
              Text(level, format: .percent.precision(.fractionLength(0))).monospacedDigit().frame(
                width: 52)
            }
            Divider()
            if Levels.suppressed {
              Text("The backlight is off. Slide up to turn it on.").foregroundStyle(.secondary)
            }
            Toggle(
              "Slide on the \(s.side("Brightness").lowercased()) edge", isOn: $s.keyboardGesture)
          }
          if s.keyboardGesture {
            fingerPicker(
              Binding(get: { s.keyboardCount }, set: { s.keyboardChoice = $0 }),
              reserved: s.fingers("Brightness"))
            Text(
              "Display brightness uses \(s.fingers("Brightness")) \(s.fingers("Brightness") == 1 ? "finger" : "fingers") on this edge."
            ).foregroundStyle(.secondary)
            map(s.side("Brightness"))
            settingsGroup {
              speedSlider("Sensitivity", icon: "keyboard.fill", value: $s.keyboardSpeed)
              Divider()
              feel(s.page, "Haptics while adjusting keyboard lights")
            }
          }
        } else {
          Text("Keyboard backlight unavailable on this Mac.")
        }
      } else if s.page == "App strips" {
        stripEditor
      } else {
        levelEditor
      }
      Spacer(minLength: 0)
    }.toggleStyle(.switch)
  }

  private func settingsGroup<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 13, content: content).padding(16).frame(
      maxWidth: .infinity, alignment: .leading
    )
    .background(paper.opacity(opaque ? 1 : 0.75), in: RoundedRectangle(cornerRadius: 16))
  }

  private func feel(_ feature: String, _ title: String) -> some View {
    Toggle(
      title,
      isOn: Binding(
        get: { s.haptics.contains(feature) },
        set: { on in
          if on {
            s.haptics.insert(feature)
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
          } else {
            s.haptics.remove(feature)
          }
        }))
  }

  private func area(_ edge: String, _ value: Binding<Float>) -> some View {
    HStack {
      Text(edge == "Left" || edge == "Right" ? "Edge width" : "Strip depth")
      Slider(value: value, in: 0.08...0.32, step: 0.01).accessibilityLabel(edge + " region size")
      Text("\(Int((value.wrappedValue*100).rounded()))%").monospacedDigit().frame(width: 42)
    }
  }

  private func map(_ edge: String) -> some View {
    GeometryReader { geo in
      let frames = s.regions.frames(geo.size)
      ZStack {
        PadBackground()
        ForEach(["Top", "Bottom", "Left", "Right", "Center"], id: \.self) { name in
          let rect = frames[name]!
          let selected = name == edge
          let count = name == "Top" ? s.strips[0].count : name == "Bottom" ? s.strips[1].count : 1
          HStack(spacing: 0) {
            ForEach(0..<max(1, count), id: \.self) { i in
              ZStack {
                Rectangle().fill(selected ? Color.mint.opacity(0.36) : .clear)
                Rectangle().strokeBorder(.white.opacity(selected ? 0.75 : 0.23), lineWidth: 1)
                if name == "Center" {
                  Label(
                    s.page == "App strips" ? "Move here to cancel" : "Draw here",
                    systemImage: s.page == "App strips" ? "xmark.circle" : "hand.draw")
                } else if selected && s.page == "App strips" && count > 0 {
                  let path = s.strips[s.stripRow].apps[i]
                  if path.isEmpty {
                    Text("\(i+1)")
                  } else {
                    let side = min(32, rect.height - 3)
                    Image(nsImage: Feedback.shared.icon(path)).resizable().frame(
                      width: side, height: side)
                  }
                } else if selected && s.page != "App strips" {
                  Image(systemName: "arrow.up.and.down").font(.title)
                }
              }.frame(maxWidth: .infinity)
            }
          }.frame(width: rect.width, height: rect.height).position(x: rect.midX, y: rect.midY)
        }
      }.foregroundStyle(.white).clipShape(RoundedRectangle(cornerRadius: 18))
    }.frame(height: 198).accessibilityElement(children: .ignore).accessibilityLabel(
      "Trackpad map, \(edge) edge selected")
  }

  private func fingerPicker(_ count: Binding<Int>, reserved: Int = 0) -> some View {
    Picker("Fingers", selection: count) {
      ForEach(1...3, id: \.self) { n in Text("\(n)").tag(n).disabled(n == reserved) }
    }.pickerStyle(.segmented).frame(width: 200)
  }

  private var levelEditor: some View {
    let volume = s.page == "Volume"
    let edge = s.side(s.page)
    let speed = volume ? $s.volumeSpeed : $s.brightnessSpeed
    return VStack(alignment: .leading, spacing: 18) {
      Text(
        "Hold \(s.modifier) and slide along the \(edge.lowercased()) edge. Move up to increase or down to decrease."
      ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      HStack {
        Picker(
          "Edge",
          selection: Binding(
            get: { edge }, set: { s.route(s.page, to: $0, count: s.fingers(s.page)) })
        ) {
          Text("Left").tag("Left")
          Text("Right").tag("Right")
        }.pickerStyle(.segmented).frame(width: 228)
        Spacer()
        fingerPicker(
          Binding(get: { s.fingers(s.page) }, set: { s.route(s.page, to: edge, count: $0) }))
      }
      if !s.routingError.isEmpty { Text(s.routingError).foregroundStyle(.red) }
      map(edge)
      settingsGroup {
        speedSlider(
          "Sensitivity", icon: volume ? "speaker.wave.2.fill" : "sun.max.fill", value: speed)
        Divider()
        area(edge, edge == "Left" ? $s.regions.left : $s.regions.right)
        Divider()
        feel(s.page, "Haptics while adjusting \(s.page.lowercased())")
      }
      HStack {
        Menu("Edit assignments") {
          ForEach(s.rules.filter { $0.action.hasPrefix(s.page) }) { rule in
            Button(rule.name) {
              s.select(rule)
              s.page = "Gestures"
            }
          }
        }.fixedSize()
        Spacer()
        Button("Reset speed and width") {
          speed.wrappedValue = 1
          if edge == "Left" { s.regions.left = 0.2 } else { s.regions.right = 0.2 }
        }
      }
    }
  }

  private var stripEditor: some View {
    let row = s.stripRow
    let edge = row == 0 ? "Top" : "Bottom"
    return VStack(alignment: .leading, spacing: 14) {
      HStack {
        Picker("Edge", selection: $s.stripRow) {
          Text("Top").tag(0)
          Text("Bottom").tag(1)
        }.labelsHidden().pickerStyle(.segmented).frame(width: 232)
        Spacer()
        Picker("Sections", selection: $s.strips[row].count) {
          Text("Off").tag(0)
          ForEach(1...8, id: \.self) { Text("\($0)") }
        }.frame(width: 168)
      }
      if s.strips[row].count > 0 {
        Text(
          "Hold \(s.modifier), slide across the \(edge.lowercased()) strip and lift to open. Move into the center to cancel."
        ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        HStack {
          fingerPicker($s.stripStyles[row].fingers)
          Spacer()
          Picker("Customize", selection: $s.stripAppearance) {
            Text("Apps").tag(false)
            Text("Appearance & speed").tag(true)
          }.labelsHidden().pickerStyle(.segmented).frame(width: 260)
        }
        map(edge)
        if !s.stripAppearance {
          settingsGroup {
            HStack(spacing: 4) {
              ForEach(0..<s.strips[row].count, id: \.self) { i in
                let path = s.strips[row].apps[i]
                let name =
                  path.isEmpty
                  ? "Add" : URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
                VStack {
                  Button {
                    if let url = pickApp() { s.strips[row].apps[i] = url.path }
                  } label: {
                    VStack {
                      if path.isEmpty {
                        Image(systemName: "plus.circle").font(.title).frame(height: 36)
                      } else {
                        Image(nsImage: Feedback.shared.icon(path)).resizable().frame(
                          width: 31, height: 31)
                      }
                      Text(name).font(.subheadline).lineLimit(1).truncationMode(.middle).padding(
                        .horizontal, 4)
                    }.frame(minWidth: 0, maxWidth: .infinity).frame(height: 72).background(
                      Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))
                  }.buttonStyle(.plain).help("\(edge) section \(i+1) · \(name)")
                  Button("Clear") { s.strips[row].apps[i] = "" }.buttonStyle(.borderless).disabled(
                    path.isEmpty)
                }.frame(minWidth: 0, maxWidth: .infinity)
              }
              if s.strips[row].count == 0 {
                Text("Disabled").foregroundStyle(.secondary).frame(maxWidth: .infinity)
              }
            }.frame(height: 100)

            Divider()
            area(edge, row == 0 ? $s.regions.top : $s.regions.bottom)
            feel(edge, "Haptics when switching sections")
          }
        } else {
          settingsGroup {
            stripSlider("Icon size", $s.stripStyles[row].size, 32...80)
            stripSlider("Spacing", $s.stripStyles[row].spacing, 8...44)
            stripSlider("Swipe speed", $s.stripStyles[row].speed, 0.5...2)
            Button("Reset appearance and speed") {
              let count = s.stripStyles[row].fingers
              s.stripStyles[row] = StripStyle(fingers: count)
            }
          }
        }
      } else {
        ContentUnavailableView(
          "Strip off", systemImage: "rectangle.dashed",
          description: Text("Choose a section count to restore your apps."))
      }
    }
  }

  private func stripSlider(_ name: String, _ value: Binding<Double>, _ range: ClosedRange<Double>)
    -> some View
  {
    let speed = range.upperBound == 2
    return HStack {
      Text(name).frame(width: 100, alignment: .leading)
      Slider(value: value, in: range, step: speed ? 0.05 : 2).accessibilityLabel(name)
      Text(String(format: speed ? "%.2f×" : "%.0f pt", value.wrappedValue)).monospacedDigit().frame(
        width: 60)
    }
  }

  private func speedSlider(_ title: String, icon: String, value: Binding<Float>) -> some View {
    VStack(spacing: 5) {
      HStack {
        Label(title, systemImage: icon)
        Spacer()
        Text(String(format: "%.2f×", value.wrappedValue)).monospacedDigit()
      }
      Slider(value: value, in: 0.25...3, step: 0.25).accessibilityLabel(title + " sensitivity")
      HStack {
        Text("Slower")
        Spacer()
        Text("Faster")
      }.font(.caption).foregroundStyle(.secondary)
    }
  }

  private var heading: some View {
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 6) {
          Image(systemName: "pencil").foregroundStyle(.secondary).accessibilityHidden(true)
          TextField("Name your gesture", text: $s.draft.name, axis: .vertical).font(
            .system(size: 20, weight: .semibold)
          ).lineLimit(1...2).frame(minWidth: 0, maxWidth: .infinity).textFieldStyle(
            .plain
          )
          .accessibilityLabel("Gesture name").help(s.draft.name)
        }
        if s.keyDown {
          Label("\(s.modifier) held · \(s.live.count) points", systemImage: "hand.draw.fill")
            .foregroundStyle(Color.accentColor).monospacedDigit()
        } else if s.localOnly && !s.focused {
          Text("Click here to activate Tactra").foregroundStyle(.secondary)
        } else {
          Text(
            s.teaching
              ? "Hold \(s.modifier) to record"
              : !existing
                ? "Draw below or record on the trackpad"
                : s.enabled ? "Hold \(s.modifier) and draw to run the action" : "Gestures paused"
          ).foregroundStyle(.secondary)
        }
      }
      Spacer()
      Button {
        s.teaching.toggle()
        s.message =
          s.teaching ? "Hold \(s.modifier), draw, then release to finish." : "Recording cancelled"
        s.configure()
      } label: {
        Label(
          s.teaching ? "Cancel recording" : "Record gesture",
          systemImage: s.teaching ? "stop.circle.fill" : "record.circle"
        )
        .symbolRenderingMode(.palette).foregroundStyle(.primary, .red)
      }.controlSize(.large).fixedSize()
    }.frame(minHeight: 54)
  }

  private var trackpad: some View {
    GeometryReader { geo in
      Ink(
        regions: s.regions, trace: s.keyDown ? s.live : (s.missed ?? s.draft.trace),
        zone: s.draft.zone
      )
      .overlay {
        if s.teaching || s.missed != nil {
          VStack {
            HStack {
              Label(
                s.teaching ? (s.keyDown ? "Recording" : "Ready to record") : "Last attempt",
                systemImage: s.missed != nil ? "arrow.counterclockwise" : "hand.draw.fill"
              )
              .font(.headline).foregroundStyle(.white).padding(.horizontal, 12).padding(
                .vertical, 7
              )
              .background(.black.opacity(0.48), in: Capsule()).padding(14)
              Spacer()
            }
            Spacer()
          }.allowsHitTesting(false)
        } else if !s.keyDown && s.draft.trace.count == 0 {
          VStack(spacing: 10) {
            Image(systemName: "pencil.tip").font(.largeTitle)
            Text("Drag here to draw a shape or word").font(.headline)
          }.foregroundStyle(.white)
        }
      }.clipShape(RoundedRectangle(cornerRadius: 22))
      .overlay(
        RoundedRectangle(cornerRadius: 22).strokeBorder(
          s.keyDown ? .mint : .white.opacity(0.22), lineWidth: s.keyDown ? 3 : 1
        )
        .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: s.keyDown)
        .allowsHitTesting(false)
      )
      .shadow(color: .indigo.opacity(0.16), radius: 10, y: 5)
      .accessibilityLabel("Trackpad preview, \(s.draft.zone)")
      .gesture(
        DragGesture(minimumDistance: 0).onChanged { v in
          guard !s.keyDown else { return }
          if !s.dragging {
            s.missed = nil
            s.dragging = true
            s.draft.trace = Trace(fingers: s.draft.trace.fingers)
          }
          s.draft.trace.add(
            Float(v.location.x / geo.size.width), Float(v.location.y / geo.size.height), 1)
        }.onEnded { _ in
          guard s.dragging else { return }
          s.dragging = false
          if s.draft.tap { s.draft.zone = s.draft.trace.zone(s.regions) }
          s.message = "Preview updated. Save to apply."
        })
    }
  }

  private var settings: some View {
    VStack(spacing: 0) {
      HStack {
        Label("Action", systemImage: "bolt.fill")
        Spacer()
        HStack(spacing: 8) {
          Picker("Action", selection: $s.draft.action) {
            ForEach(["Open app"] + Store.media.keys.sorted(), id: \.self) { Text($0) }
          }.labelsHidden().frame(width: 164, alignment: .trailing)
          if s.draft.action == "Open app" {
            Button(action: chooseApp) {
              HStack(spacing: 5) {
                if !s.draft.app.isEmpty {
                  ActionIcon(action: "Open app", app: s.draft.app).equatable().scaleEffect(0.64)
                    .frame(width: 22, height: 22)
                }
                Text(
                  s.draft.app.isEmpty
                    ? "Choose app…"
                    : URL(fileURLWithPath: s.draft.app).deletingPathExtension().lastPathComponent
                ).lineLimit(1).truncationMode(.middle).frame(
                  minWidth: 0, maxWidth: .infinity, alignment: .leading)
              }.frame(width: 156)
            }.help(s.draft.app.isEmpty ? "Choose an application" : s.draft.app)
          }
        }
      }.frame(height: 48)
      Divider()
      HStack {
        Label("Start region", systemImage: "rectangle.dashed")
        Spacer()
        Picker("Start region", selection: $s.draft.zone) {
          ForEach(["Anywhere", "Left", "Center", "Right", "Top", "Bottom"], id: \.self) { Text($0) }
        }.labelsHidden().frame(width: 164, alignment: .trailing)
      }.frame(height: 48)
      Divider()
      HStack {
        Label("Fingers", systemImage: "hand.point.up.left.fill")
        Spacer()
        Picker("Fingers", selection: $s.draft.trace.fingers) {
          ForEach(1...3, id: \.self) { Text("\($0)") }
        }.labelsHidden().pickerStyle(.segmented).frame(width: 164, alignment: .trailing)
      }.frame(height: 48)
    }.padding(.horizontal, 16)
      .background(paper.opacity(opaque ? 1 : 0.72), in: RoundedRectangle(cornerRadius: 16))
      .overlay(
        RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.07)).allowsHitTesting(
          false))
  }

  private func pickApp() -> URL? {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.applicationBundle]
    panel.directoryURL = URL(fileURLWithPath: "/Applications")
    return panel.runModal() == .OK ? panel.url : nil
  }

  private func chooseApp() {
    if let url = pickApp() {
      s.draft.app = url.path
      if s.draft.name.isEmpty {
        s.draft.name = url.deletingPathExtension().lastPathComponent
      }
    }
  }
}
