// Compiled into a separate Windows test build after packaging.
using System;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Security.Cryptography;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
namespace Tactra;

sealed partial class Editor
{
    sealed class Feed(byte[] payload) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token)
        {
            var response = new HttpResponseMessage(HttpStatusCode.OK);
            response.Content = new StreamContent(new SlowStream(payload));
            return Task.FromResult(response);
        }
    }
    sealed class SlowStream(byte[] data) : MemoryStream(data)
    {
        public override async ValueTask<int> ReadAsync(Memory<byte> buffer, CancellationToken token = default)
        {
            await Task.Delay(60, token);
            return await base.ReadAsync(buffer, token);
        }
    }
    static bool ProgressVisible(DependencyObject root)
    {
        if (root is TextBlock text && text.Text.Contains(" MB ") && text.Text.Contains('%') && text.IsVisible && text.ActualWidth > 0) return true;
        for (int i = 0; i < VisualTreeHelper.GetChildrenCount(root); i++)
            if (ProgressVisible(VisualTreeHelper.GetChild(root, i))) return true;
        return false;
    }
    internal async void CheckTransfers()
    {
        try
        {
            s.Strips[0].Count = 2;
            Hover(0, 1, 1);
            HideHud();
            if (hud.Content != null || cells[1] != null || shifts[1] != null || scales[1] != null)
                throw new Exception("Hidden strip still holds its visual tree");
            ClearPage();
            if (pad.Parent != null || pad.Children.Count != 0 || body.Children.Count != 0)
                throw new Exception("Editor retained the old preview");
            Navigate("Updates");
            versions.Add((new string('a',40), "New", "", 0));
            versions.Add((installed, "Installed", "", 0));
            versions.Add((new string('b',40), "Previous", "", 0));
            currentIndex = 1;
            if (DefaultVersion(currentIndex, versions.Count) != 0 || DefaultVersion(0, versions.Count) != 1)
                throw new Exception("Wrong version selected after rollback");
            newer = true;
            foreach (int index in new[] { 0, 2 })
            {
                var bytes = RandomNumberGenerator.GetBytes(1024 * 1024);
                var digest = Convert.ToHexString(SHA256.HashData(bytes));
                var item = versions[index];
                versions[index] = (item.id, item.label, digest, bytes.Length);
                selection = index;
                using var testClient = new HttpClient(new Feed(bytes));
                client = testClient;
                string? verified = null;
                launchSetup = file => verified = file;
                CheckVersions(index);
                bool visible = false;
                while (checking)
                {
                    await Task.Delay(25);
                    if (received > 0 && received < transferSize && ProgressVisible(body)) visible = true;
                }
                if (!visible || verified == null || !File.ReadAllBytes(verified).AsSpan().SequenceEqual(bytes))
                    throw new Exception($"Progress or setup handoff failed for {item.label}: {checkStatus}");
                File.Delete(verified);
            }
            Environment.Exit(0);
        }
        catch (Exception error) { File.WriteAllText("transfer-error.txt", error.ToString()); Environment.Exit(1); }
    }
}
