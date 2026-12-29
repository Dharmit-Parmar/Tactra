import SwiftUI
import UniformTypeIdentifiers

final class Store: ObservableObject {
  var dragging = false
  @Published var editorVisible = true
  @Published var deleting = false
  @Published var rules: [Rule] = Rule.defaults
  @Published var draft = Rule()
  @Published var enabled = false
  @Published var teaching = false
  var live = Trace()
  @Published var message = "Ready to draw"
  @Published var modifier = "Command" { didSet { configure() } }
  @Published var tolerance: Float = 0.13 {
    didSet { UserDefaults.standard.set(tolerance, forKey: "threshold") }
  }
  @Published var page = "Gestures"
  @Published var stripRow = 0
  @Published var stripAppearance = false
  @Published var regions = Regions() {
    didSet {
      if regions.valid {
        UserDefaults.standard.set(try? JSONEncoder().encode(regions), forKey: "regions")
      }
    }
  }
  @Published var pausePointer =
    UserDefaults.standard.object(forKey: "pausePointer") as? Bool ?? true
  {
    didSet {
      UserDefaults.standard.set(pausePointer, forKey: "pausePointer")
      configure()
    }
  }
  @Published var haptics = Set(UserDefaults.standard.stringArray(forKey: "haptics") ?? []) {
    didSet { UserDefaults.standard.set(Array(haptics), forKey: "haptics") }
  }
  private var cancelled = false
  private var lastTick = 0.0
  private func tick(_ feature: String) {
    let now = ProcessInfo.processInfo.systemUptime
    guard haptics.contains(feature), now - lastTick > 0.065 else { return }
    lastTick = now
    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
  }
  private func cancelInteraction() {
    cancelled = true
    cancelStrip()
    cursor.restore()
    live = Trace()
    slide = EdgeSlide()
    consumed = true
    message = "Cancelled · Lift your finger to start again."
  }
  @Published var strips: [AppStrip] = [] {
    didSet {
      Feedback.shared.prepare(strips.flatMap { $0.apps })
      if let data = try? JSONEncoder().encode(strips) {
        UserDefaults.standard.set(data, forKey: "edgeStrips")
      }
    }
  }
  private let diagnosticDeadline = Date().addingTimeInterval(
    CommandLine.arguments.contains("--live") ? 600 : 0)
  private var diagnostics: Bool { Date() < diagnosticDeadline }
  private var origin = NSPoint.zero
  private var slot: Int?
  private var activeRow = 0
  private var motion = StripMotion()
  @Published var stripStyles: [StripStyle] = {
    if let data = UserDefaults.standard.data(forKey: "stripStyles"),
      let saved = try? JSONDecoder().decode([StripStyle].self, from: data),
      saved.count == 2 && saved.allSatisfy({ $0.valid })
    {
      return saved
    }
    return [StripStyle(), StripStyle()]
  }()
  {
    didSet {
      UserDefaults.standard.set(try? JSONEncoder().encode(stripStyles), forKey: "stripStyles")
    }
  }
  @Published var routingError = ""
  func side(_ level: String) -> String {
    if let rule = rules.first(where: { $0.level == level }) { return rule.zone }
    let other = rules.first(where: { $0.level != nil })?.zone
    if let other { return other == "Right" ? "Left" : "Right" }
    return level == "Volume" ? "Left" : "Right"
  }
  func fingers(_ level: String) -> Int {
    rules.first(where: { $0.level == level })?.trace.fingers ?? 1
  }
  @Published var keyboardChoice = UserDefaults.standard.integer(forKey: "keyboardChoice") {
    didSet { UserDefaults.standard.set(keyboardChoice, forKey: "keyboardChoice") }
  }
  var keyboardCount: Int {
    let display = fingers("Brightness")
    if (1...3).contains(keyboardChoice) && keyboardChoice != display { return keyboardChoice }
    return display == 2 ? 3 : 2
  }

  // Move both directions and the opposite control in one preferences write.
  func route(_ level: String, to edge: String, count: Int) {
    guard !corrupt, (1...3).contains(count), ["Left", "Right"].contains(edge) else { return }
    var next = rules
    for template in Rule.defaults
    where template.level == level
      && !next.contains(where: { $0.level == template.level && $0.action == template.action })
    {
      var restored = template
      restored.id = UUID()
      next.append(restored)
    }
    assign(&next, level, edge, count)
    guard persist(next) else { return }
    if let saved = next.first(where: { $0.id == draft.id }), saved.level != nil {
      draft.zone = saved.zone
      draft.trace.fingers = saved.trace.fingers
    }
  }

