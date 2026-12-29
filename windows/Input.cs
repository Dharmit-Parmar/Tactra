using System;
using System.Collections.Generic;
using System.Linq;
using System.Runtime.InteropServices;
using System.Windows.Interop;
using System.Windows.Threading;

namespace Tactra;

sealed class Input
{
    [StructLayout(LayoutKind.Sequential)]
    readonly record struct Device(ushort Page, ushort Usage, uint Flags, nint Window);
    [StructLayout(LayoutKind.Sequential)]
    struct Rect { public int X, Y, Right, Bottom; }
    [DllImport("user32")] static extern bool RegisterRawInputDevices(Device[] devices, uint count, uint size);
    [DllImport("user32")] static extern uint GetRawInputData(nint raw, uint command, nint data, ref uint size, uint header);
    [DllImport("user32")] static extern uint GetRawInputDeviceInfoW(nint device, uint command, byte[]? data, ref uint size);
    [DllImport("user32")] static extern short GetAsyncKeyState(int key);
    [DllImport("user32")] static extern bool GetCursorPos(out Rect point);
    [DllImport("user32")] static extern bool ClipCursor(ref Rect bounds);
    [DllImport("user32", EntryPoint = "ClipCursor")] static extern bool ReleaseCursor(nint none);
    [DllImport("hid")] static extern int HidP_GetCaps(byte[] data, byte[] caps);
    [DllImport("hid")] static extern int HidP_GetValueCaps(int type, byte[] caps, ref ushort count, byte[] data);
    [DllImport("hid")] static extern int HidP_GetUsageValue(int type, ushort page, ushort link, ushort usage, out uint value, byte[] data, nint report, uint length);
    [DllImport("hid")] static extern int HidP_GetUsages(int type, ushort page, ushort link, ushort[] usages, ref uint count, byte[] data, nint report, uint length);
    readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromMilliseconds(12) };
    readonly Settings settings;
    readonly Gestures engine;
    readonly Action changed;
    readonly nint handle;
    readonly ushort[] usages = new ushort[32];
    readonly List<(ushort Link, int X, int Y)> contacts = [];
    byte[] descriptor = [];
    nint device, buffer;
    uint capacity;
    bool held, locked, pad, mouse, blocked;
    double mx, my;
    int pending, active;
    double sumX, sumY;
    public Input(HwndSource source, Settings s, Gestures g, Action update)
    {
        settings = s; engine = g; changed = update; handle = source.Handle;
        source.AddHook(Receive);
        timer.Tick += (_, _) => Check();
        source.Disposed += (_, _) => { Stop(); Marshal.FreeHGlobal(buffer); buffer = 0; };
    }
    public bool Register()
    {
        Stop();
        bool on = settings.Enabled || engine.Teaching != null;
        bool Add(ushort page, ushort usage) => RegisterRawInputDevices([new Device(page, usage, on ? 0x2100u : 1u, on ? handle : 0)], 1, (uint)Marshal.SizeOf<Device>());
        bool touch = Add(13, 5);
        bool pointer = Add(1, 2);
        return touch || pointer;
    }
    public void Stop()
    {
        if (locked) ReleaseCursor(0);
        locked = held = pad = mouse = blocked = false; pending = active = 0;
        timer.Stop(); engine.Clear();
    }
    static bool Down(int key) => GetAsyncKeyState(key) < 0;
    bool Check()
    {
        if (blocked)
        {
            if (!Down(settings.Modifier)) Stop();
            return false;
        }
        if (Down(1) || Down(2) || Down(27))
        {
            if (held)
            {
                Stop();
                blocked = true;
                timer.Start();
                engine.Notice("Cancelled");
                changed();
            }
            return false;
        }
        if (!Down(settings.Modifier))
        {
            if (held)
            {
                if (locked) ReleaseCursor(0);
                locked = held = false; timer.Stop();
                try { engine.Lift(true); } catch (Exception ex) { engine.Notice(ex.Message); } finally { Stop(); }
                changed();
            }
            return false;
        }
        return true;
    }
    nint Receive(nint hwnd, int msg, nint w, nint l, ref bool handled)
    {
        if (msg == 0xfe) { device = 0; Stop(); return 0; }
        if (msg != 0xff || !(settings.Enabled || engine.Teaching != null) || !Check()) return 0;
        try
        {
            // x64 RAWINPUTHEADER is 24 bytes. The HID report follows two DWORDs.
            uint size = 0;
            if (GetRawInputData(l, 0x10000003, 0, ref size, 24) != 0 || size < 32 || size > 65536) return 0;
            if (size > capacity) { buffer = buffer == 0 ? Marshal.AllocHGlobal((int)size) : Marshal.ReAllocHGlobal(buffer, (nint)size); capacity = size; }
            if (GetRawInputData(l, 0x10000003, buffer, ref size, 24) != size) return 0;
            int type = Marshal.ReadInt32(buffer);
            if (!held)
            {
                held = true; timer.Start();
                if (settings.Lock && GetCursorPos(out var r)) { r.Right = r.X + 1; r.Bottom = r.Y + 1; locked = ClipCursor(ref r); }
            }
            if (type == 0 && !pad && size >= 48 && (Marshal.ReadInt16(buffer, 24) & 1) == 0)
            {
                int dx = Marshal.ReadInt32(buffer, 36), dy = Marshal.ReadInt32(buffer, 40);
                if (dx == 0 && dy == 0) return 0;
                if (!mouse) { mouse = true; mx = my = .5; engine.Move(mx, my, 1, true); }
                mx += dx / 600.0; my += dy / 600.0; engine.Move(mx, my, 1, true); changed();
            }
            else if (type == 2)
            {
                var id = Marshal.ReadIntPtr(buffer, 8);
                if (device != id && !Describe(id)) return 0;
                uint len = (uint)Marshal.ReadInt32(buffer, 24), count = (uint)Marshal.ReadInt32(buffer, 28);
                if (len == 0 || count > (size - 32) / len) return 0;
                for (int i = 0; i < count; i++) Report(buffer + 32 + i * (int)len, len);
            }
        }
        catch (Exception ex) { Stop(); engine.Notice(ex.Message); }
        return 0;
    }
    bool Describe(nint id)
    {
        uint size = 0; device = 0; contacts.Clear();
        if (GetRawInputDeviceInfoW(id, 0x20000005, null, ref size) != 0 || size == 0 || size > 1048576) return false;
        descriptor = new byte[size];
        if (GetRawInputDeviceInfoW(id, 0x20000005, descriptor, ref size) != size) return false;
        var caps = new byte[64];
        if (HidP_GetCaps(descriptor, caps) < 0) return false;
        ushort count = BitConverter.ToUInt16(caps, 48);
        if (count == 0 || count > 1024) return false;
        var values = new byte[count * 72];
        if (HidP_GetValueCaps(0, values, ref count, descriptor) < 0) return false;
        var axes = new Dictionary<ushort, (int X, int Y)>();
        for (int i = 0; i < count; i++)
        {
            int offset = i * 72;
            if (BitConverter.ToUInt16(values, offset) != 1) continue;
            ushort link = BitConverter.ToUInt16(values, offset + 6), usage = BitConverter.ToUInt16(values, offset + 56);
            int max = BitConverter.ToInt32(values, offset + 44);
            var pair = axes.GetValueOrDefault(link);
            if (usage == 48) pair.X = max;
            if (usage == 49 || (usage == 48 && values[offset + 12] != 0 && BitConverter.ToUInt16(values, offset + 58) >= 49)) pair.Y = max;
            axes[link] = pair;
        }
        foreach (var (key, pair) in axes) if (pair.X > 0 && pair.Y > 0) contacts.Add((key, pair.X, pair.Y));
        if (contacts.Count == 0) return false;
        device = id; return true;
    }
    void Report(nint report, uint length)
    {
        if (HidP_GetUsageValue(0, 13, 0, 84, out var count, descriptor, report, length) < 0 || count > 10) return;
        if (count > 0) { pending = (int)count; active = 0; sumX = sumY = 0; }
        if (pending == 0) return;
        if (!pad) { pad = true; engine.Clear(); }
        foreach (var (link, maxX, maxY) in contacts)
        {
            if (pending == 0) break;
            pending--;
            uint items = (uint)usages.Length;
            if (HidP_GetUsages(0, 13, link, usages, ref items, descriptor, report, length) < 0 ||
               !usages.AsSpan(0, (int)items).Contains((ushort)66)) continue;
            if (HidP_GetUsageValue(0, 1, link, 48, out uint x, descriptor, report, length) < 0 ||
               HidP_GetUsageValue(0, 1, link, 49, out uint y, descriptor, report, length) < 0) continue;
            active++; sumX += (double)x / maxX; sumY += (double)y / maxY;
        }
        if (pending != 0) return;
        if (active == 0) engine.Lift();
        else if (active <= 3) engine.Move(sumX / active, sumY / active, active);
        else engine.Cancel();
        changed();
    }
}
