using System;
using System.Collections.Generic;
using Tactra;

var s = new Settings { Lights = true };
var g = new Gestures(s);
var events = new List<string>();
g.Adjust = (kind, delta) => events.Add($"{kind}/{Math.Sign(delta)}");
g.Launch = events.Add;
g.Matched = rule => events.Add(rule.Name);
void Expect(params string[] expected)
{
    if (!System.Linq.Enumerable.SequenceEqual(events, expected))
        throw new Exception($"Expected [{string.Join(",", expected)}], got [{string.Join(",", events)}]");
    events.Clear();
}
for (int i = 0; i < 2; i++)
{
    var strip = s.Strips[i];
    strip.Count = 3;
    strip.Apps = [$"{i}L", $"{i}M", $"{i}R", "", "", "", "", ""];
}
g.Move(.1, .5, 1);
g.Move(.1, .4, 1);
g.Move(.1, .6, 1);
g.Move(.9, .6, 1);
g.Move(.9, .5, 1);
g.Move(.5, .1, 1);
g.Lift();
Expect("0/1", "0/-1", "1/1", "0M");
s.Swap = true;
g.Move(.1, .6, 2);
g.Move(.1, .5, 2);
g.Lift();
g.Move(.9, .6, 1);
g.Move(.9, .5, 1);
g.Lift();
Expect("2/1", "0/1");
s.Levels[0].Fingers = 3;
foreach (int n in new[] { 1, 2, 3 })
{
    g.Move(.79, .5, n);
    g.Move(.79, .4, n);
    g.Lift(true);
}
Expect("0/1");
g.Move(.5, .9, 1);
g.Move(.5, .5, 1);
g.Lift();
g.Move(.5, .1, 1);
g.Cancel();
g.Lift(true);
Expect();
foreach (var speed in new[] { .5, 2.0 })
{
    s.Strips[1].Speed = speed;
    g.Move(.5, .9, 1);
    g.Move(.65, .9, 1);
    g.Lift();
}
Expect("1M", "1R");
var rule = new Rule { Name = "L", Path = [.32f, .3f, .32f, .78f, .72f, .78f] };
s.Rules.Add(rule);
void Draw()
{
    for (int i = 0; i < rule.Path.Length; i += 2) g.Move(rule.Path[i], rule.Path[i + 1], 1);
    g.Lift();
    Expect();
    g.Lift(true);
}
Draw();
Expect("L");
s.Rules.Add(rule);
Draw();
Expect();
g.Teaching = (points, n) => events.Add($"{points.Length}/{n}");
g.Move(.4, .1, 2);
g.Move(.6, .1, 2);
g.Lift();
Expect();
g.Lift(true);
Expect("4/2");
Console.WriteLine("Windows gesture simulations passed");
