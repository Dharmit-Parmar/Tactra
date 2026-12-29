import Foundation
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

  struct Release: Decodable {
    struct Asset: Decodable { let name: String; let digest: String? }
    let tag_name: String
    let published_at: String?
    let prerelease, draft: Bool
    let assets: [Asset]
  }
  private var hashes = [String: String]()
  static let package = "Tactra-macOS.zip"

  func run(_ action: Action = .check) {
    guard !busy else { return }
    busy = true
    Task {
      defer { busy = false }
      if action == .check || action == .versions {
        lastCheck = Date()
        status = "Checking GitHub…"
        do {
          let url = URL(string: "https://api.github.com/repos/Dharmit-Parmar/Tactra/releases?per_page=50")!
          let (data, response) = try await URLSession.shared.data(from: url)
          guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
          let releases = try JSONDecoder().decode([Release].self, from: data)
          var builds = [String]()
          hashes.removeAll()
          for release in releases where !release.draft && !release.prerelease {
            let id = String(release.tag_name.dropFirst(6))
            guard release.tag_name == "build-" + id, id.utf8.count == 40, id.allSatisfy(\.isHexDigit),
              let digest = release.assets.first(where: { $0.name == Self.package })?.digest,
              digest.hasPrefix("sha256:"), digest.count == 71, digest.dropFirst(7).allSatisfy(\.isHexDigit)
            else { continue }
            hashes[id] = String(digest.dropFirst(7))
            builds.append(id + " " + (release.published_at ?? "").prefix(10) + " Tactra")
          }
          let latest = builds.first.map { String($0.prefix(40)) }
          available = latest == installed ? nil : latest
          versions = builds.filter { !$0.hasPrefix(installed) }
          selected = String(versions.first?.prefix(40) ?? "")
          status = available.map { "Update available · " + $0.prefix(7) }
            ?? (latest == nil ? "No compatible release published yet." : "Tactra is up to date.")
        } catch { status = "Couldn’t check GitHub. " + error.localizedDescription }
        return
      }
      guard let id = action == .history ? selected : available, let hash = hashes[id],
        let script = Bundle.main.url(forResource: "update", withExtension: "sh")
      else { status = "Check for updates again."; return }
      let app = Bundle.main.bundleURL.path
      let package = Self.package
      status = "Downloading and verifying Tactra…"
      let result = await Task.detached(priority: .utility) {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [script.path, app, id, package, hash]
        process.standardOutput = output
        do { try process.run() } catch { return "Couldn’t start the updater." }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? "installed" : String(decoding: data, as: UTF8.self)
      }.value
      if result == "installed" { NSApp.terminate(nil) }
      else { status = result.isEmpty ? "Update failed. Try the installer from GitHub." : result }
    }
  }
}
