import AppKit

private typealias Device = UnsafeMutableRawPointer
private typealias Callback =
  @convention(c) (Device?, UnsafeRawPointer?, Int32, Double, Int32) -> Void

final class Pad {
  static let shared = Pad()
  private var devices: CFArray?
  private var device: Device?
  private var stop: (@convention(c) (Device) -> Void)?
  private var start: (@convention(c) (Device, Int32) -> Void)?
  var lifted: (() -> Void)?
  var receive: ((Float, Float, Int, Int32) -> Void)?
  private let lock = NSLock()
  private var mask = CGEventFlags.maskCommand
  var active = false

  func set(_ enabled: Bool, modifier: CGEventFlags) -> Bool {
    lock.withLock { mask = modifier }
    if enabled == active { return true }
    if !enabled {
      if let device { stop?(device) }
      active = false
      return true
    }
    if device == nil {
      guard
        let lib = dlopen(
          "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport",
          RTLD_NOW),
        let list = dlsym(lib, "MTDeviceCreateList"),
        let register = dlsym(lib, "MTRegisterContactFrameCallback"),
        let begin = dlsym(lib, "MTDeviceStart"),
        let end = dlsym(lib, "MTDeviceStop")
      else { return false }
      devices = unsafeBitCast(list, to: (@convention(c) () -> Unmanaged<CFArray>?).self)()?
        .takeRetainedValue()
      guard let devices, CFArrayGetCount(devices) > 0,
        let pad = CFArrayGetValueAtIndex(devices, 0)
      else { return false }
      device = Device(mutating: pad)
      start = unsafeBitCast(begin, to: (@convention(c) (Device, Int32) -> Void).self)
      stop = unsafeBitCast(end, to: (@convention(c) (Device) -> Void).self)
      unsafeBitCast(register, to: (@convention(c) (Device, Callback) -> Void).self)(
        device!,
        { _, data, n, _, _ in
          guard Pad.shared.held else { return }
          if n == 0 {
            DispatchQueue.main.async { Pad.shared.lifted?() }
            return
          }
          guard let data, (1...3).contains(n) else { return }
          // shortcut: first contact on the padded macOS ABI, revalidate on OS upgrades.
          let state = data.loadUnaligned(fromByteOffset: 20, as: Int32.self)
          if state >= 5 {
            DispatchQueue.main.async { Pad.shared.lifted?() }
            return
          }
          guard (3...5).contains(state) else { return }
          let x = data.loadUnaligned(fromByteOffset: 32, as: Float.self)
          let y = data.loadUnaligned(fromByteOffset: 36, as: Float.self)
          guard (0...1).contains(x), (0...1).contains(y) else { return }
          let id = data.loadUnaligned(fromByteOffset: 16, as: Int32.self)
          DispatchQueue.main.async { Pad.shared.receive?(x, 1 - y, Int(n), id) }
        })
    }
    guard let device else { return false }
    start?(device, 0)
    active = true
    return true
  }

  var held: Bool {
    let flags = CGEventSource.flagsState(.combinedSessionState)
    return flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift])
      == lock.withLock { mask }
  }
}

// The session tap filters movement only. Without permission, lock locally while frontmost.
final class CursorLock {
  private var tap: CFMachPort?
  private var detached = false
  private var modifier: CGEventFlags = .maskCommand
  var global: Bool { tap.map { CFMachPortIsValid($0) && CGEvent.tapIsEnabled(tap: $0) } ?? false }
  var released: (() -> Void)?
  var pressed: (() -> Void)?
  private var anchor: CGPoint?
  private var hidden = false
  var corrections = 0
  var pausePointer = true
  var blocked = 0
  var received = 0
  private var source: CFRunLoopSource?

  func configure(_ active: Bool, _ mask: CGEventFlags) {
    restore()
    modifier = mask
    if !active || !AXIsProcessTrusted() || (tap != nil && !global) {
      if let tap { CFMachPortInvalidate(tap) }
      source = nil
      tap = nil
    }
    guard active, tap == nil, AXIsProcessTrusted() else { return }
    let events: [CGEventType] = [.mouseMoved, .flagsChanged]
    let bits = events.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
    guard
      let port = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: .headInsertEventTap,
        options: .defaultTap, eventsOfInterest: bits,
        callback: { _, type, event, context in
          let cursor = Unmanaged<CursorLock>.fromOpaque(context!).takeUnretainedValue()
          cursor.received += 1
          if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = cursor.tap { CGEvent.tapEnable(tap: tap, enable: true) }
          } else if type == .mouseMoved && cursor.pausePointer && NSEvent.pressedMouseButtons == 0
            && (cursor.matches(event.flags) || Pad.shared.held)
          {
            cursor.blocked += 1
            return nil
          } else if type == .flagsChanged {
            if cursor.matches(event.flags) {
              DispatchQueue.main.async { cursor.pressed?() }
            } else {
              DispatchQueue.main.async { cursor.released?() }
            }
          }
          return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
    else { return }
    tap = port
    source = CFMachPortCreateRunLoopSource(nil, port, 0)
    CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    CGEvent.tapEnable(tap: port, enable: true)
  }

  func matches(_ flags: CGEventFlags) -> Bool {
    flags.intersection([.maskCommand, .maskAlternate, .maskShift, .maskControl]) == modifier
  }

  func lockLocally() -> Bool {
    if !pausePointer { return true }
    if detached { return true }
    guard global || NSApp.isActive else { return false }
    anchor = CGEvent(source: nil)?.location
    corrections = 0
    detached = CGAssociateMouseAndMouseCursorPosition(0) == .success
    return detached || global
  }

  // Some sessions report an enabled event tap but never deliver mouse events.
  func holdPosition() {
    guard let anchor, let point = CGEvent(source: nil)?.location, point != anchor else { return }
    if !hidden && corrections == 0 { hidden = CGDisplayHideCursor(CGMainDisplayID()) == .success }
    corrections += 1
    CGWarpMouseCursorPosition(anchor)
  }

  func restore() {
    holdPosition()
    anchor = nil
    if hidden {
      CGDisplayShowCursor(CGMainDisplayID())
      hidden = false
    }
    if detached {
      CGAssociateMouseAndMouseCursorPosition(1)
      detached = false
    }
  }
  deinit {
    if let tap { CFMachPortInvalidate(tap) }
    restore()
  }
}
