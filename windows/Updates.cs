using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Net.Http.Json;
using System.Net.NetworkInformation;
using System.Reflection;
using System.Security.Cryptography;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Effects;
using System.Threading;

namespace Tactra;

sealed partial class Editor
{
    const string Repo = "Dharmit-Parmar/Tactra";
    const string Package = "Tactra-Setup-x64.exe";
    record Comparison(string status);
    record Asset(string name, string? digest, long size);
    record Release(long id, string tag_name, string? published_at, bool prerelease, bool draft, Asset[] assets);
    readonly string installed = Assembly.GetExecutingAssembly().GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion.Split('+').Last() ?? "local";
    readonly List<(string id, string label, string digest, long size)> versions = [];
    HttpClient client = new() { Timeout = TimeSpan.FromMinutes(4) };
    string checkStatus = "Checking GitHub…";
    bool checking, newer;
    int selection, currentIndex = -1;
    Action<string> launchSetup = null!;
    void StartChecks()
    {
        launchSetup = file =>
        {
            using var setup = Process.Start(new ProcessStartInfo(file) { UseShellExecute = true }) ?? throw new IOException("Could not launch setup.");
            Quit();
        };
        client.DefaultRequestHeaders.UserAgent.ParseAdd("Tactra/1.0");
        NetworkChange.NetworkAvailabilityChanged += (_, e) => { if (e.IsAvailable) Dispatcher.InvokeAsync(() => CheckVersions()); };
        CheckVersions();
    }
    async void CheckVersions(int? install = null)
    {
        if (checking) return;
        checking = true;
        checkStatus = install.HasValue ? "Downloading and verifying Tactra…" : "Checking GitHub…";
        if (page == "Updates" && IsVisible) Render();
        try
        {
            if (install is int index)
            {
                var build = versions[index];
                var folder = Path.Combine(Settings.Folder, "Updates");
                Directory.CreateDirectory(folder);
                var file = Path.Combine(folder, build.digest + ".exe");
                foreach (var old in new DirectoryInfo(folder).GetFiles("*.exe")
                    .Where(f => f.Name.Length == 68 && f.FullName != file).OrderByDescending(f => f.LastWriteTimeUtc).Skip(2))
                    try { old.Delete(); } catch (IOException) { }
                using var timeout = new CancellationTokenSource(TimeSpan.FromMinutes(10));
                var token = timeout.Token;
                await using var output = new FileStream(file, FileMode.OpenOrCreate, FileAccess.ReadWrite, FileShare.Read, 131072, true);
                if (output.Length > build.size) output.SetLength(0);
                ReportTransfer(output.Length, build.size);
                if (output.Length < build.size)
                {
                    using var request = new HttpRequestMessage(HttpMethod.Get, $"https://github.com/{Repo}/releases/download/build-{build.id}/{Package}");
                    if (output.Length > 0) request.Headers.Range = new(output.Length, null);
                    using var connect = CancellationTokenSource.CreateLinkedTokenSource(token);
                    connect.CancelAfter(TimeSpan.FromSeconds(20));
                    using var response = await client.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, connect.Token);
                    response.EnsureSuccessStatusCode();
                    if (response.StatusCode == System.Net.HttpStatusCode.PartialContent)
                    {
                        if (response.Content.Headers.ContentRange?.From != output.Length) throw new IOException("Unexpected download range.");
                    }
                    else output.SetLength(0);
                    output.Position = output.Length;
                    await using var input = await response.Content.ReadAsStreamAsync(token);
                    var buffer = new byte[131072];
                    long last = 0;
                    int count;
                    timeout.CancelAfter(TimeSpan.FromSeconds(30));
                    while ((count = await input.ReadAsync(buffer, token)) > 0)
                    {
                        timeout.CancelAfter(TimeSpan.FromSeconds(30));
                        if (output.Position + count > build.size) throw new IOException("Unexpected download size.");
                        await output.WriteAsync(buffer.AsMemory(0, count), token);
                        if (Environment.TickCount64 - last >= 90)
                        {
                            ReportTransfer(output.Position, build.size);
                            last = Environment.TickCount64;
                        }
                    }
                    if (output.Position != build.size) throw new IOException("Incomplete download. Retry to resume.");
                }
                ReportTransfer(build.size, build.size);
                output.Position = 0;
                var hash = Convert.ToHexString(await SHA256.HashDataAsync(output, token));
                if (!hash.Equals(build.digest, StringComparison.OrdinalIgnoreCase))
                {
                    output.SetLength(0);
                    throw new IOException("Checksum mismatch. Retry for a fresh copy.");
                }
                output.Close();
                launchSetup(file);
                return;
            }
            var releases = await client.GetFromJsonAsync<Release[]>($"https://api.github.com/repos/{Repo}/releases?per_page=50");
            versions.Clear(); selection = 0;
            foreach (var release in (releases ?? []).OrderByDescending(r => r.id))
            {
                if (release.id < 505441625 || release.draft || release.prerelease || !release.tag_name.StartsWith("build-", StringComparison.Ordinal)) continue;
                var id = release.tag_name[6..];
                var asset = release.assets.FirstOrDefault(a => a.name == Package);
                if (asset == null || asset.size <= 0) continue;
                var digest = asset.digest;
                if (id.Length != 40 || !id.All(Uri.IsHexDigit) || digest is not { Length: 71 } || !digest.StartsWith("sha256:") || !digest[7..].All(Uri.IsHexDigit)) continue;
                versions.Add((id, new string((release.published_at ?? "").Take(10).ToArray()) + " · " + id[..7], digest[7..], asset.size));
            }
            currentIndex = versions.FindIndex(v => v.id == installed);
            selection = DefaultVersion(currentIndex, versions.Count);
            newer = currentIndex > 0;
            if (currentIndex < 0 && versions.Count > 0)
            {
                checkStatus = "Local build. Choose a published version below.";
                if (installed.Length != 40 || !installed.All(Uri.IsHexDigit)) return;
                var compare = $"https://api.github.com/repos/{Repo}/compare/{installed}...{versions[0].id}?per_page=1";
                using var response = await client.GetAsync(compare);
                if (!response.IsSuccessStatusCode || (await response.Content.ReadFromJsonAsync<Comparison>())?.status != "ahead") return;
                newer = true;
            }
            checkStatus = versions.Count == 0 ? "No compatible release published yet." : newer ? "An update is available." : "Tactra is up to date.";
        }
        catch (OperationCanceledException) { checkStatus = "Connection timed out. Retry to resume your download."; }
        catch (Exception ex) { checkStatus = "Update failed. " + ex.Message; }
        finally { paintTransfer = null; transferSize = 0; checking = false; if (IsVisible) Render(); }
    }
    long transferSize, received;
    Action? paintTransfer;
    void ReportTransfer(long bytes, long size)
    {
        bool starting = transferSize == 0;
        received = bytes;
        transferSize = size;
        if (!IsVisible || page != "Updates") return;
        if (starting) Render();
        else paintTransfer?.Invoke();
    }
    FrameworkElement TransferMeter(TextBlock info)
    {
        var fill = new Border { Height = 8, CornerRadius = new(4), HorizontalAlignment = HorizontalAlignment.Left,
            Background = new LinearGradientBrush(Colors.MediumSlateBlue, Colors.Turquoise, 0.0) };
        var tip = new Border { Width = 11, Height = 11, CornerRadius = new(6), Background = Brushes.White,
            HorizontalAlignment = HorizontalAlignment.Left,
            Effect = new DropShadowEffect { Color = Colors.Turquoise, ShadowDepth = 0, BlurRadius = 12 } };
        var track = new Grid { Height = 24 };
        track.Children.Add(new Border { Background = button, CornerRadius = new(4), Height = 8 });
        track.Children.Add(fill);
        track.Children.Add(tip);
        paintTransfer = () =>
        {
            if (transferSize == 0) return;
            var ratio = (double)received / transferSize;
            var width = track.ActualWidth * ratio;
            info.Text = $"{(ratio == 1 ? "Verifying" : "Downloading")}   {received/1e6:F1} / {transferSize/1e6:F1} MB     {(int)(ratio*100)}%";
            if (SystemParameters.ClientAreaAnimation && double.IsFinite(fill.Width))
                fill.BeginAnimation(WidthProperty, new DoubleAnimation(fill.ActualWidth, width, TimeSpan.FromMilliseconds(95)) { FillBehavior = FillBehavior.Stop });
            fill.Width = width;
        };
        track.SizeChanged += (_, _) => paintTransfer?.Invoke();
        fill.SizeChanged += (_, _) => tip.RenderTransform = new TranslateTransform(fill.ActualWidth - 5, 0);
        return track;
    }
    static int DefaultVersion(int current, int count) => current == 0 && count > 1 ? 1 : 0;

    void Updates()
    {
        var check = Btn("Check for Updates", () => CheckVersions()); check.IsEnabled = !checking;
        var update = Btn("Update the App", () => CheckVersions(0), true); update.IsEnabled = newer && !checking;
        var info = Text(checkStatus, 14, muted); info.TextWrapping = TextWrapping.Wrap; info.MaxHeight = 110;
        Group(Line(Picture(Icon, 48), Text("Tactra · " + (installed.Length >= 7 ? installed[..7] : "Local build"), 17, ink, true)), info, Pair(check, update));
        if (transferSize > 0) Add(TransferMeter(info));
        if (versions.Count > 0)
        {
            var pick = Pick(versions.Select(x => x.label + (x.id == installed ? " · Installed" : x.id == versions[0].id ? " · Latest" : "")).ToArray(), selection, i => { selection = i; Render(); });
            var install = Btn(currentIndex >= 0 && selection > currentIndex ? "Roll Back" : "Install Version", () => CheckVersions(selection));
            pick.IsEnabled = !checking;
            install.IsEnabled = !checking && versions[selection].id != installed;
            Group(Text("Version history", 17, ink, true), Pair(pick, install), Text("Rollback starts at 0a0be97. Earlier builds can miss updates after rollback.", 13, muted));
        }
        var note = Text("Save your edits first. Tactra closes when setup starts. Complete setup to reopen it with your saved settings.", 13, muted);
        note.TextWrapping = TextWrapping.Wrap; Add(note);
    }
}
