using System;
using System.Linq;
using System.Management;
using System.Runtime.InteropServices;
using System.Threading.Tasks;
using Windows.Devices.Enumeration;
using Windows.Devices.Haptics;
using Windows.Devices.Lights;

namespace Tactra;

sealed class Hardware
{
    [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface Enumerator
    {
        void EnumAudioEndpoints(int flow, int mask, out nint devices);
        void GetDefaultAudioEndpoint(int flow, int role, out Endpoint endpoint);
    }
    [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface Endpoint
    {
        void Activate(ref Guid iid, uint context, nint data, [MarshalAs(UnmanagedType.IUnknown)] out object volume);
    }
    [ComImport, Guid("5CDF2C82-841E-4546-9722-0CF74078229A"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface Volume
    {
        void Register(nint callback);
        void Unregister(nint callback);
        void GetChannels(out uint channels);
        void SetDb(float db, nint id);
        void Set(float value, nint id);
        void GetDb(out float db);
        void Get(out float value);
        void SetChannelDb(uint channel, float db, nint id);
        void SetChannel(uint channel, float value, nint id);
        void GetChannelDb(uint channel, out float db);
        void GetChannel(uint channel, out float value);
        void Mute(bool mute, nint id);
    }
    Volume? volume;
    long lastAudio, lastTick;
    LampArray? keyboard;
    SimpleHapticsController? motor;
    SimpleHapticsControllerFeedback? click;
    public bool HasHaptics => click != null;
    public bool HasLights => keyboard != null;
    public async Task Discover()
    {
        try
        {
            foreach (var info in await DeviceInformation.FindAllAsync(LampArray.GetDeviceSelector()))
            {
                var lamp = await LampArray.FromIdAsync(info.Id);
                if (lamp?.LampArrayKind == LampArrayKind.Keyboard) { keyboard = lamp; break; }
            }
        }
        catch (Exception) { keyboard = null; }
        try
        {
            foreach (var info in await DeviceInformation.FindAllAsync(VibrationDevice.GetDeviceSelector()))
            {
                if (!info.Name.Replace(" ", "").Contains("touchpad", StringComparison.OrdinalIgnoreCase)) continue;
                motor = (await VibrationDevice.FromIdAsync(info.Id))?.SimpleHapticsController;
                click = motor?.SupportedFeedback.FirstOrDefault(f => f.Waveform == KnownSimpleHapticsControllerWaveforms.Click);
                if (click != null) break;
            }
        }
        catch (Exception) { click = null; }
    }
    public void Tick()
    {
        if (click == null || Environment.TickCount64 - lastTick < 65) return;
        lastTick = Environment.TickCount64;
        try { motor?.SendHapticFeedback(click); } catch (Exception) { click = null; }
    }
    static Volume DefaultVolume()
    {
        var type = Type.GetTypeFromCLSID(new Guid("BCDE0395-E52F-467C-8E3D-C4579291692E"), true)!;
        var enumerator = (Enumerator)Activator.CreateInstance(type)!;
        enumerator.GetDefaultAudioEndpoint(0, 1, out var endpoint);
        var iid = typeof(Volume).GUID;
        endpoint.Activate(ref iid, 23, 0, out var result);
        return (Volume)result;
    }
    public double Change(int kind, double delta)
    {
        if (kind == 2)
        {
            if (!HasLights) throw new InvalidOperationException("Keyboard lighting needs a compatible Dynamic Lighting keyboard.");
            keyboard!.IsEnabled = true;
            keyboard.BrightnessLevel = Math.Clamp(keyboard.BrightnessLevel + delta, 0, 1);
            return keyboard.BrightnessLevel;
        }
        if (volume == null || Environment.TickCount64 - lastAudio > 750) volume = DefaultVolume();
        lastAudio = Environment.TickCount64;
        volume.Get(out var value);
        value = Math.Clamp(value + (float)delta, 0, 1);
        volume.Set(value, 0);
        if (delta > 0) volume.Mute(false, 0);
        return value;
    }
    double queued;
    bool changing;
    Action<double>? latestLevel;
    Action<string>? latestError;
    public async void Display(double delta, Action<double> show, Action<string> error)
    {
        latestLevel = show;
        latestError = error;
        queued += delta;
        if (changing) return;
        changing = true;
        try
        {
            double current = await Task.Run(() =>
            {
                using var query = new ManagementObjectSearcher(@"root\WMI", "SELECT CurrentBrightness FROM WmiMonitorBrightness WHERE Active=True");
                using var rows = query.Get();
                using var row = rows.Cast<ManagementObject>().First();
                return Convert.ToDouble(row["CurrentBrightness"]) / 100;
            });
            while (queued != 0)
            {
                current = Math.Clamp(current + queued, 0, 1); queued = 0;
                byte percent = (byte)Math.Round(current * 100);
                await Task.Run(() =>
                {
                    using var query = new ManagementObjectSearcher(@"root\WMI", "SELECT * FROM WmiMonitorBrightnessMethods WHERE Active=True");
                    using var rows = query.Get();
                    using var row = rows.Cast<ManagementObject>().First();
                    if (Convert.ToUInt32(row.InvokeMethod("WmiSetBrightness", new object[] { 0u, percent })) != 0) throw new InvalidOperationException();
                });
                latestLevel(current);
            }
        }
        catch (Exception) { queued = 0; latestError("This display does not expose Windows brightness controls."); }
        finally { changing = false; latestLevel = null; latestError = null; }
    }
}