  private func assign(_ next: inout [Rule], _ level: String, _ edge: String, _ count: Int) {
    for i in next.indices {
      guard let name = next[i].level else { continue }
      next[i].zone = name == level ? edge : (edge == "Left" ? "Right" : "Left")
      if name == level { next[i].trace.fingers = count }
    }
  }

  private func persist(_ next: [Rule]) -> Bool {
    for rule in next where rule.level != nil {
      if let conflict = next.first(where: { rule.conflicts(with: $0) }) {
        routingError =
          "Already assigned to " + conflict.name
          + ". Choose another finger count or edit the gesture."
        message = routingError
        return false
      }
    }
    guard let data = try? JSONEncoder().encode(next) else {
      message = "Save failed"
      return false
    }
    routingError = ""
    UserDefaults.standard.set(data, forKey: "rules")
    rules = next
    return true
  }

  @Published var volumeSpeed = speed("volumeSpeed") {
    didSet { UserDefaults.standard.set(volumeSpeed, forKey: "volumeSpeed") }
  }
  @Published var keyboardSpeed = speed("keyboardSpeed") {
    didSet { UserDefaults.standard.set(keyboardSpeed, forKey: "keyboardSpeed") }
  }
  @Published var keyboardGesture = UserDefaults.standard.bool(forKey: "keyboardGesture") {
    didSet { UserDefaults.standard.set(keyboardGesture, forKey: "keyboardGesture") }
  }
  @Published var keyboardLevel = Levels.keyboard(0)
  func adjustKeyboard(_ delta: Float) {
    keyboardLevel = Levels.keyboard(delta)
    if let value = keyboardLevel {
      if !Levels.suppressed { tick("Keyboard lights") }
      Feedback.shared.show(volume: false, value: value, keyboard: true)
    }
  }
  @Published var brightnessSpeed = speed("brightnessSpeed") {
    didSet { UserDefaults.standard.set(brightnessSpeed, forKey: "brightnessSpeed") }
  }
  private static func speed(_ key: String) -> Float {
    let value = UserDefaults.standard.float(forKey: key)
    return (0.25...3).contains(value) ? value : 1
  }
  private var slide = EdgeSlide()
  private var consumed = false
  private var fallbackDelta: Float = 0
  private var timer: Timer?
  private var started = false
  private let testing = CommandLine.arguments.contains("--test-gestures")
  @Published var keyDown = false
  @Published var missed: Trace?
  @Published var focused = false
  private var activate: NSObjectProtocol?
  private var corrupt = false
  private var localFlags: Any?
  private let cursor = CursorLock()
  @Published var localOnly = false
  @Published var trusted = AXIsProcessTrusted()
  private var permissionTimer: Timer?
  private var resign: NSObjectProtocol?
  private var began = Date.distantPast
  private var lastContact = Date.distantPast
  static let keys: [String: CGEventFlags] = [
    "Command": .maskCommand, "Option": .maskAlternate, "Control": .maskControl,
    "Command + Shift": [.maskCommand, .maskShift],
  ]
  static let media: [String: Int] = [
    "Volume up": 0, "Volume down": 1, "Brightness up": 2, "Brightness down": 3, "Mute": 7,
    "Play or pause": 16, "Next track": 17, "Previous track": 18,
  ]

