using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Shapes;
using System.Windows.Threading;
using Forms = System.Windows.Forms;
using Path = System.IO.Path;

namespace Tactra;

public partial class App : Application
{
    Mutex? singleton;
    readonly EventWaitHandle reopen = new(false, EventResetMode.AutoReset, @"Local\Tactra.Reopen");
    readonly EventWaitHandle installing = new(false, EventResetMode.AutoReset, @"Local\Tactra.Install");
    protected override void OnStartup(StartupEventArgs args)
    {
        base.OnStartup(args);
        singleton = new Mutex(true, @"Local\Tactra.Desktop", out bool fresh);
        if (!fresh) { reopen.Set(); Shutdown(); return; }
        try
        {
            var editor = new Editor(Settings.Load());
            MainWindow = editor;
            ThreadPool.RegisterWaitForSingleObject(reopen, (_, _) => Dispatcher.InvokeAsync(editor.Restore), null, Timeout.Infinite, false);
            ThreadPool.RegisterWaitForSingleObject(installing, (_, _) => Dispatcher.InvokeAsync(editor.Quit), null, Timeout.Infinite, false);
            editor.Show();
        }
        catch (Exception ex) { MessageBox.Show(ex.Message, "Tactra could not start"); Shutdown(1); }
    }
}

sealed partial class Editor : Window
{
    readonly Settings s;
    readonly Gestures engine;
    readonly Hardware hardware = new();
    readonly Forms.NotifyIcon tray;
    readonly System.Drawing.Icon logo;
    readonly StackPanel sidebar = new(), body = new();
    readonly TextBlock status;
    readonly Canvas pad = new() { ClipToBounds = true };
    readonly ScrollViewer scroll;
    readonly Window hud = new() { WindowStyle = WindowStyle.None, AllowsTransparency = true, Background = Brushes.Transparent, ShowActivated = false, ShowInTaskbar = false, Topmost = true, ResizeMode = ResizeMode.NoResize, IsHitTestVisible = false, SizeToContent = SizeToContent.WidthAndHeight };
    readonly DispatcherTimer hide = new() { Interval = TimeSpan.FromMilliseconds(950) };
    readonly Dictionary<string, ImageSource> icons = new();
    readonly Brush ink, muted, card, button, accent = Paint("#1677EA"), selected;
    readonly string[] names = ["Volume", "Brightness", "Keyboard lights"];
    readonly Dictionary<int, string> modifiers = new() { { 0xA3, "Right Ctrl" }, { 0xA2, "Left Ctrl" }, { 0xA5, "Right Alt" }, { 0xA1, "Right Shift" } };
    string KeyName => modifiers[s.Modifier];
    Input input = null!;
    string page = "Gestures";
    int row, index;
    bool appearance, quitting;
    Rule draft = new();
    Action save = () => { };
    int feedbackId;
    static SolidColorBrush Paint(string hex) => new((Color)ColorConverter.ConvertFromString(hex));
    static ImageSource IconImage(System.Drawing.Icon icon) => Imaging.CreateBitmapSourceFromHIcon(icon.Handle, Int32Rect.Empty, System.Windows.Media.Imaging.BitmapSizeOptions.FromEmptyOptions());
    ImageSource AppIcon(string? exe)
    {
        if (!Settings.Executable(exe)) return Icon;
        if (icons.TryGetValue(exe!, out var image)) return image;
        try
        {
            using var icon = System.Drawing.Icon.ExtractAssociatedIcon(exe!);
            if (icon != null)
            {
                if (icons.Count >= 64) icons.Remove(icons.Keys.First());
                return icons[exe!] = IconImage(icon);
            }
        }
        catch (Exception) { }
        return Icon;
    }
    [DllImport("dwmapi")] static extern int DwmSetWindowAttribute(nint h, int attr, ref int value, int size);
    [DllImport("dwmapi")] static extern int DwmExtendFrameIntoClientArea(nint h, int[] margins);
    [DllImport("user32")] static extern bool SetForegroundWindow(nint window);
    [DllImport("user32")] static extern bool ShowWindow(nint window, int cmd);
    [DllImport("user32")] static extern void keybd_event(byte key, byte scan, uint flags, nuint extra);
    public Editor(Settings settings)
    {
        s = settings;
        engine = new(s);
        Title = "Tactra"; Width = 890; Height = 715; MinWidth = 790; MinHeight = 580;
        WindowStartupLocation = WindowStartupLocation.CenterScreen;
        FontFamily = new("Segoe UI Variable Text, Segoe UI"); FontSize = 14;
        bool dark = Microsoft.Win32.Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme", 1) is 0;
        ink = Paint(dark ? "#F5F7FA" : "#20282E"); muted = Paint(dark ? "#B7C3CB" : "#51626A");
        card = Paint(dark ? "#C422282C" : "#CEFFFFFF"); button = Paint(dark ? "#344047" : "#E3EAED"); selected = Paint(dark ? "#234367" : "#CDE5FF");
        Application.Current.Resources["Ink"] = ink; Application.Current.Resources["ButtonFill"] = button;
        Foreground = ink; Background = Paint(dark ? "#202527" : "#F1F5F7");
        logo = System.Drawing.Icon.ExtractAssociatedIcon(Environment.ProcessPath!) ?? (System.Drawing.Icon)System.Drawing.SystemIcons.Application.Clone();
        Icon = IconImage(logo);
        tray = new Forms.NotifyIcon { Icon = logo, Text = "Tactra", Visible = true, ContextMenuStrip = new Forms.ContextMenuStrip() };
        tray.MouseClick += (_, e) => { if (e.Button == Forms.MouseButtons.Left) Restore(); };
        tray.ContextMenuStrip.Items.Add("Open Tactra", null, (_, _) => Restore());
        tray.ContextMenuStrip.Items.Add("Pause or resume gestures", null, (_, _) => Enable(!s.Enabled));
        tray.ContextMenuStrip.Items.Add("Quit Tactra", null, (_, _) => Quit());
        var layout = new DockPanel { Margin = new(10) };
        var left = Panel(new ScrollViewer { Content = sidebar, VerticalScrollBarVisibility = ScrollBarVisibility.Auto }, 16);
        left.Width = 238; DockPanel.SetDock(left, Dock.Left); layout.Children.Add(left);
        var right = new DockPanel { Margin = new(28, 15, 21, 14) };
        status = Text("", 13, muted); status.TextWrapping = TextWrapping.Wrap; status.Margin = new(0, 8, 0, 0);
        DockPanel.SetDock(status, Dock.Bottom); right.Children.Add(status);
        scroll = new ScrollViewer { Content = body, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
        right.Children.Add(scroll); layout.Children.Add(right); Content = layout;
        hide.Tick += (_, _) => HideHud();
        SourceInitialized += (_, _) =>
        {
            var h = new WindowInteropHelper(this).Handle;
            var source = HwndSource.FromHwnd(h)!;
            int theme = dark ? 1 : 0, material = 2;
            DwmSetWindowAttribute(h, 20, ref theme, 4);
            if (DwmSetWindowAttribute(h, 38, ref material, 4) == 0 && DwmExtendFrameIntoClientArea(h, [-1, -1, -1, -1]) == 0)
            {
                source.CompositionTarget.BackgroundColor = Colors.Transparent;
                Background = Paint(dark ? "#88232A2C" : "#85F1F6F8");
            }
            bool pending = false;
            input = new(source, s, engine, () =>
            {
                if (pending || !IsVisible || page != "Gestures") return;
                pending = true;
                Dispatcher.InvokeAsync(() =>
                {
                    pending = false;
                    if (IsVisible && page == "Gestures") Draw();
                }, System.Windows.Threading.DispatcherPriority.Render);
            });
            if (!input.Register()) status.Text = "Windows input registration failed.";
        };
        engine.Matched = rule => { if (s.Haptics) hardware.Tick(); Execute(rule); };
        engine.Launch = Launch; engine.Notice = Notice; engine.Adjust = Adjust; engine.Hover = Hover;
        Loaded += async (_, _) =>
        {
            Select(s.Rules.Count - 1);
            if (!s.SetupSeen)
            {
                s.SetupSeen = true;
                Enable(MessageBox.Show(this,
                    $"Enable gestures while Tactra is running?\n\nHold {KeyName} and draw an L in the center to try Calculator. Windows does not require a separate permission prompt. Edge controls need a compatible touchpad.\n\nClosing the window keeps Tactra in the tray. You can pause gestures at any time.",
                    "Welcome to Tactra", MessageBoxButton.YesNo, MessageBoxImage.Question) == MessageBoxResult.Yes);
            }
            StartChecks();
            await hardware.Discover();
            if (IsVisible && page != "Gestures") Render();
        };
        Closing += (_, e) =>
        {
            if (quitting || Application.Current.Dispatcher.HasShutdownStarted) return;
            e.Cancel = true;
            Hide();
            StopRecording();
            ClearPage();
            icons.Clear();
        };
        Closed += (_, _) => { input?.Stop(); tray.Dispose(); logo.Dispose(); Application.Current.Shutdown(); };
        PreviewKeyDown += (_, e) =>
        {
            if (e.KeyboardDevice.Modifiers != ModifierKeys.Control) return;
            switch (e.Key)
            {
                case Key.W: Close(); break;
                case Key.N: Select(-1); break;
                case Key.S: if (page == "Gestures") save(); break;
                case Key.OemComma: Navigate("General"); break;
                default: return;
            }
            e.Handled = true;
        };
    }
    internal void Quit() { quitting = true; Close(); }
    internal void Restore() { Show(); WindowState = WindowState.Normal; Render(); Activate(); }
    void Persist() { try { s.Save(); } catch (Exception ex) { status.Text = "Cannot save settings. " + ex.Message; } }
    void Enable(bool enabled) { s.Enabled = enabled; StopRecording(); Persist(); Render(); }
    void StopRecording() { engine.Teaching = null; input.Register(); HideHud(); }
    void Navigate(string name) { if (name.StartsWith("Updates")) name = "Updates"; StopRecording(); page = name; status.Text = ""; Render(); }
    static TextBlock Text(string text, double size = 14, Brush? color = null, bool bold = false) => new()
    {
        Text = text,
        FontSize = size,
        Foreground = color ?? (Brush)Application.Current.Resources["Ink"],
        FontWeight = bold ? FontWeights.SemiBold : FontWeights.Normal,
        VerticalAlignment = VerticalAlignment.Center,
        TextTrimming = TextTrimming.CharacterEllipsis,
        ToolTip = text
    };
    static Image Picture(ImageSource image, double size) => new() { Source = image, Width = size, Height = size };
    static StackPanel Line(params UIElement[] items)
    {
        var line = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
        foreach (FrameworkElement item in items) { item.Margin = new(0, 0, 9, 0); line.Children.Add(item); }
        return line;
    }
    static DockPanel Pair(UIElement first, UIElement last)
    {
        var line = new DockPanel { Margin = new(0, 4, 0, 4) };
        DockPanel.SetDock(last, Dock.Right); line.Children.Add(last); line.Children.Add(first); return line;
    }
    Border Panel(UIElement item, int inset = 14) => new() { Background = card, CornerRadius = new(17), Padding = new(inset), Child = item };
    void Add(FrameworkElement item) { item.Margin = new(0, 0, 0, 14); body.Children.Add(item); }
    void Group(params FrameworkElement[] items)
    {
        var stack = new StackPanel();
        foreach (var item in items) { item.Margin = new(0, 6, 0, 6); stack.Children.Add(item); }
        Add(Panel(stack));
    }
    Button Btn(object title, Action click, bool primary = false)
    {
        var b = new Button { Content = title, VerticalContentAlignment = VerticalAlignment.Center };
        if (primary) { b.Background = accent; b.Foreground = Brushes.White; }
        b.Click += (_, _) => click(); return b;
    }
    CheckBox Toggle(string title, bool value, Action<bool> set)
    {
        var b = new CheckBox { Content = title, IsChecked = value, VerticalAlignment = VerticalAlignment.Center };
        b.Click += (_, _) => { set(b.IsChecked == true); Persist(); }; return b;
    }
    ComboBox Pick(string[] options, int current, Action<int> set)
    {
        var b = new ComboBox { ItemsSource = options, SelectedIndex = current, Padding = new(8, 5, 8, 5), MinWidth = 110, MaxWidth = 255 };
        b.SelectionChanged += (_, _) => { if (b.SelectedIndex >= 0) { set(b.SelectedIndex); Persist(); } }; return b;
    }
    FrameworkElement SliderRow(string title, double value, double lo, double hi, double step, Action<double> set, string suffix = "")
    {
        var label = Text("", 13, muted); label.Width = 67; label.TextAlignment = TextAlignment.Right;
        void ShowValue(double v) => label.Text = suffix == "%" ? v.ToString("P0") : v.ToString("0.##") + suffix;
        ShowValue(value);
        var slider = new Slider { Minimum = lo, Maximum = hi, Value = value, TickFrequency = step, IsSnapToTickEnabled = true, VerticalAlignment = VerticalAlignment.Center };
        System.Windows.Automation.AutomationProperties.SetName(slider, title);
        slider.ValueChanged += (_, e) => { set(e.NewValue); ShowValue(e.NewValue); };
        slider.AddHandler(Thumb.DragCompletedEvent, new DragCompletedEventHandler((_, _) => Persist()));
        slider.PreviewMouseLeftButtonUp += (_, _) => Persist();
        slider.KeyUp += (_, _) => Persist();
        var name = Text(title); name.Width = 125;
        var grid = Pair(slider, label); grid.Children.Insert(1, name); DockPanel.SetDock(name, Dock.Left);
        return grid;
    }
    void ClearPage()
    {
        paintTransfer = null;
        save = static () => { };
        if (pad.Parent is Border frame) frame.Child = null;
        pad.Children.Clear();
        sidebar.Children.Clear();
        body.Children.Clear();
    }
    void Render()
    {
        if (!IsVisible) return;
        ClearPage();
        scroll.ScrollToTop();
        var enabled = Toggle("Enable gestures", s.Enabled, Enable);
        enabled.ToolTip = "Enable gestures"; System.Windows.Automation.AutomationProperties.SetName(enabled, "Enable gestures");
        sidebar.Children.Add(Line(Picture(Icon, 36), Text("Tactra", 18, ink, true)));
        enabled.Margin = new(6, 12, 0, 12);
        sidebar.Children.Add(enabled);
        void Tab(object title, bool active, Action click)
        {
            var b = Btn(title, click); b.HorizontalContentAlignment = HorizontalAlignment.Stretch;
            b.Background = active ? selected : Brushes.Transparent; b.Margin = new(0, 2, 0, 2); sidebar.Children.Add(b);
        }
        void Nav(string title, string glyph)
        {
            Tab(Line(new TextBlock { Text = glyph, FontFamily = new("Segoe MDL2 Assets"), Foreground = accent, Width = 20, VerticalAlignment = VerticalAlignment.Center }, Text(title, 14, ink, page == title)), page == title, () => Navigate(title));
        }
        Nav("App strips", "\uE8A9"); Nav(names[0], "\uE767"); Nav(names[1], "\uE706"); Nav(names[2], "\uE765");
        sidebar.Children.Add(new Separator { Margin = new(0, 10, 0, 10) });
        sidebar.Children.Add(Pair(Text("My gestures", 13, muted, true), Btn("+", () => Select(-1))));
        var rules = new StackPanel();
        var list = new ScrollViewer { Content = rules, Height = 240, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
        sidebar.Children.Add(list);
        for (int i = 0; i < s.Rules.Count; i++)
        {
            int id = i; var rule = s.Rules[i];
            var labels = new StackPanel { Width = 125 };
            labels.Children.Add(Text(rule.Name, 14, ink, true)); labels.Children.Add(Text($"{rule.Zone} · {rule.Fingers} finger" + (rule.Fingers == 1 ? "" : "s"), 12, muted));
            var b = Btn(Line(Picture(AppIcon(rule.App), 29), labels), () => Select(id));
            b.Background = page == "Gestures" && i == index ? selected : Brushes.Transparent; b.ToolTip = rule.Name; rules.Children.Add(b);
        }
        sidebar.Children.Add(new Separator { Margin = new(0, 10, 0, 10) });
        Nav(newer ? "Updates  •  New" : "Updates", "\uE895"); Nav("General", "\uE713");
        if (page != "Gestures") Add(Text(page, 25, ink, true));
        switch (page)
        {
            case "Gestures": GestureEditor(); break;
            case "General": General(); break;
            case "Updates": Updates(); break;
            case "App strips": Strips(); break;
            default: Levels(Array.IndexOf(names, page)); break;
        }
        if (SystemParameters.ClientAreaAnimation) body.BeginAnimation(OpacityProperty, new DoubleAnimation(.75, 1, TimeSpan.FromMilliseconds(110)));
    }
}
