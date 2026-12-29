import AudioToolbox
import CoreAudio
import CoreGraphics
import Foundation

enum Levels {
  static func volume(_ delta: Float) -> Float? {
    var device = AudioDeviceID(0)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    guard
      AudioObjectGetPropertyData(
        AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr
    else { return nil }
    address.mSelector = kAudioHardwareServiceDeviceProperty_VirtualMainVolume
    address.mScope = kAudioDevicePropertyScopeOutput
    var value: Float = 0
    guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else {
      return nil
    }
    if delta == 0 { return value }
    value = min(1, max(0, value + delta))
    guard AudioObjectSetPropertyData(device, &address, 0, nil, size, &value) == noErr else {
      return nil
    }
    return value
  }

  // shortcut: private DisplayServices for the built-in panel, use media keys if unavailable.
  private static let displayAPI: (UnsafeMutableRawPointer, UnsafeMutableRawPointer)? = {
    guard
      let lib = dlopen(
        "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    else { return nil }
    guard let read = dlsym(lib, "DisplayServicesGetBrightness"),
      let write = dlsym(lib, "DisplayServicesSetBrightness")
    else { return nil }
    return (read, write)
  }()

  static func brightness(_ delta: Float) -> Float? {
    guard let (read, write) = displayAPI else { return nil }
    var screens = [CGDirectDisplayID](repeating: 0, count: 16)
    var count: UInt32 = 0
    guard CGGetActiveDisplayList(16, &screens, &count) == .success,
      let display = screens.prefix(Int(count)).first(where: { CGDisplayIsBuiltin($0) != 0 })
    else { return nil }
    var value: Float = 0
    guard
      unsafeBitCast(read, to: (@convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32).self)(
        display, &value) == 0
    else { return nil }
    if delta == 0 { return value }
    value = min(1, max(0, value + delta))
    guard
      unsafeBitCast(write, to: (@convention(c) (UInt32, Float) -> Int32).self)(display, value) == 0
    else { return nil }
    return value
  }
}

extension Levels {
  private static let lighting: (TactraLighting, UInt64)? = {
    guard
      dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY)
        != nil,
      let client = lightingClient(),
      let key = client.ids()?.first(where: { client.builtIn($0.uint64Value) })
    else { return nil }
    return (client, key.uint64Value)
  }()

  static var suppressed: Bool {
    guard let (client, key) = lighting else { return false }
    return client.suppressed(key)
  }

  static func keyboard(_ delta: Float) -> Float? {
    guard let (client, key) = lighting else { return nil }
    let current = client.level(key)
    guard (0...1).contains(current) else { return nil }
    let value = min(1, max(0, current + delta))
    if delta == 0 { return current }
    guard client.write(value, speed: 0, commit: true, to: key) else { return nil }
    let result = client.level(key)
    return (0...1).contains(result) ? result : nil
  }
}
