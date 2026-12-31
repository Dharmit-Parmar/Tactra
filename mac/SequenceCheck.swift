import AppKit

// Replay real Store transitions without changing hardware levels or opening apps.
enum Levels {
  static let suppressed = false
  static var events = [String]()
  static func keyboard(_ d: Float) -> Float? { nil }
  static func volume(_ d: Float) -> Float? {
    events.append(d > 0 ? "V+" : "V-")
    return 0.5
  }
  static func brightness(_ d: Float) -> Float? {
    events.append(d > 0 ? "B+" : "B-")
    return 0.5
  }
}
@main struct SequenceCheck {
  @MainActor static func main() {
    _ = NSApplication.shared
    precondition(Updates.defaultVersion(1, count: 3) == 0)
    precondition(Updates.defaultVersion(0, count: 3) == 1)
    let s = Store()
    s.mousePressed = { false }
    s.pausePointer = false
    s.enabled = true
    s.rules = Rule.defaults
    s.regions = Regions()
    s.strips = [AppStrip(["", ""]), AppStrip(["", ""])]
    s.stripStyles = [StripStyle(), StripStyle()]
    s.keyboardGesture = false
    s.keyDown = true
    for i: Int32 in 0..<100 {
      let id = i * 4
      s.contact(0.5, 0.5, 1, id: id)
      s.lift()
      s.contact(0.1, 0.5, 1, id: id + 1)
      s.contact(0.1, 0.47, 1, id: id + 1)
      s.contact(0.1, 0.52, 1, id: id + 1)
      if i % 2 == 0 { s.lift() }
      s.contact(0.9, 0.5, 1, id: id + 2)
      s.contact(0.9, 0.54, 1, id: id + 2)
      if i % 3 == 0 { s.lift() }
      precondition(Levels.events == ["V+", "V-", "B-"])
      Levels.events.removeAll()
      let top = i % 2 == 0
      let y: Float = top ? 0.23 : 0.77
      if i % 4 == 0 { s.contact(0.35, top ? 0.25 : 0.75, 1, id: id + 3) }
      s.contact(0.35, y, 1, id: id + 3)
      precondition(
        Feedback.shared.apps.count == 2 && Feedback.shared.top == top && Feedback.shared.index == 0)
      s.contact(0.65, y, 1, id: id + 3)
      precondition(Feedback.shared.index == 1)
      s.lift()
    }
    s.contact(0.1, 0.5, 1, id: 500)
    s.contact(0.1, 0.4, 1, id: 500)
    s.contact(0.5, 0.05, 1, id: 500)
    precondition(Feedback.shared.apps.count == 2 && Feedback.shared.top)
    s.contact(0.5, 0.5, 1, id: 500)
    s.contact(0.5, 0.95, 1, id: 500)
    precondition(Feedback.shared.escaped)
    s.lift()
    s.contact(0.5, 0.95, 1, id: 500)
    precondition(!Feedback.shared.escaped && !Feedback.shared.top)
    s.lift()
    s.contact(0.1, 0.5, 1, id: 501)
    s.contact(0.1, 0.6, 1, id: 501)
    s.contact(0.9, 0.6, 1, id: 501)
    s.contact(0.9, 0.5, 1, id: 501)
    precondition(Levels.events == ["V+", "V-", "B+"])
    s.lift()
    Levels.events.removeAll()
    for n in 1...3 {
      s.route("Volume", to: "Right", count: n)
      s.route("Brightness", to: "Left", count: n)
      precondition(s.side("Volume") == "Right" && s.side("Brightness") == "Left")
      precondition(s.keyboardCount != n)
      s.contact(0.92, 0.5, n)
      s.contact(0.92, 0.4, n)
      s.lift()
      s.contact(0.1, 0.5, n)
      s.contact(0.1, 0.6, n)
      s.lift()
      precondition(Levels.events == ["V+", "B-"])
      Levels.events.removeAll()
      s.stripStyles[0].fingers = n
      s.contact(0.3, 0.05, n)
      s.contact(0.69, 0.05, n)
      precondition(Feedback.shared.top && Feedback.shared.index == 1)
      s.lift()
    }
    s.route("Brightness", to: "Right", count: 1)
    precondition(s.side("Volume") == "Left" && s.fingers("Volume") == 3)
    s.rules.append(
      Rule(
        name: "Custom", zone: "Right", action: "Open app", app: "/Applications/Test.app",
        trace: Trace(xy: [0.9, 0.7, 0.9, 0.4], fingers: 3)))
    s.route("Volume", to: "Right", count: 3)
    precondition(!s.routingError.isEmpty && s.side("Volume") == "Left")
    s.rules.removeLast()
    s.stripStyles[0].fingers = 3
    s.contact(0.35, 0.05, 1)
    s.contact(0.35, 0.05, 2)
    s.contact(0.35, 0.05, 3)
    s.contact(0.35, 0.5, 2)
    s.lift()
    precondition(Feedback.shared.escaped)
    var slow = StripMotion()
    var fast = StripMotion()
    for x: Float in [0.3, 0.4] {
      _ = slow.move(x, speed: 0.5, regions: s.regions)
      _ = fast.move(x, speed: 2, regions: s.regions)
    }
    precondition(
      fast.move(0.45, speed: 2, regions: s.regions)
        > slow.move(0.45, speed: 0.5, regions: s.regions))
    precondition(fast.move(0.1, speed: 2, regions: s.regions) == s.regions.left)
    s.mousePressed = { true }
    s.contact(0.1, 0.6, 1, id: 600)
    s.contact(0.1, 0.4, 1, id: 600)
    precondition(s.live.count == 0)
    s.release()
    let calculator = "/System/Applications/Calculator.app"
    s.strips = [AppStrip([calculator]), AppStrip([])]
    let cached = Feedback.shared.icon(calculator)
    precondition(cached === Feedback.shared.icon(calculator))
    s.strips[0].count = 0
    precondition(s.strips[0].apps[0] == calculator)
    precondition(cached !== Feedback.shared.icon(calculator))
    print("100 rapid sequences and strip cache checks passed")
  }
}
