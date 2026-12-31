using System;
using System.Diagnostics;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Threading;

namespace Tactra;

sealed partial class Editor
{
    int shownRow = -1, shownSlot = -1;
    readonly Border[] cells = new Border[8];
    readonly ScaleTransform[] scales = new ScaleTransform[8];
    readonly TranslateTransform[] shifts = new TranslateTransform[8];
    int meter = -1;
    readonly ProgressBar bar = new() { Minimum = 0, Maximum = 1, Width = 150, Height = 7, VerticalAlignment = VerticalAlignment.Center };
    readonly TextBlock percent = new() { VerticalAlignment = VerticalAlignment.Center, Width = 42, TextAlignment = TextAlignment.Right };
    void HideHud()
    {
        hide.Stop();
        hud.Hide();
        hud.Content = null;
        if (bar.Parent is StackPanel panel) panel.Children.Clear();
        ClearStrip();
        meter = -1;
        feedbackId++;
    }
    void ClearStrip()
    {
        if (shownRow < 0) return;
        Array.Clear(cells);
        Array.Clear(scales);
        Array.Clear(shifts);
        shownRow = shownSlot = -1;
    }
    void Present(FrameworkElement content, bool top, bool transient)
    {
        var area = SystemParameters.WorkArea;
        var surface = Panel(content, 12);
        surface.Background = Paint("#ED1D2933");
        surface.BorderThickness = new(1); surface.BorderBrush = Paint("#55FFFFFF");
        surface.Measure(new Size(area.Width, area.Height));
        hud.Content = surface;
        hud.Left = area.Left + (area.Width - surface.DesiredSize.Width) / 2;
        hud.Top = top ? area.Top + 20 : area.Bottom - surface.DesiredSize.Height - 30;
        if (!hud.IsVisible) hud.Show();
        hide.Stop(); if (transient) hide.Start();
    }
    void Notice(string message)
    {
        HideHud(); status.Text = message;
        var label = Text(message, 14, Brushes.White, true);
        label.MaxWidth = 480; label.TextWrapping = TextWrapping.Wrap;
        Present(label, true, true);
    }
    void Hover(int edge, int slot, double position)
    {
        var band = s.Strips[edge];
        if (shownRow != edge)
        {
            HideHud(); shownRow = edge;
            var line = new StackPanel { Orientation = Orientation.Horizontal };
            double width = Math.Min(band.Size + band.Gap, (SystemParameters.WorkArea.Width - 48) / band.Count);
            double size = Math.Min(band.Size, width - 8);
            for (int i = 0; i < band.Count; i++)
            {
                var path = band.Apps[i];
                var stack = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
                if (string.IsNullOrEmpty(path)) stack.Children.Add(Text("  +", 24, Brushes.White));
                else stack.Children.Add(Picture(AppIcon(path), size));
                var name = Text(string.IsNullOrEmpty(path) ? "Empty" : System.IO.Path.GetFileNameWithoutExtension(path), 12, Brushes.White, true);
                name.Width = width - 8; name.TextAlignment = TextAlignment.Center; name.Margin = new(0, 5, 0, 0); stack.Children.Add(name);
                var transform = new TransformGroup();
                transform.Children.Add(scales[i] = new ScaleTransform());
                transform.Children.Add(shifts[i] = new TranslateTransform());
                stack.RenderTransformOrigin = new Point(.5, .5); stack.RenderTransform = transform;
                cells[i] = new Border { Width = width, Height = size + 52, Child = stack, CornerRadius = new(12) };
                line.Children.Add(cells[i]);
            }
            Present(line, edge == 0, false);
        }
        if (slot != shownSlot)
        {
            if (shownSlot >= 0) cells[shownSlot].Background = Brushes.Transparent;
            cells[slot].Background = Paint("#407CD5FF"); shownSlot = slot;
            if (band.Haptics) hardware.Tick();
        }
        if (!SystemParameters.ClientAreaAnimation) return;
        for (int i = 0; i < band.Count; i++)
        {
            double focus = Math.Max(0, 1 - Math.Abs(i - position) / 1.4);
            scales[i].ScaleX = scales[i].ScaleY = 1 + .12 * focus;
            shifts[i].Y = (edge == 0 ? 8 : -8) * focus;
        }
    }
    void Adjust(int kind, double delta)
    {
        int stamp = ++feedbackId;
        void ShowLevel(double value)
        {
            if (stamp != feedbackId) return;
            if (meter != kind)
            {
                ClearStrip(); meter = kind;
                if (bar.Parent is StackPanel previous) previous.Children.Clear();
                percent.Foreground = Brushes.White; bar.Foreground = accent;
                Present(Line(Text(names[kind], 13, Brushes.White, true), bar, percent), true, true);
            }
            bar.Value = value; percent.Text = value.ToString("P0");
            hide.Stop(); hide.Start();
        }
        if (s.Levels[kind].Haptics) hardware.Tick();
        try
        {
            if (kind == 1) hardware.Display(delta, ShowLevel, msg => { if (stamp == feedbackId) Notice(msg); });
            else ShowLevel(hardware.Change(kind, delta));
        }
        catch (Exception ex) { Notice(ex.Message); }
    }
    void Execute(Rule rule)
    {
        switch (rule.Action)
        {
            case "Open app": Launch(rule.App); return;
            case "Brightness up": Adjust(1, .0625); return;
            case "Brightness down": Adjust(1, -.0625); return;
            case "Volume up": Adjust(0, .0625); return;
            case "Volume down": Adjust(0, -.0625); return;
        }
        byte code = rule.Action switch { "Play or pause" => 179, "Mute" => 173, "Next track" => 176, "Previous track" => 177, _ => 0 };
        if (code != 0) { keybd_event(code, 0, 0, 0); keybd_event(code, 0, 2, 0); }
    }
    void Launch(string file)
    {
        HideHud();
        if (!Settings.Executable(file) || !File.Exists(file)) { Notice("Application missing. Choose it again."); return; }
        try
        {
            nint found = 0;
            foreach (var process in Process.GetProcessesByName(System.IO.Path.GetFileNameWithoutExtension(file)))
            {
                using (process)
                {
                    try { if (process.MainWindowHandle != 0 && string.Equals(process.MainModule?.FileName, file, StringComparison.OrdinalIgnoreCase)) found = process.MainWindowHandle; }
                    catch (System.ComponentModel.Win32Exception) { }
                    catch (InvalidOperationException) { }
                }
            }
            if (found != 0) { ShowWindow(found, 9); SetForegroundWindow(found); }
            else Process.Start(new ProcessStartInfo(file) { UseShellExecute = true })?.Dispose();
        }
        catch (Exception ex) { Notice(ex.Message); }
    }
}
