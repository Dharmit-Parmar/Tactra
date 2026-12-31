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
  @Published var received: Int64 = 0
  @Published var total: Int64 = 0
  private var sizes = [String: Int64]()
  var rollingBack: Bool {
    guard let current = versions.firstIndex(where: { $0.hasPrefix(installed) }),
          let target = versions.firstIndex(where: { $0.hasPrefix(selected) }) else { return false }
    return target > current
  }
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

  struct Comparison: Decodable { let status: String }
  struct Release: Decodable {
    struct Asset: Decodable { let name: String; let digest: String?; let size: Int64 }
    let id: Int64
    let tag_name: String
    let published_at: String?
    let prerelease, draft: Bool
    let assets: [Asset]
  }
  private var hashes = [String: String]()
  static let package = "Tactra-macOS.zip"

  static func defaultVersion(_ current: Int?, count: Int) -> Int {
    current == 0 && count > 1 ? 1 : 0
  }

  func run(_ action: Action = .check) {
    guard !busy else { return }
    busy = true
    Task {
      defer { busy = false; total = 0 }
      if action == .check || action == .versions {
        lastCheck = Date()
        status = "Checking GitHub…"
        do {
          let url = URL(string: "https://api.github.com/repos/Dharmit-Parmar/Tactra/releases?per_page=50")!
          let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
          guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
          let releases = try JSONDecoder().decode([Release].self, from: data)
          var builds = [String]()
          hashes.removeAll()
          sizes.removeAll()
          // Earlier builds trust GitHub feed order and can miss updates after rollback.
          for release in releases.sorted(by: { $0.id > $1.id }) where release.id >= 505441625 && !release.draft && !release.prerelease {
            let id = String(release.tag_name.dropFirst(6))
            guard release.tag_name == "build-" + id, id.utf8.count == 40, id.allSatisfy(\.isHexDigit),
              let asset = release.assets.first(where: { $0.name == Self.package }), asset.size > 0,
              let digest = asset.digest,
              digest.hasPrefix("sha256:"), digest.count == 71, digest.dropFirst(7).allSatisfy(\.isHexDigit)
            else { continue }
            sizes[id] = asset.size
            hashes[id] = String(digest.dropFirst(7))
            builds.append(id + " " + (release.published_at ?? "").prefix(10) + " Tactra")
          }
          let latest = builds.first.map { String($0.prefix(40)) }
          available = nil
          versions = builds
          let current = builds.firstIndex { $0.hasPrefix(installed) }
          let target = builds.isEmpty ? nil : builds[Self.defaultVersion(current, count: builds.count)]
          selected = String(target?.prefix(40) ?? "")
          if current == nil, let latest {
            status = "Local build. Choose a published version below."
            guard installed.count == 40, installed.allSatisfy(\.isHexDigit),
              let comparison = URL(string: "https://api.github.com/repos/Dharmit-Parmar/Tactra/compare/\(installed)...\(latest)?per_page=1"),
              let (data, _) = try? await URLSession.shared.data(from: comparison),
              (try? JSONDecoder().decode(Comparison.self, from: data))?.status == "ahead"
            else { return }
          }
          available = latest == installed ? nil : latest
          status = available.map { "Update available · " + $0.prefix(7) }
            ?? (latest == nil ? "No compatible release published yet." : "Tactra is up to date.")
        } catch { status = "Couldn’t check GitHub. " + error.localizedDescription }
        return
      }
      guard let id = action == .history ? selected : available, id != installed, let hash = hashes[id],
        let script = Bundle.main.url(forResource: "update", withExtension: "sh")
      else { status = "Check for updates again."; return }
      let app = Bundle.main.bundleURL.path
      let package = Self.package
      let cache = URL.cachesDirectory.appending(path: "dev.tactra.desktop/Updates")
      let file = cache.appending(path: hash + ".zip")
      let fm = FileManager.default
      do { try fm.createDirectory(at: cache, withIntermediateDirectories: true) }
      catch { status = error.localizedDescription; return }
      let files = (try? fm.contentsOfDirectory(at: cache, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
      func modified(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
      }
      for old in files.filter({ $0.pathExtension == "zip" && $0 != file })
        .sorted(by: { modified($0) > modified($1) }).dropFirst(2) { try? fm.removeItem(at: old) }
      total = sizes[id] ?? 0
      received = 0
      @MainActor func refresh() {
        let bytes = (try? fm.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.int64Value ?? 0
        if bytes != received { received = min(bytes, total) }
        let phase = received == total ? "Verifying and installing…" : "Downloading Tactra · " + id.prefix(7)
        if status != phase { status = phase }
      }
      refresh()
      let monitor = Task { @MainActor in
        while !Task.isCancelled {
          try? await Task.sleep(for: .milliseconds(100))
          if !Task.isCancelled { refresh() }
        }
      }
      defer { monitor.cancel() }
      let size = String(total)
      let result = await Task.detached(priority: .utility) {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [script.path, app, id, package, hash, file.path, size]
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

struct TransferMeter: View {
  let bytes: Int64
  let total: Int64
  @Environment(\.accessibilityReduceMotion) private var reduce
  private var fraction: Double { min(1, Double(bytes) / Double(max(1, total))) }
  var body: some View {
    VStack(spacing: 5) {
      HStack {
        Text(String(format: "%.1f / %.1f MB", Double(bytes)/1e6, Double(total)/1e6))
        Spacer()
        Text("\(Int(fraction * 100))%").bold()
      }.font(.callout.monospacedDigit())
      GeometryReader { geo in
        let x = geo.size.width * fraction
        ZStack(alignment: .leading) {
          Capsule().fill(.secondary.opacity(0.16)).frame(height: 7)
          Capsule().fill(LinearGradient(colors: [.indigo,.blue,.cyan], startPoint: .leading, endPoint: .trailing))
            .frame(width: x, height: 7)
          if bytes > 0 {
            Circle().fill(.white).frame(width: 10, height: 10)
              .overlay(Circle().stroke(.cyan, lineWidth: 2))
              .shadow(color: .cyan, radius: 5).offset(x: x - 5)
            if !reduce && fraction < 1 {
              TimelineView(.animation(minimumInterval: 1/30)) { tick in
                Canvas { context, size in
                  for i in 0..<7 {
                    let t = (tick.date.timeIntervalSinceReferenceDate * 1.6 + Double(i)/7).truncatingRemainder(dividingBy: 1)
                    let y = 12 + sin(Double(i)*5) * t * 11
                    let rect = CGRect(x: x - 30*t, y: y - 1.5, width: 3, height: 3)
                    context.fill(Path(ellipseIn: rect), with: .color(.cyan.opacity(1-t)))
                  }
                }
              }
            }
          }
        }.frame(height: 24).animation(reduce ? nil : .easeOut(duration: 0.12), value: fraction)
      }.frame(height: 24)
    }.accessibilityElement(children: .combine)
  }
}
