using System;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Shapes;
using Microsoft.Win32;
using FilePath = System.IO.Path;

namespace Tactra;

sealed partial class Editor
{
    static string? Choose()
    {
        var dialog = new OpenFileDialog { Filter = "Applications|*.exe", CheckFileExists = true };
        return dialog.ShowDialog() == true && Settings.Executable(dialog.FileName) ? dialog.FileName : null;
    }
    void Select(int id)
    {
        index = id;
        if (id >= 0)
        {
            var r = s.Rules[id];
            draft = new() { Name = r.Name, App = r.App, Action = r.Action, Fingers = r.Fingers, Zone = r.Zone, Path = r.Path };
        }
        else draft = new();
        Navigate("Gestures");
    }
    Border Track(bool drawing)
    {
        pad.Background = new LinearGradientBrush(Paint("#192F4A").Color, Paint("#15505A").Color, 30);
        pad.Height = drawing ? 252 : 182;
        pad.SizeChanged -= ResizePad; pad.SizeChanged += ResizePad;
        var border = new Border { CornerRadius = new(18), Child = pad, ClipToBounds = true };
        Draw();
        return border;
    }
    void ClipPad(object? sender, EventArgs e)
    {
        if (pad.ActualWidth <= 0) return;
        var rect = new Rect(0, 0, pad.ActualWidth, pad.ActualHeight);
        if (pad.Clip is not RectangleGeometry clip || clip.Rect != rect) pad.Clip = new RectangleGeometry(rect, 18, 18);
    }
    void ResizePad(object sender, SizeChangedEventArgs e) { ClipPad(sender, e); Draw(); }
    void Draw()
    {
        double w = pad.ActualWidth, h = pad.Height;
        if (w <= 0 || !double.IsFinite(h)) return;
        pad.Children.Clear();
        void Place(FrameworkElement shape, double x, double y) { Canvas.SetLeft(shape, x); Canvas.SetTop(shape, y); pad.Children.Add(shape); }
        if (page == "Gestures")
        {
            ReadOnlySpan<float> path = engine.Path.Count > 0
                ? System.Runtime.InteropServices.CollectionsMarshal.AsSpan(engine.Path) : draft.Path;
            if (path.IsEmpty) { Place(Text("Record a gesture to see its path", 15, Brushes.White), w / 2 - 105, h / 2 - 12); return; }
            double left = path[0], rightmost = left, top = path[1], bottom = top;
            for (int i = 2; i < path.Length; i += 2)
            {
                left = Math.Min(left, path[i]);
                rightmost = Math.Max(rightmost, path[i]);
                top = Math.Min(top, path[i + 1]);
                bottom = Math.Max(bottom, path[i + 1]);
            }
            double dx = rightmost - left, dy = bottom - top;
            double scale = Math.Min((w - 66) / Math.Max(.001, dx), (h - 66) / Math.Max(.001, dy));
            var line = new Polyline { Stroke = Paint("#90FFEE"), StrokeThickness = 5, StrokeLineJoin = PenLineJoin.Round, StrokeEndLineCap = PenLineCap.Round };
            var points = new PointCollection(path.Length / 2);
            for (int i = 0; i < path.Length; i += 2)
                points.Add(new Point(w / 2 + (path[i] - left - dx / 2) * scale, h / 2 + (path[i + 1] - top - dy / 2) * scale));
            points.Freeze();
            line.Points = points;
            pad.Children.Add(line);
            var p = line.Points[0]; var end = line.Points[^1];
            Place(new Ellipse { Stroke = Brushes.White, StrokeThickness = 2, Width = 16, Height = 16 }, p.X - 8, p.Y - 8);
            Place(new Ellipse { Fill = Brushes.White, Width = 10, Height = 10 }, end.X - 5, end.Y - 5);
            return;
        }
        double l = w * s.Levels[s.Swap ? 1 : 0].Width, r = w * s.Levels[s.Swap ? 0 : 1].Width;
        void Area(double x, double y, double width, double height, bool active, string text)
        {
            Place(new Border { Width = width, Height = height, BorderBrush = Paint("#70FFFFFF"), BorderThickness = new(.5), Background = active ? Paint("#6630D5CA") : Brushes.Transparent, Child = new TextBlock { Text = text, Foreground = Brushes.White, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center } }, x, y);
        }
        int side = page == names[0] ? 0 : 1;
        bool strip = page == "App strips", right = (side == 1) ^ s.Swap;
        Area(0, 0, l, h, !strip && !right, "↕"); Area(w - r, 0, r, h, !strip && right, "↕");
        for (int i = 0; i < 2; i++)
        {
            var band = s.Strips[i]; double depth = h * band.Depth;
            for (int j = 0; j < band.Count; j++)
            {
                double cell = (w - r - l) / band.Count;
                Area(l + cell * j, i == 0 ? 0 : h - depth, cell, depth, strip && i == row, (j + 1).ToString());
            }
        }
        var title = Text(strip ? "Move here to cancel" : "Draw here", 14, Brushes.White);
        title.Width = w - l - r; title.TextAlignment = TextAlignment.Center; Place(title, l, h / 2 - 10);
    }
    void GestureEditor()
    {
        var name = new TextBox { Text = draft.Name, FontSize = 21, FontWeight = FontWeights.SemiBold, Foreground = ink, Background = Brushes.Transparent, BorderThickness = new(0), VerticalAlignment = VerticalAlignment.Center, ToolTip = "Gesture name", MaxLength = 100 };
        name.TextChanged += (_, _) => draft.Name = name.Text;
        var record = Btn(engine.Teaching == null ? "●  Record gesture" : "Cancel recording", () =>
        {
            if (engine.Teaching != null) { StopRecording(); Render(); return; }
            engine.Teaching = (points, n) =>
            {
                draft.Path = points; draft.Fingers = n; StopRecording(); Render(); status.Text = "Choose an action and save the gesture.";
            };
            input.Register(); Render();
        });
        Add(Pair(name, record));
        Add(Text($"Hold {KeyName} and draw, then release to {(engine.Teaching == null ? "run" : "record")} the gesture.", 14, muted));
        Add(Track(true));
        string[] actions = ["Open app", "Play or pause", "Mute", "Next track", "Previous track", "Volume up", "Volume down", "Brightness up", "Brightness down"];
        var selector = Pick(actions, Array.IndexOf(actions, draft.Action), i => { draft.Action = actions[i]; Render(); });
        var action = Line(selector);
        if (draft.Action == "Open app")
        {
            var label = Text(draft.App == "" ? "Choose app…" : FilePath.GetFileNameWithoutExtension(draft.App));
            label.MaxWidth = 133;
            action.Children.Add(Btn(label, () =>
            {
                if (Choose() is string file) { draft.App = file; if (draft.Name == "") draft.Name = FilePath.GetFileNameWithoutExtension(file); Render(); }
            }));
        }
        string[] zones = ["Anywhere", "Left", "Right", "Center", "Top", "Bottom"];
        Group(Pair(Text("Action"), action), Pair(Text("Start region"), Pick(zones, Array.IndexOf(zones, draft.Zone), i => draft.Zone = zones[i])), Fingers(draft.Fingers, n => draft.Fingers = n));
        save = () =>
        {
            if (engine.Teaching != null || draft.Path.Length < 2 || string.IsNullOrWhiteSpace(draft.Name) || (draft.Action == "Open app" && !Settings.Executable(draft.App))) { status.Text = "Enter a name, record a gesture and choose an action."; return; }
            if (draft.Path.Length == 2 && draft.Zone == "Anywhere") { status.Text = "Choose a specific region for a tap."; return; }
            if (s.Rules.Where((r, i) => i != index && r.Fingers == draft.Fingers && (r.Zone == draft.Zone || r.Zone == "Anywhere" || draft.Zone == "Anywhere")).Any(r => r.Path.Length == 2 && draft.Path.Length == 2 || Gestures.Score(r.Path, draft.Path) < .05)) { status.Text = "A similar gesture already exists."; return; }
            if (index < 0) { index = s.Rules.Count; s.Rules.Add(draft); } else s.Rules[index] = draft;
            Select(index); status.Text = "Gesture saved"; Persist();
        };
        var delete = Btn("Delete", () =>
        {
            if (MessageBox.Show("Delete this gesture?", "Tactra", MessageBoxButton.YesNo) != MessageBoxResult.Yes) return;
            s.Rules.RemoveAt(index); Select(s.Rules.Count - 1); Persist();
        });
        delete.Visibility = index < 0 ? Visibility.Hidden : Visibility.Visible;
        Add(Pair(delete, Btn("Save gesture", save, true)));
    }
    FrameworkElement Fingers(int count, Action<int> set) => Pair(Text("Fingers"), Pick(["1", "2", "3"], count - 1, i => set(i + 1)));
    FrameworkElement Haptics(bool value, Action<bool> set)
    {
        var b = Toggle(hardware.HasHaptics ? "Haptic feedback" : "Touchpad haptics unavailable", value, set);
        b.IsEnabled = hardware.HasHaptics; return b;
    }
    void General()
    {
        Group(Pair(Text("Modifier"), Pick(modifiers.Values.ToArray(), Array.IndexOf(modifiers.Keys.ToArray(), s.Modifier), i => { input.Stop(); s.Modifier = modifiers.Keys.ElementAt(i); })),
            Toggle("Pause pointer while drawing", s.Lock, v => s.Lock = v),
            SliderRow("Match tolerance", s.Tolerance, .07, .20, .01, v => s.Tolerance = v),
            Haptics(s.Haptics, v => s.Haptics = v));
        Group(Text("Background gestures", 16, ink, true), Text("Close this window with Ctrl+W. Reopen it from the system tray.", 13, muted),
            Text("Press Escape or click to cancel a gesture.", 13, muted),
            Btn("Open Windows touchpad settings", () => System.Diagnostics.Process.Start(
                new System.Diagnostics.ProcessStartInfo("ms-settings:devices-touchpad") { UseShellExecute = true })?.Dispose()));
    }
    void Levels(int id)
    {
        var item = s.Levels[id];
        if (id == 2)
        {
            Add(Toggle("Enable keyboard light gestures", s.Lights, v => { s.Lights = v; Render(); }));
            if (!hardware.HasLights) Add(Text("No compatible Dynamic Lighting keyboard detected.", 13, muted));
            if (!s.Lights) return;
        }
        bool right = (id != 0) ^ s.Swap;
        Add(Text($"Hold {KeyName} and slide up or down along the {(right ? "right" : "left")} edge.", 14, muted));
        if (id != 2) Add(Pair(Text("Edge"), Pick(["Left", "Right"], right ? 1 : 0, i => { s.Swap = (i == 1) ^ (id == 1); Render(); })));
        Add(Track(false));
        var edge = s.Levels[id == 2 ? 1 : id];
        Group(Fingers(item.Fingers, n =>
        {
            if (id != 0 && s.Levels[3 - id].Fingers == n) s.Levels[3 - id].Fingers = item.Fingers;
            item.Fingers = n; Render();
        }), SliderRow("Sensitivity", item.Speed, .25, 3, .25, v => item.Speed = v, "×"),
        SliderRow("Edge width", edge.Width, .08, .32, .01, v => { edge.Width = v; Draw(); }, "%"), Haptics(item.Haptics, v => item.Haptics = v));
        Add(Btn("Reset speed and width", () => { edge.Width = .2; item.Speed = 1; Persist(); Render(); }));
    }
    void Strips()
    {
        var band = s.Strips[row];
        Add(Pair(Pick(["Top", "Bottom"], row, i => { row = i; Render(); }), Line(Text("Sections"), Pick(["Off", "1", "2", "3", "4", "5", "6", "7", "8"], band.Count, i => { band.Count = i; Render(); }))));
        if (band.Count == 0) { Add(Text("Choose a section count to enable this strip.", 14, muted)); return; }
        Add(Text($"Hold {KeyName}, slide across the strip and lift to open. Move inward to cancel.", 13, muted));
        Add(Pair(Fingers(band.Fingers, n => band.Fingers = n), Pick(["Apps", "Appearance & speed"], appearance ? 1 : 0, i => { appearance = i == 1; Render(); })));
        Add(Track(false));
        if (appearance)
        {
            Group(SliderRow("Icon size", band.Size, 32, 80, 2, v => band.Size = v, " px"),
                SliderRow("Spacing", band.Gap, 8, 44, 2, v => band.Gap = v, " px"),
                SliderRow("Swipe speed", band.Speed, .5, 2, .05, v => band.Speed = v, "×"),
                Btn("Reset appearance and speed", () => { band.Size = 48; band.Gap = 24; band.Speed = 1; Persist(); Render(); }));
            return;
        }
        var slots = new UniformGrid { Rows = 1, Columns = band.Count };
        for (int i = 0; i < band.Count; i++)
        {
            int slot = i; var path = band.Apps[i];
            var stack = new StackPanel { Margin = new(2) };
            var content = new StackPanel();
            if (!string.IsNullOrEmpty(path)) content.Children.Add(Picture(AppIcon(path), 32));
            var label = Text(string.IsNullOrEmpty(path) ? "+ Add" : FilePath.GetFileNameWithoutExtension(path), 12);
            label.TextAlignment = TextAlignment.Center; content.Children.Add(label);
            var pick = Btn(content, () => { if (Choose() is string exe) { band.Apps[slot] = exe; Persist(); Render(); } });
            pick.Padding = new(3, 10, 3, 10); pick.Height = 74; pick.ToolTip = path;
            stack.Children.Add(pick);
            var clear = Btn("Clear", () => { band.Apps[slot] = ""; Persist(); Render(); });
            clear.FontSize = 11; clear.Padding = new(2, 6, 2, 6); clear.Background = Brushes.Transparent;
            stack.Children.Add(clear); slots.Children.Add(stack);
        }
        Group(slots, SliderRow("Strip depth", band.Depth, .08, .32, .01, v => { band.Depth = v; Draw(); }, "%"), Haptics(band.Haptics, v => band.Haptics = v));
    }
}
