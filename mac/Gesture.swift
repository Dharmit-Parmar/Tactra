import Foundation

struct Regions: Codable, Equatable {
  var left: Float = 0.2
  var right: Float = 0.2
  var top: Float = 0.2
  var bottom: Float = 0.2
  static let margin: Float = 0.035
  func side(_ x: Float) -> String? {
    if x <= left + Self.margin { return "Left" }
    if x >= 1 - right - Self.margin { return "Right" }
    return nil
  }
  var valid: Bool { [left, right, top, bottom].allSatisfy { (0.08...0.32).contains($0) } }
}

struct Trace: Codable, Equatable {
  var xy: [Float] = []
  var fingers = 1
  var count: Int { xy.count / 2 }
  func zone(_ regions: Regions = Regions()) -> String {
    guard count > 0 else { return "Anywhere" }
    if xy[0] < regions.left { return "Left" }
    if xy[0] > 1 - regions.right { return "Right" }
    if xy[1] < regions.top { return "Top" }
    if xy[1] > 1 - regions.bottom { return "Bottom" }
    return "Center"
  }
  var travel: Float {
    guard count > 1 else { return 0 }
    return stride(from: 2, to: xy.count, by: 2).reduce(Float.zero) {
      max($0, hypot(xy[$1] - xy[0], xy[$1 + 1] - xy[1]))
    }
  }
  var vertical: Int {
    guard count >= 2 else { return 0 }
    let dy = xy.last! - xy[1]
    guard abs(dy) >= 0.09 else { return 0 }
    var previous = xy[1]
    var distance: Float = 0
    for i in stride(from: 2, to: xy.count, by: 2) {
      if abs(xy[i] - xy[0]) > max(0.045, abs(dy) * 0.3) { return 0 }
      distance += abs(xy[i + 1] - previous)
      previous = xy[i + 1]
    }
    return distance <= abs(dy) * 1.45 ? (dy < 0 ? -1 : 1) : 0
  }

  mutating func add(_ x: Float, _ y: Float, _ n: Int) {
    guard count < 4096, (0...1).contains(x), (0...1).contains(y), (1...3).contains(n) else {
      return
    }
    fingers = max(fingers, n)
    if count > 0 && hypot(x - xy[xy.count - 2], y - xy[xy.count - 1]) < 0.004 { return }
    xy.append(x)
    xy.append(y)
  }
}

struct Rule: Identifiable, Codable {
  var id = UUID()
  var name = ""
  var zone = "Anywhere"
  var action = "Open app"
  var app = ""
  var trace = Trace()
  var tap: Bool { trace.travel < 0.035 }
  var valid: Bool {
    !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && (action != "Open app" || !app.isEmpty) && trace.count > 0
      && (tap ? zone != "Anywhere" : trace.travel >= 0.09)
  }
  func conflicts(with other: Rule) -> Bool {
    guard id != other.id, trace.fingers == other.trace.fingers,
      zone == other.zone || zone == "Anywhere" || other.zone == "Anywhere"
    else { return false }
    if tap || other.tap { return tap && other.tap }
    if trace.vertical != 0 && trace.vertical == other.trace.vertical { return true }
    return tactra_score(trace.xy, trace.count, other.trace.xy, other.trace.count) < 0.05
  }
  var level: String? {
    guard ["Left", "Right"].contains(zone), trace.vertical != 0 else { return nil }
    switch action {
    case "Volume up", "Volume down": return "Volume"
    case "Brightness up", "Brightness down": return "Brightness"
    default: return nil
    }
  }
  static let calculator = Rule(
    name: "L · Calculator", app: "/System/Applications/Calculator.app",
    trace: Trace(xy: [0.32, 0.18, 0.32, 0.82, 0.78, 0.82]))
  static let defaults = [
    Rule(
      name: "Volume up", zone: "Left", action: "Volume up", trace: Trace(xy: [0.1, 0.8, 0.1, 0.2])),
    Rule(
      name: "Volume down", zone: "Left", action: "Volume down",
      trace: Trace(xy: [0.1, 0.2, 0.1, 0.8])),
    Rule(
      name: "Play or pause", zone: "Left", action: "Play or pause", trace: Trace(xy: [0.1, 0.5])),
    Rule(
      name: "Brightness up", zone: "Right", action: "Brightness up",
      trace: Trace(xy: [0.9, 0.8, 0.9, 0.2])),
    Rule(
      name: "Brightness down", zone: "Right", action: "Brightness down",
      trace: Trace(xy: [0.9, 0.2, 0.9, 0.8])),
    calculator,
  ]
}