  init() {
    let prefs = UserDefaults.standard
    if let data = prefs.data(forKey: "regions"),
      let saved = try? JSONDecoder().decode(Regions.self, from: data), saved.valid
    {
      regions = saved
    }
    if let data = prefs.data(forKey: "rules") {
      if let saved = try? JSONDecoder().decode([Rule].self, from: data),
        saved.allSatisfy({ $0.trace.xy.count <= 8192 && $0.trace.xy.count % 2 == 0 && $0.valid })
      {
        rules = saved
      } else {
        corrupt = true
        rules = []
        message = "Couldn’t read saved gestures. Saving is disabled."
      }
    }
    if let data = prefs.data(forKey: "edgeStrips"),
      let saved = try? JSONDecoder().decode([AppStrip].self, from: data),
      saved.count == 2, saved.allSatisfy({ (0...8).contains($0.count) && $0.apps.count == 8 })
    {
      strips = saved
    } else {
      let old =
        prefs.stringArray(forKey: "stripApps")
        ?? rules.filter { $0.action == "Open app" }.map(\.app)
      let extra = AppStrip([
        "/System/Library/CoreServices/Finder.app", "/System/Applications/Notes.app",
        "/System/Applications/Calendar.app",
      ])
      switch prefs.string(forKey: "stripEdge") {
      case "Off":
        strips = [AppStrip([]), AppStrip(old)]
        strips[1].count = 0
      case "Top": strips = [AppStrip(old), extra]
      default: strips = [extra, AppStrip(old)]
      }
      if let data = try? JSONEncoder().encode(strips) { prefs.set(data, forKey: "edgeStrips") }
    }
    draft = rules.first(where: { $0.action == "Open app" }) ?? rules.first ?? Rule()
    if let key = prefs.string(forKey: "modifier"), Self.keys[key] != nil { modifier = key }
    Feedback.shared.prepare(strips.flatMap { $0.apps })
    let threshold = prefs.float(forKey: "threshold")
    if (0.07...0.2).contains(threshold) { tolerance = threshold }
    cursor.pressed = { [weak self] in
      if Pad.shared.held { self?.beginStroke() }
    }
    cursor.released = { [weak self] in self?.checkRelease() }
    localFlags = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
      guard let self, self.enabled || self.teaching else { return event }
      if self.cursor.matches(CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue))) {
        self.beginStroke()
      } else {
        self.release()
      }
      return event
    }
    activate = NotificationCenter.default.addObserver(
      forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
    ) { [weak self] _ in
      guard let self else { return }
      self.focused = true
      self.refreshAccess()
    }
    resign = NotificationCenter.default.addObserver(
      forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
    ) { [weak self] _ in
      guard let self, !self.cursor.global else { return }
      self.focused = false
      self.cancelStrip()
      self.keyDown = false
      self.cursor.restore()
      self.timer?.invalidate()
      self.timer = nil
      self.live = Trace()
    }
    Pad.shared.lifted = { [weak self] in self?.lift() }
    Pad.shared.receive = { [weak self] x, y, n, id in self?.contact(x, y, n, id: id) }
  }

  deinit {
    if let localFlags { NSEvent.removeMonitor(localFlags) }
    if let activate { NotificationCenter.default.removeObserver(activate) }
    if let resign { NotificationCenter.default.removeObserver(resign) }
    timer?.invalidate()
    permissionTimer?.invalidate()
  }

  func startTest() {
    guard !started else { return }
    started = true
    let request = CommandLine.arguments.contains("--permissions")
    guard testing || request || UserDefaults.standard.bool(forKey: "gesturesEnabled") else {
      return
    }
    NSApp.activate(ignoringOtherApps: true)
    if testing { modifier = "Command" }
    enabled = true
    message = "Follow the stroke from the open circle to the dot."
    configure()
    if request && !trusted { requestAccess() }
  }

  func requestAccess() {
    let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
    if !AXIsProcessTrusted() { _ = AXIsProcessTrustedWithOptions(options as CFDictionary) }
    NSWorkspace.shared.open(
      URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    if AXIsProcessTrusted() { refreshAccess(); return }
    permissionTimer?.invalidate()
    let deadline = Date().addingTimeInterval(120)
    permissionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) {
      [weak self] timer in
      guard let self, Date() < deadline else {
        timer.invalidate()
        return
      }
      if AXIsProcessTrusted() { self.refreshAccess() }
    }
  }

  func refreshAccess() {
    trusted = AXIsProcessTrusted()
    cursor.pausePointer = pausePointer
    cursor.configure(enabled || teaching, Self.keys[modifier]!)
    localOnly = (enabled || teaching) && !cursor.global
    if trusted { permissionTimer?.invalidate() }
    if CommandLine.arguments.contains("--permissions") {
      NSLog("Tactra accessibility=%d background=%d", trusted ? 1 : 0, cursor.global ? 1 : 0)
    }
  }

  func configure() {
    cancelStrip()
    focused = NSApp.isActive
    missed = nil
    keyDown = false
    timer?.invalidate()
    timer = nil
    live = Trace()
    UserDefaults.standard.set(modifier, forKey: "modifier")
    if !Pad.shared.set(enabled || teaching, modifier: Self.keys[modifier]!) {
      enabled = false
      teaching = false
      message = "Trackpad unavailable. Drag in the preview to teach."
    }
    UserDefaults.standard.set(enabled, forKey: "gesturesEnabled")
    refreshAccess()
  }

  func select(_ rule: Rule) {
    draft = rule
    teaching = false
    configure()
    message =
      rule.trace.count == 0
      ? "Choose an action and save when you’re done."
      : rule.tap
        ? "Tap once in the highlighted region."
        : "Follow the stroke from the open circle to the dot."
  }

  func save(delete: Bool = false) {
    guard !corrupt else {
      message = "Saved data unreadable. Changes blocked."
      return
    }
    var next = rules
    if delete {
      next.removeAll { $0.id == draft.id }
    } else if let i = next.firstIndex(where: { $0.id == draft.id }) {
      next[i] = draft
    } else {
      next.append(draft)
    }
    if !delete {
      if let level = draft.level {
        assign(&next, level, draft.zone, draft.trace.fingers)
      } else if let conflict = next.first(where: { draft.conflicts(with: $0) }) {
        message = "Already assigned to " + conflict.name
        return
      }
    }
    guard persist(next) else { return }
    select(delete ? rules.first ?? Rule() : draft)
    message = delete ? "Gesture removed" : "Gesture saved"
  }

  func checkRelease() {
    if !Pad.shared.held {
      release()
    } else if NSEvent.pressedMouseButtons != 0 && keyDown && !cancelled {
      cancelInteraction()
    } else {
      cursor.holdPosition()
    }
  }

  func release() {
    guard keyDown else { return }
    cursor.restore()
    if diagnostics {
      NSLog("Tap callbacks=%d corrections=%d", cursor.received, cursor.corrections)
      NSLog(
        "Release samples=%d blocked=%d cursorMoved=%d", live.count, cursor.blocked,
        NSEvent.mouseLocation == origin ? 0 : 1)
    }
    keyDown = false
    timer?.invalidate()
    timer = nil
    if slot != nil {
      commitStrip()
      return
    }
    if slide.active || (consumed && live.count == 0) {
      live = Trace()
      slide = EdgeSlide()
      return
    }
    guard live.count > 0 else {
      message = "Key detected, no touch. Hold first, then draw without clicking."
      return
    }
    if testing { NSLog("Gesture released with %d samples", live.count) }
    finish()
  }

  func beginStroke() {
    guard !keyDown, enabled || teaching else { return }
    guard NSEvent.pressedMouseButtons == 0 else { return }
    cancelled = false
    guard cursor.lockLocally() else {
      message = "Click Tactra first or enable Accessibility for background use."
      return
    }
    contactID = nil
    missed = nil
    slide = EdgeSlide()
    consumed = false
    fallbackDelta = 0
    keyDown = true
    live = Trace()
    message = "Draw on the trackpad, then release \(modifier)."
    if diagnostics {
      origin = NSEvent.mouseLocation
      cursor.blocked = 0
      NSLog("Command active foreground=%d global=%d", NSApp.isActive ? 1 : 0, cursor.global ? 1 : 0)
    }
    let watchdog = Timer(timeInterval: 0.016, repeats: true) { [weak self] _ in
      self?.checkRelease()
    }
    watchdog.tolerance = 0.002
    timer = watchdog
    RunLoop.main.add(watchdog, forMode: .common)
  }

  private var contactID: Int32?
  func contact(_ x: Float, _ y: Float, _ n: Int, id: Int32 = 0) {
    guard enabled || teaching else { return }
    if !keyDown && Pad.shared.held { beginStroke() }
    guard keyDown else { return }
    if cancelled {
      guard contactID != id, NSEvent.pressedMouseButtons == 0, cursor.lockLocally() else { return }
      cancelled = false
    }
    if NSEvent.pressedMouseButtons != 0 {
      cancelInteraction()
      return
    }
    // A held modifier can span several controls, even with no lift frame.
    if slide.active, let start = live.xy.first {
      let side = regions.side(x)
      let depth = y < 0.5 ? regions.top : regions.bottom
      let entersStrip =
        n == stripStyles[y < 0.5 ? 0 : 1].fingers && min(y, 1 - y) <= depth + Regions.margin
        && strips[y < 0.5 ? 0 : 1].count > 0
        && x >= regions.left && x <= 1 - regions.right
      if (side != nil && side != regions.side(start)) || (entersStrip && abs(x - start) > 0.065) {
        slide = EdgeSlide()
        fallbackDelta = 0
        live = Trace()
      } else if side == nil && contactID == id {
        return
      }
    }
    if !teaching && contactID != id {
      // A new finger can arrive without a zero-contact frame. Never launch a stale slot.
      if contactID != nil {
        cancelStrip()
        slide = EdgeSlide()
        fallbackDelta = 0
        live = Trace()
      } else if regions.side(x) != nil
        || (y <= regions.top + Regions.margin && strips[0].count > 0)
        || (y >= 1 - regions.bottom - Regions.margin && strips[1].count > 0)
      {
        // Keep multi-stroke drawings in the center, but always re-arm edge controls.
        live = Trace()
      }
      contactID = id
    }
    if !teaching && n > live.fingers && slot == nil && live.count > 0
      && (regions.side(x) != nil || y <= regions.top + Regions.margin
        || y >= 1 - regions.bottom - Regions.margin)
    {
      // A second or third finger can land after a slide has started.
      slide = EdgeSlide()
      live = Trace()
      fallbackDelta = 0
    }
    if live.count == 0 {
      if diagnostics { NSLog("Touch start x=%.2f y=%.2f fingers=%d", x, y, n) }
      began = Date()
      message = teaching ? "Recording · Release to edit" : "Drawing · Release to launch"
    }
    lastContact = Date()
    // Let a short landing motion enter the strip before committing to a drawing.
    if !teaching && !slide.active
      && (slot != nil || live.count == 0
        || (live.count < 12 && live.travel < 0.045 && abs(y - live.xy[1]) < 0.05
          && abs(x - live.xy[0]) < 0.05))
    {
      if slot == nil { activeRow = y < 0.5 ? 0 : 1 }
      let strip = strips[activeRow]
      let edge = activeRow == 0 ? "Top" : "Bottom"
      let style = stripStyles[activeRow]
      if slot == nil { motion = StripMotion() }
      if slot != nil && n < style.fingers {
        if abs(y - 0.5) <= 0.1 {
          cancelInteraction()
          Feedback.shared.cancelled()
        }
        return
      }
      let position = motion.move(x, speed: style.speed, regions: regions)
      let next =
        n == style.fingers
        ? stripIndex(
          x: position, y: y, edge: edge, count: strip.count, tracking: slot != nil, regions: regions
        ) : nil
      if let next {
        let fraction = (position - regions.left) / (1 - regions.left - regions.right)
        Feedback.shared.hover(fraction * Float(strip.count) - 0.5, index: next)
        if next == slot { return }
      }
      if next != slot {
        if let next {
          if diagnostics { NSLog("Hover %@ section %d", edge, next + 1) }
          slot = next
          tick(edge)
          Feedback.shared.choose(strip.visible, next, top: activeRow == 0, style: style)
          let app = strip.apps[next]
          message =
            app.isEmpty
            ? "Empty section"
            : "Lift to open " + URL(fileURLWithPath: app).deletingPathExtension().lastPathComponent
        } else {
          if diagnostics { NSLog("Strip exit x=%.2f y=%.2f fingers=%d", x, y, n) }
          cancelInteraction()
          Feedback.shared.cancelled()
          return
        }
      }
    }
    if NSApp.isActive && !slide.active { objectWillChange.send() }
    if !slide.active { live.add(x, y, n) } else if n != live.fingers { return }
    if slot != nil { return }
    guard !teaching, let start = live.xy.first, regions.side(start) != nil else { return }
    let lights = keyboardGesture && keyboardLevel != nil && n == live.fingers && n == keyboardCount
    guard
      let (action, movement) = slide.update(
        live, x: x, y: y, rules: rules, regions: regions,
        keyboard: lights, keyboardEdge: lights ? side("Brightness") : "Right", keyboardCount: n)
    else {
      return
    }
    consumed = true
    if action == "Keyboard lights" {
      adjustKeyboard(movement * keyboardSpeed)
      return
    }
    let volume = action.hasPrefix("Volume")
    tick(volume ? "Volume" : "Brightness")
    let delta = movement * (volume ? volumeSpeed : brightnessSpeed)
    if let value = volume ? Levels.volume(delta) : Levels.brightness(delta) {
      Feedback.shared.show(volume: volume, value: value)
      if NSApp.isActive {
        message = "\(volume ? "Volume" : "Brightness") · \(Int((value*100).rounded()))%"
      }
    } else {
      fallbackDelta += delta
      if abs(fallbackDelta) >= 0.0625, let code = Self.media[action] {
        sendKey(code)
        fallbackDelta = 0
      }
    }
  }

  func lift() {
    if cancelled {
      contactID = nil
      return
    }
    guard contactID != nil, keyDown, !teaching, live.count > 0 else { return }
    contactID = nil
    if slot != nil {
      commitStrip()
      return
    }
    if slide.active {
      slide = EdgeSlide()
      fallbackDelta = 0
      live = Trace()
    } else if let rule = match(live, rules, tolerance, regions: regions), rule.action != "Open app"
    {
      consumed = true
      finish()
    }
  }

  func finish() {
    let trace = live
    live = Trace()
    if trace.travel < 0.035 && lastContact.timeIntervalSince(began) > 0.32 {
      message = "Hold was too long for a tap"
      return
    }
    if teaching {
      draft.trace = trace
      if draft.tap { draft.zone = trace.zone(regions) }
      teaching = false
      configure()
      message = "Recorded. Choose an action and save."
    } else if enabled {
      let result = match(trace, rules, tolerance, regions: regions)
      guard let rule = result ?? (testing ? match(trace, [Rule.calculator], tolerance) : nil) else {
        missed = trace
        if trace.fingers != draft.trace.fingers {
          message =
            "Detected \(trace.fingers) finger\(trace.fingers == 1 ? "" : "s"). This gesture requires \(draft.trace.fingers)."
        } else {
          message = "\(modifier) released · \(trace.count) points · No shape match."
        }
        if diagnostics { NSLog("No match fingers=%d zone=%@", trace.fingers, trace.zone(regions)) }
        return
      }
      tick(
        rule.action.hasPrefix("Volume")
          ? "Volume" : rule.action.hasPrefix("Brightness") ? "Brightness" : "Gestures")
      message = "Matched · \(rule.name)"
      if rule.action == "Open app" {
        openApp(rule.app)
      } else if let code = Self.media[rule.action] {
        if code <= 3 {
          let delta: Float = code.isMultiple(of: 2) ? 0.0625 : -0.0625
          if let value = code < 2 ? Levels.volume(delta) : Levels.brightness(delta) {
            Feedback.shared.show(volume: code < 2, value: value)
            message = "\(rule.action) · \(Int((value*100).rounded()))%"
            return
          }
        }
        sendKey(code)
      }
    }
  }

  private func cancelStrip() {
    if slot != nil {
      Feedback.shared.hide()
      slot = nil
    }
  }

  private func commitStrip() {
    guard let slot else { return }
    let path = strips[activeRow].apps[slot]
    cancelStrip()
    live = Trace()
    consumed = true
    if !path.isEmpty { openApp(path) }
  }

  private func openApp(_ path: String) {
    if diagnostics { NSLog("Opening %@", URL(fileURLWithPath: path).lastPathComponent) }
    let url = URL(fileURLWithPath: path)
    guard url.pathExtension == "app", FileManager.default.fileExists(atPath: path) else {
      message = "App missing. Choose it again."
      return
    }
    let config = NSWorkspace.OpenConfiguration()
    config.activates = true
    config.createsNewApplicationInstance = false
    NSWorkspace.shared.openApplication(at: url, configuration: config) { app, error in
      DispatchQueue.main.async {
        if self.diagnostics {
          NSLog("Launch result %@", error?.localizedDescription ?? app?.localizedName ?? "unknown")
        }
        if let error {
          self.message = error.localizedDescription
        } else {
          self.message = "Opened " + (app?.localizedName ?? url.lastPathComponent)
        }
      }
    }
  }

  private func sendKey(_ code: Int) {
    for state in [0xa00, 0xb00] {
      NSEvent.otherEvent(
        with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: UInt(state)),
        timestamp: 0, windowNumber: 0, context: nil, subtype: 8, data1: code << 16 | state,
        data2: -1)?.cgEvent?.post(tap: .cghidEventTap)
    }
    if !AXIsProcessTrusted() { message = "Media controls may need Accessibility permission" }
  }
}
