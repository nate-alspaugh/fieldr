import Cocoa
import CryptoKit
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var files: FlutterMethodChannel?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    let files = FlutterMethodChannel(
      name: "fieldr/files", binaryMessenger: flutterViewController.engine.binaryMessenger)
    files.setMethodCallHandler { [weak self] call, result in
      self?.onFiles(call, result)
    }
    self.files = files

    super.awakeFromNib()
  }

  private func onFiles(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    switch call.method {
    case "save":
      guard let path = args?["path"] as? String else {
        result(FlutterMethodNotImplemented)
        return
      }
      let panel = NSSavePanel()
      panel.nameFieldStringValue = args?["name"] as? String ?? "fieldr-backup.tar"
      panel.beginSheetModal(for: self) { response in
        guard response == .OK, let url = panel.url else { return result(nil) }
        Self.background(result) {
          if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
          }
          try FileManager.default.copyItem(at: URL(fileURLWithPath: path), to: url)
          let (bytes, sha) = try Self.digest(url)
          return ["name": url.lastPathComponent, "bytes": bytes, "sha256": sha]
        }
      }
    case "pick":
      guard let into = args?["into"] as? String else {
        result(FlutterMethodNotImplemented)
        return
      }
      let panel = NSOpenPanel()
      panel.canChooseFiles = true
      panel.canChooseDirectories = false
      panel.allowsMultipleSelection = false
      panel.beginSheetModal(for: self) { response in
        guard response == .OK, let url = panel.url else { return result(nil) }
        Self.background(result) {
          let copy = URL(fileURLWithPath: into).appendingPathComponent(
            "picked-\(Int(Date().timeIntervalSince1970 * 1000)).tar")
          try FileManager.default.copyItem(at: url, to: copy)
          return copy.path
        }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private static func background(_ result: @escaping FlutterResult, _ work: @escaping () throws -> Any) {
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        let value = try work()
        DispatchQueue.main.async { result(value) }
      } catch {
        DispatchQueue.main.async {
          result(FlutterError(code: "copy_failed", message: error.localizedDescription, details: nil))
        }
      }
    }
  }

  private static func digest(_ url: URL) throws -> (Int, String) {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    var hasher = SHA256()
    var total = 0
    while true {
      let chunk = handle.readData(ofLength: 1 << 20)
      if chunk.isEmpty { break }
      hasher.update(data: chunk)
      total += chunk.count
    }
    return (total, hasher.finalize().map { String(format: "%02x", $0) }.joined())
  }
}