func match(_ input: Trace, _ rules: [Rule], _ tolerance: Float, regions: Regions = Regions())
  -> Rule?
{
  let travel = input.travel
  let direction = input.vertical
  var best: Rule?
  var first = Float.infinity
  var second = Float.infinity
  for rule in rules
  where rule.trace.fingers == input.fingers
    && (rule.zone == "Anywhere" || rule.zone == input.zone(regions))
  {
    let score: Float
    if rule.tap && travel < 0.035 && input.count > 0 {
      score = 0
    } else if !rule.tap && travel >= 0.09 {
      if rule.trace.vertical != 0 {
        guard direction == rule.trace.vertical else { continue }
        score = 0
      } else {
        score = tactra_score(input.xy, input.count, rule.trace.xy, rule.trace.count)
      }
    } else {
      continue
    }
    if score < first {
      second = first
      first = score
      best = rule
    } else {
      second = min(second, score)
    }
  }
  return first < tolerance && second - first > 0.018 ? best : nil
}

// A swipe owns one edge until lift. Track position relative to the last applied change.
struct EdgeSlide {
  private var last: Float?
  var active: Bool { last != nil }

  mutating func update(
    _ trace: Trace, x: Float, y: Float, rules: [Rule], regions: Regions = Regions(),
    keyboard: Bool = false, keyboardEdge: String = "Right", keyboardCount: Int = 2
  ) -> (String, Float)? {
    guard let start = trace.xy.first, let side = regions.side(start) else { return nil }
    let lights = keyboard && trace.fingers == keyboardCount && side == keyboardEdge
    guard (1...3).contains(trace.fingers) else { return nil }
    let delta = (last ?? trace.xy[1]) - y
    if last == nil {
      // Require a more deliberate vertical stroke as the start drifts into the center.
      let miss = max(0, min(start - regions.left, 1 - regions.right - start))
      guard abs(delta) >= 0.025 + miss, abs(x - start) < abs(delta) * 0.8,
        trace.travel <= abs(delta) * 1.3
      else { return nil }
    } else if abs(delta) < 0.004 {
      return nil
    }
    if lights {
      guard
        !rules.contains(where: {
          $0.trace.fingers == keyboardCount && [keyboardEdge, "Anywhere"].contains($0.zone)
            && $0.trace.vertical != 0
        })
      else { return nil }
      last = y
      return ("Keyboard lights", delta)
    }
    let direction = delta > 0 ? -1 : 1
    let candidates = rules.filter {
      $0.zone == side && $0.trace.fingers == trace.fingers && $0.trace.vertical == direction
    }
    guard candidates.count == 1, let rule = candidates.first,
      ["Volume up", "Volume down", "Brightness up", "Brightness down"].contains(rule.action)
    else { return nil }
    last = y
    let change = abs(delta) * (rule.action.hasSuffix("up") ? 1 : -1)
    return (rule.action, change)
  }
}

func stripIndex(
  x: Float, y: Float, edge: String, count: Int = 4, tracking: Bool = false,
  regions: Regions = Regions()
) -> Int? {
  let depth = edge == "Top" ? regions.top : regions.bottom
  let limit = tracking ? min(0.4, depth + 0.18) : depth + Regions.margin
  guard (1...8).contains(count), x.isFinite,
    tracking || (regions.left...1 - regions.right).contains(x),
    (edge == "Top" && y <= limit) || (edge == "Bottom" && y >= 1 - limit)
  else { return nil }
  let fraction = min(1, max(0, (x - regions.left) / (1 - regions.left - regions.right)))
  return min(count - 1, Int(fraction * Float(count) + 0.00001))
}

struct AppStrip: Codable {
  var count: Int
  var apps: [String]
  init(_ paths: [String]) {
    count = min(paths.count, 8)
    apps = Array((paths + Array(repeating: "", count: 8)).prefix(8))
  }
  var visible: [String] { Array(apps.prefix(count)) }
}

struct StripStyle: Codable {
  var fingers = 1
  var size = 48.0
  var spacing = 24.0
  var speed = 1.0
  var valid: Bool {
    (1...3).contains(fingers) && (32...80).contains(size) && (8...44).contains(spacing)
      && (0.5...2).contains(speed)
  }
}

struct StripMotion {
  private var last: Float?
  private var position: Float = 0
  mutating func move(_ x: Float, speed: Double, regions: Regions) -> Float {
    let lower = regions.left
    let upper = 1 - regions.right
    if let last {
      position = min(upper, max(lower, position + (x - last) * Float(speed)))
      if x <= lower { position = lower }
      if x >= upper { position = upper }
    } else {
      position = x
    }
    last = x
    return position
  }
}
