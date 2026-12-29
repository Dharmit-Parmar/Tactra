import Foundation

@main struct Check {
  static func main() {
    let custom = Regions(left: 0.32, right: 0.08, top: 0.3, bottom: 0.1)
    assert(stripIndex(x: 0.3, y: 0.05, edge: "Top", regions: custom) == nil)
    assert(stripIndex(x: 0.5, y: 0.28, edge: "Top", regions: custom) != nil)
    for edge in ["Top", "Bottom"] {
      assert(stripIndex(x: 0.5, y: 0.5, edge: edge, tracking: true, regions: custom) == nil)
    }
    var swappedKeys = EdgeSlide()
    let leftKeys = Trace(xy: [0.1, 0.7, 0.1, 0.5], fingers: 3)
    assert(
      swappedKeys.update(
        leftKeys, x: 0.1, y: 0.5, rules: [], keyboard: true, keyboardEdge: "Left", keyboardCount: 3)?
        .0 == "Keyboard lights")
    var keys = EdgeSlide()
    let fingers = Trace(xy: [0.95, 0.6, 0.95, 0.5], fingers: 2)
    assert(keys.update(fingers, x: 0.95, y: 0.5, rules: []) == nil)
    assert(keys.update(fingers, x: 0.95, y: 0.5, rules: [], keyboard: true)!.1 > 0)
    assert(keys.update(fingers, x: 0.95, y: 0.6, rules: [], keyboard: true)!.1 < 0)
    for count in 1...8 {
      for i in 0..<count {
        let x: Float = 0.2 + 0.6 * (Float(i) + 0.5) / Float(count)
        assert(stripIndex(x: x, y: 0.95, edge: "Bottom", count: count) == i)
        assert(stripIndex(x: x, y: 0.05, edge: "Top", count: count) == i)
      }
    }
    assert(stripIndex(x: 0.5, y: 0.95, edge: "Bottom", count: 0) == nil)
    for i in 0..<4 {
      let x: Float = 0.275 + Float(i) * 0.15
      assert(stripIndex(x: x, y: 0.95, edge: "Bottom") == i)
      assert(stripIndex(x: x, y: 0.05, edge: "Top") == i)
    }
    assert(stripIndex(x: 0.1, y: 0.95, edge: "Bottom") == nil)
    assert(stripIndex(x: 0.4, y: 0.95, edge: "Off") == nil)
    assert(stripIndex(x: 0.5, y: 0.5, edge: "Top") == nil)
    assert(stripIndex(x: 0.5, y: 0.76, edge: "Bottom", tracking: true) == 2)
    assert(stripIndex(x: 0.5, y: 0.76, edge: "Bottom") == nil)
    assert(stripIndex(x: 0.05, y: 0.25, edge: "Top", tracking: true) == 0)
    assert(stripIndex(x: 0.95, y: 0.7, edge: "Bottom", tracking: true) == 3)
    let rules = Rule.defaults
    for (x, action) in [(Float(0.1), "Volume"), (Float(0.9), "Brightness")] {
      let up = Trace(xy: [x, 0.8, x + 0.035, 0.52, x, 0.3])
      assert(match(up, rules, 0.13)?.action == action + " up")
      assert(match(Trace(xy: [x, 0.3, x, 0.7]), rules, 0.13)?.action == action + " down")
      assert(match(Trace(xy: [x, 0.3, x, 0.7, x, 0.3]), rules, 0.13) == nil)
    }
    assert(!rules[0].conflicts(with: rules[3]))
    var duplicate = rules[3]
    duplicate.zone = "Left"
    assert(rules[0].conflicts(with: duplicate))
    var near = EdgeSlide()
    let edge = Trace(xy: [0.23, 0.5])
    assert(near.update(edge, x: 0.23, y: 0.47, rules: rules) == nil)
    assert(near.update(edge, x: 0.23, y: 0.43, rules: rules)?.0 == "Volume up")
    assert(near.update(Trace(xy: [0.25, 0.5]), x: 0.25, y: 0.3, rules: rules) == nil)
    assert(stripIndex(x: 0.5, y: 0.23, edge: "Top") != nil)
    assert(stripIndex(x: 0.5, y: 0.24, edge: "Top") == nil)
    var slide = EdgeSlide()
    let origin = Trace(xy: [0.1, 0.6])
    assert(slide.update(origin, x: 0.1, y: 0.59, rules: rules) == nil)
    assert(slide.update(origin, x: 0.1, y: 0.5, rules: rules)?.0 == "Volume up")
    assert(slide.update(origin, x: 0.1, y: 0.4, rules: rules)?.1 ?? 0 > 0.09)
    assert(slide.update(origin, x: 0.1, y: 0.45, rules: rules)?.0 == "Volume down")
    slide = EdgeSlide()
    assert(slide.update(Trace(xy: [0.5, 0.6]), x: 0.5, y: 0.3, rules: rules) == nil)
    assert(
      slide.update(Trace(xy: [0.9, 0.6]), x: 0.9, y: 0.7, rules: rules)?.0 == "Brightness down")
    let letter = Trace(xy: [0.2, 0.15, 0.21, 0.45, 0.2, 0.74, 0.23, 0.77, 0.69, 0.76])
    assert(match(letter, rules, 0.13)?.app == "/System/Applications/Calculator.app")
    assert(match(Trace(xy: [0.2, 0.15, 0.2, 0.74]), rules, 0.13) == nil)
    assert(match(rules[0].trace, rules, 0.13)?.id == rules[0].id)
    assert(match(Trace(xy: [0.1, 0.4]), rules, 0.13)?.id == rules[2].id)
    assert(match(Trace(xy: [0.1, 0.4], fingers: 2), rules, 0.13) == nil)
    assert(match(Trace(xy: [0.5, 0.8, 0.5, 0.2]), rules, 0.13) == nil)
    assert(match(rules[0].trace, rules + rules, 0.13) == nil)
    assert(match(Trace(), rules, 0.13) == nil)
    let app = Rule(
      name: "Letter W", action: "Open app", app: "/Applications/Test.app",
      trace: Trace(xy: [0, 0, 0.25, 1, 0.5, 0.3, 0.75, 1, 1, 0]))
    let drawn = Trace(xy: [0.1, 0.1, 0.31, 0.9, 0.5, 0.35, 0.7, 0.9, 0.89, 0.12])
    assert(match(drawn, rules + [app], 0.13)?.id == app.id)
    var two = app
    two.trace.fingers = 2
    assert(match(drawn, [two], 0.13) == nil)
    assert(match(Trace(xy: drawn.xy, fingers: 2), [two], 0.13)?.id == two.id)
    let saved = try! JSONEncoder().encode(app)
    assert(try! JSONDecoder().decode(Rule.self, from: saved).trace == app.trace)
    var line = Trace()
    for i in 0..<200 { line.add(Float(i) / 200, 0.5 + 0.4 * sin(Float(i) / 10), 1) }
    let many = (0..<25).map {
      Rule(name: "test", action: "Volume up", trace: Trace(xy: line.xy + [Float($0) / 25, 0.2]))
    }
    let start = DispatchTime.now().uptimeNanoseconds
    var hits = 0
    for _ in 0..<1000 { if match(line, many, 0.13) != nil { hits += 1 } }
    print(
      "25 rules, 200 points, µs per match:",
      Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6, "hits", hits)
  }
}
