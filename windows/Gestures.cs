using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text.Json;

namespace Tactra;

sealed class Rule
{
    public string Name { get; set; } = "";
    public string App { get; set; } = "";
    public string Action { get; set; } = "Open app";
    public int Fingers { get; set; } = 1;
    public string Zone { get; set; } = "Anywhere";
    public float[] Path { get; set; } = [];
}

sealed class Strip
{
    public int Count { get; set; }
    public string[] Apps { get; set; } = new string[8];
    public int Fingers { get; set; } = 1;
    public double Depth { get; set; } = .20;
    public double Size { get; set; } = 48;
    public double Gap { get; set; } = 24;
    public double Speed { get; set; } = 1;
    public bool Haptics { get; set; }
}

sealed class ControlSettings
{
    public double Speed { get; set; } = 1;
    public int Fingers { get; set; } = 1;
    public double Width { get; set; } = .2;
    public bool Haptics { get; set; }
}

sealed class Settings
{
    public bool SetupSeen { get; set; }
    public bool Enabled { get; set; }
    public bool Lock { get; set; } = true;
    public int Modifier { get; set; } = 0xA3;
    public bool Swap { get; set; }
    public bool Lights { get; set; }
    public bool Haptics { get; set; }
    public double Tolerance { get; set; } = .13;
    public Strip[] Strips { get; set; } = [new(), new()];
    public ControlSettings[] Levels { get; set; } = [new(), new(), new() { Fingers = 2 }];
    public List<Rule> Rules { get; set; } = [];
    public static readonly string Folder = System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Tactra");
    static readonly string FileName = System.IO.Path.Combine(Folder, "settings.json");
    public static bool Executable(string? path) => !string.IsNullOrWhiteSpace(path) && System.IO.Path.IsPathFullyQualified(path) && path.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) && !path.StartsWith(@"\\");
    public static Settings Load()
    {
        if (File.Exists(FileName))
        {
            var s = JsonSerializer.Deserialize<Settings>(File.ReadAllText(FileName)) ?? throw new InvalidDataException();
            if (s.Modifier is not (0xA3 or 0xA2 or 0xA5 or 0xA1) || s.Tolerance is < .07 or > .2 ||
                s.Strips.Length != 2 || s.Levels.Length != 3 || s.Levels[1].Fingers == s.Levels[2].Fingers ||
                s.Strips.Any(x => x.Apps.Length != 8 || x.Count is < 0 or > 8 || x.Fingers is < 1 or > 3 || x.Depth is < .08 or > .32 || x.Size is < 32 or > 80 || x.Gap is < 8 or > 44 || x.Speed is < .5 or > 2) ||
                s.Levels.Any(x => x.Fingers is < 1 or > 3 || x.Width is < .08 or > .32 || x.Speed is < .25 or > 3) ||
                s.Rules.Any(x => x.Path.Length is < 2 or > 8192 || x.Path.Length % 2 != 0 || x.Fingers is < 1 or > 3 || string.IsNullOrWhiteSpace(x.Name)))
                throw new InvalidDataException("Invalid gesture settings.");
            if (s.Enabled) s.SetupSeen = true;
            return s;
        }
        var fresh = new Settings();
        var legacy = System.IO.Path.Combine(Folder, "gestures.txt");
        if (File.Exists(legacy))
        {
            foreach (var line in File.ReadLines(legacy))
            {
                var columns = line.Split('\t');
                var points = columns.Skip(1).SelectMany(pair => pair.Split(',')).Select(v => float.Parse(v, System.Globalization.CultureInfo.InvariantCulture)).ToArray();
                if (!Executable(columns[0]) || points.Length is < 4 or > 8192 || points.Length % 2 != 0 || !points.All(float.IsFinite)) throw new InvalidDataException("Unreadable legacy gesture.");
                fresh.Rules.Add(new() { App = columns[0], Name = System.IO.Path.GetFileNameWithoutExtension(columns[0]), Path = points });
            }
        }
        else
        {
            fresh.Rules.Add(new() { Name = "Play or pause", Zone = "Left", Action = "Play or pause", Path = [.1f, .5f] });
            fresh.Rules.Add(new() { Name = "L · Calculator", App = System.IO.Path.Combine(Environment.SystemDirectory, "calc.exe"), Path = [.32f, .3f, .32f, .78f, .72f, .78f] });
            fresh.Strips[0].Count = 3;
            fresh.Strips[0].Apps[0] = System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "explorer.exe");
            fresh.Strips[0].Apps[1] = System.IO.Path.Combine(Environment.SystemDirectory, "notepad.exe");
            fresh.Strips[0].Apps[2] = System.IO.Path.Combine(Environment.SystemDirectory, "calc.exe");
        }
        return fresh;
    }
    public void Save()
    {
        Directory.CreateDirectory(Folder);
        File.WriteAllText(FileName + ".tmp", JsonSerializer.Serialize(this));
        File.Move(FileName + ".tmp", FileName, true);
    }
}

