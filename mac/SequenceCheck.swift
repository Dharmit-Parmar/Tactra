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
    let s = Store()
    s.pausePointer = false
    s.enabled = true
    s.rules = Rule.defaults
    s.regions = Regions()
    s.strips = [AppStrip(["", ""]), AppStrip(["", ""])]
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
    s.release()
    print("100 rapid sequences passed")
  }
}
