import Network
import SwiftUI

@MainActor final class Updates: ObservableObject {
  static let shared = Updates()
  let installed = Bundle.main.object(forInfoDictionaryKey: "TactraCommit") as? String ?? "unknown"
  @Published var available: String?
  @Published var busy = false
  @Published var status = "Checking for updates…"
  @Published var versions = [String]()
  @Published var selected = ""
  enum Action: String { case check, install, versions, history }
  private let network = NWPathMonitor()
  private var online: Bool?
  private var lastCheck = Date.distantPast

  func start() {
    network.pathUpdateHandler = { path in
      let connected = path.status == .satisfied
      Task { @MainActor in
        if connected && self.online == false { self.run() }
        self.online = connected
      }
    }
    network.start(queue: DispatchQueue(label: "Tactra.connectivity"))
  }

  func opened() {
    if Date().timeIntervalSince(lastCheck) > 10 { run() }
  }

  func run(_ action: Action = .check) {
    guard !busy, let script = Bundle.main.url(forResource: "update", withExtension: "sh") else {
      return
    }
    let root = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
    let revision = action == .history ? selected : action == .install ? available : installed
    guard let revision else { return }
    if action == .check { lastCheck = Date() }
    busy = true
    status = action == .install || action == .history ? "Building the update…" : "Checking GitHub…"
    Task {
      let result = await Task.detached(priority: .utility) {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [script.path, action.rawValue, revision]
        process.currentDirectoryURL = root
        process.standardOutput = output
        do { try process.run() } catch { return "Couldn’t start the updater." }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
      }.value
      busy = false
      if action == .versions && result.hasPrefix("versions") {
        versions = result.components(separatedBy: "\n").dropFirst().filter { line in
          let id = String(line.prefix(40))
          return id.count == 40 && id.allSatisfy { $0.isHexDigit } && id != installed
        }
        selected = String(versions.first?.prefix(40) ?? "")
        status = versions.isEmpty ? "No other builds available." : "Choose a build below."
        return
      }
      switch result {
      case "installed": NSApp.terminate(nil)
      case "current":
        available = nil
        status = "Tactra is up to date."
      case "ahead":
        available = nil
        status = "This checkout is ahead of GitHub."
      default:
        if result.count == 40 && result.allSatisfy({ $0.isHexDigit }) {
          available = result
          status = "Update available · " + result.prefix(7)
        } else {
          status = result.isEmpty ? "Couldn’t complete the update. Try again." : result
        }
      }
    }
  }
}