sealed class Gestures(Settings settings)
{
    [DllImport("tactra_core", CallingConvention = CallingConvention.Cdecl)]
    static extern float tactra_score(float[] a, nuint n, float[] b, nuint m);
    public static float Score(float[] a, float[] b) => tactra_score(a, (nuint)a.Length / 2, b, (nuint)b.Length / 2);
    public readonly List<float> Path = [];
    public Action<int, double> Adjust = (_, _) => { };
    public Action<int, int, double> Hover = (_, _, _) => { };
    public Action<string> Launch = _ => { };
    public Action<string> Notice = _ => { };
    public Action<Rule> Matched = _ => { };
    public Action<float[], int>? Teaching;
    int row = -1, slot = -1, level = -1, fingers;
    double last, position;
    bool cancelled, relative;
    double Left => settings.Levels[settings.Swap ? 1 : 0].Width;
    double Right => 1 - settings.Levels[settings.Swap ? 0 : 1].Width;
    string Zone(double x, double y) => x < Left ? "Left" : x > Right ? "Right" : y < settings.Strips[0].Depth ? "Top" : y > 1 - settings.Strips[1].Depth ? "Bottom" : "Center";
    public void Clear()
    {
        Path.Clear(); row = slot = level = -1; fingers = 0; cancelled = relative = false;
    }
    public void Cancel() { Clear(); cancelled = true; Notice("Selection cancelled"); }
    public void Move(double x, double y, int n, bool mouse = false)
    {
        if (cancelled || n is < 1 or > 3 || !double.IsFinite(x + y)) return;
        if (!mouse && (x is < 0 or > 1 || y is < 0 or > 1)) return;
        relative = mouse;
        if (Teaching == null && !mouse)
        {
            int edge = y < .5 ? 0 : 1;
            var strip = settings.Strips[edge];
            bool band = Math.Min(y, 1 - y) <= strip.Depth + .035 && x >= Left && x <= Right && strip.Count > 0 && n == strip.Fingers;
            if (level >= 0 && (band || n > fingers || (x < Left && Path[0] > Right - .035) || (x > Right && Path[0] < Left + .035))) Clear();
            if (row < 0 && band && (Path.Count == 0 || (n > fingers && (edge == 0 ? Path[1] : 1 - Path[1]) <= strip.Depth + .035)))
            {
                row = edge; last = position = x; fingers = n;
            }
            if (row >= 0)
            {
                strip = settings.Strips[row];
                if ((row == 0 ? y : 1 - y) > Math.Min(.4, strip.Depth + .18) || n > strip.Fingers) { Cancel(); return; }
                if (n < strip.Fingers) return;
                position = x <= Left ? Left : x >= Right ? Right : Math.Clamp(position + (x - last) * strip.Speed, Left, Right);
                last = x;
                var t = (position - Left) / (Right - Left) * strip.Count;
                slot = Math.Clamp((int)t, 0, strip.Count - 1);
                Hover(row, slot, t - .5);
                return;
            }
            if (n > fingers && fingers > 0 && (x <= Left + .035 || x >= Right - .035)) Clear();
            if (level >= 0)
            {
                if (n == fingers && Math.Abs(last - y) >= .004)
                {
                    Adjust(level, (last - y) * settings.Levels[level].Speed);
                    last = y;
                }
                return;
            }
        }
        fingers = Math.Max(fingers, n);
        if (Path.Count < 8192 && (Path.Count == 0 || Math.Abs(Path[^2] - x) + Math.Abs(Path[^1] - y) > .002))
        {
            Path.Add((float)x); Path.Add((float)y);
        }
        if (Teaching != null || mouse || Path.Count < 4) return;
        var start = Path[0];
        var miss = Math.Max(0, Math.Min(start - Left, Right - start));
        var dy = Path[1] - y;
        if (miss > .035 || Math.Abs(dy) < .025 + miss || Math.Abs(x - start) > .8 * Math.Abs(dy) || Travel() > Math.Abs(dy) * 1.3) return;
        int control = (start < .5) ^ settings.Swap ? 0 : 1;
        if (control == 1 && settings.Lights && fingers == settings.Levels[2].Fingers) control = 2;
        if (settings.Levels[control].Fingers != fingers) return;
        level = control; last = y;
        Adjust(level, dy * settings.Levels[level].Speed);
    }
    double Travel()
    {
        double max = 0;
        for (int i = 2; i < Path.Count; i += 2) max = Math.Max(max, Math.Pow(Path[i] - Path[0], 2) + Math.Pow(Path[i + 1] - Path[1], 2));
        return Math.Sqrt(max);
    }
    public void Lift(bool released = false)
    {
        if (cancelled) { Clear(); return; }
        if (row >= 0)
        {
            string? exe = slot < 0 ? null : settings.Strips[row].Apps[slot];
            Clear();
            if (string.IsNullOrEmpty(exe)) Notice("Empty section"); else Launch(exe);
            return;
        }
        if (level >= 0) { Clear(); return; }
        if (Path.Count == 0) return;
        if (Teaching != null)
        {
            if (released) { var path = Path.ToArray(); var n = fingers; Clear(); Teaching(path, n); }
            return;
        }
        var tap = Travel() < .035;
        if (!released && !tap) return;
        string zone = relative ? "Anywhere" : Zone(Path[0], Path[1]);
        var points = Path.ToArray();
        var matches = settings.Rules.Where(r => r.Fingers == fingers && (r.Zone == "Anywhere" || r.Zone == zone) && (r.Path.Length == 2) == tap)
            .Select(r => (Rule: r, Distance: tap ? 0 : Score(points, r.Path))).OrderBy(r => r.Distance).Take(2).ToArray();
        Clear();
        if (matches.Length > 0 && matches[0].Distance < settings.Tolerance && (matches.Length == 1 || matches[1].Distance - matches[0].Distance > .018)) Matched(matches[0].Rule);
        else if (released) Notice("No clear match");
    }
}
