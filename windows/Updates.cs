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

namespace Tactra;

sealed partial class Editor
{
    const string Repo = "Dharmit-Parmar/Tactra";
    const string Package = "Tactra-Setup-x64.exe";
    record Asset(string name, string? digest);
    record Release(string tag_name, string? published_at, bool prerelease, bool draft, Asset[] assets);
    readonly string installed = Assembly.GetExecutingAssembly().GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion.Split('+').Last() ?? "local";
    readonly List<(string id, string label, string digest)> versions = [];
    static readonly HttpClient client = new() { Timeout = TimeSpan.FromMinutes(4) };
    string checkStatus = "Checking GitHub…";
    bool checking, newer;
    int selection;
    void StartChecks()
    {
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
                var file = Path.Combine(folder, Package);
                using var response = await client.GetAsync($"https://github.com/{Repo}/releases/download/build-{build.id}/{Package}", HttpCompletionOption.ResponseHeadersRead);
                response.EnsureSuccessStatusCode();
                await using var output = new FileStream(file, FileMode.Create, FileAccess.ReadWrite, FileShare.Read, 65536, true);
                await response.Content.CopyToAsync(output);
                output.Position = 0;
                var hash = Convert.ToHexString(await SHA256.HashDataAsync(output));
                if (!hash.Equals(build.digest, StringComparison.OrdinalIgnoreCase)) throw new IOException("Release checksum mismatch.");
                output.Close();
                using var setup = Process.Start(new ProcessStartInfo(file) { UseShellExecute = true }) ?? throw new IOException("Could not launch setup.");
                quitting = true;
                Close();
                return;
            }
            var releases = await client.GetFromJsonAsync<Release[]>($"https://api.github.com/repos/{Repo}/releases?per_page=50");
            versions.Clear(); selection = 0;
            foreach (var release in releases ?? [])
            {
                if (release.draft || release.prerelease || !release.tag_name.StartsWith("build-", StringComparison.Ordinal)) continue;
                var id = release.tag_name[6..];
                var digest = release.assets.FirstOrDefault(a => a.name == Package)?.digest;
                if (id.Length != 40 || !id.All(Uri.IsHexDigit) || digest is not { Length: 71 } || !digest.StartsWith("sha256:") || !digest[7..].All(Uri.IsHexDigit)) continue;
                versions.Add((id, new string((release.published_at ?? "").Take(10).ToArray()) + " · " + id[..7], digest[7..]));
            }
            newer = versions.Count > 0 && versions[0].id != installed;
            checkStatus = versions.Count == 0 ? "No compatible release published yet." : newer ? "An update is available." : "Tactra is up to date.";
        }
        catch (Exception ex) { checkStatus = "Update failed. " + ex.Message; }
        finally { checking = false; if (IsVisible) Render(); }
    }
    void Updates()
    {
        var check = Btn("Check for Updates", () => CheckVersions()); check.IsEnabled = !checking;
        var update = Btn("Update the App", () => CheckVersions(0), true); update.IsEnabled = newer && !checking;
        var info = Text(checkStatus, 14, muted); info.TextWrapping = TextWrapping.Wrap; info.MaxHeight = 110;
        Group(Line(Picture(Icon, 48), Text("Tactra · " + (installed.Length >= 7 ? installed[..7] : "Local build"), 17, ink, true)), info, Pair(check, update));
        if (versions.Count > 0)
        {
            var pick = Pick(versions.Select(x => x.label).ToArray(), selection, i => { selection = i; Render(); });
            var install = Btn("Install Selected Version", () => CheckVersions(selection));
            pick.IsEnabled = !checking;
            install.IsEnabled = !checking && versions[selection].id != installed;
            Group(Text("Version history", 17, ink, true), Pair(pick, install));
        }
        var note = Text("Save your edits first. Tactra closes when setup starts. Complete setup to reopen it with your saved settings.", 13, muted);
        note.TextWrapping = TextWrapping.Wrap; Add(note);
    }
}
