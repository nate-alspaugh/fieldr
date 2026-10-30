import CryptoKit
import Flutter
import MediaPlayer
import UIKit
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var fieldrPlatform: FieldrPlatform?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "FieldrPlatform") {
      fieldrPlatform = FieldrPlatform(messenger: registrar.messenger())
    }
  }
}

final class FieldrPlatform {
  private let recordingControl: FlutterMethodChannel
  private let cloudBackup: FlutterMethodChannel
  private let files: FlutterMethodChannel
  private let picker = BackupFilePicker()
  private var showing = false

  init(messenger: FlutterBinaryMessenger) {
    recordingControl = FlutterMethodChannel(
      name: "fieldr/recording_control", binaryMessenger: messenger)
    cloudBackup = FlutterMethodChannel(
      name: "fieldr/cloud_backup", binaryMessenger: messenger)
    recordingControl.setMethodCallHandler { [weak self] call, result in
      self?.onRecordingControl(call, result)
    }
    files = FlutterMethodChannel(name: "fieldr/files", binaryMessenger: messenger)
    cloudBackup.setMethodCallHandler { call, result in
      FieldrPlatform.onCloudBackup(call, result)
    }
    files.setMethodCallHandler { [weak self] call, result in
      self?.picker.onCall(call, result)
    }
  }

  private func onRecordingControl(_ call: FlutterMethodCall, _ result: FlutterResult) {
    let args = call.arguments as? [String: Any]
    switch call.method {
    case "show":
      show(
        paused: args?["paused"] as? Bool ?? false,
        elapsedSeconds: ((args?["elapsedMs"] as? NSNumber)?.doubleValue ?? 0) / 1000)
      result(nil)
    case "hide":
      hide()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func show(paused: Bool, elapsedSeconds: Double) {
    if !showing {
      showing = true
      let stop = MPRemoteCommandCenter.shared().stopCommand
      stop.isEnabled = true
      stop.addTarget { [weak self] _ in
        self?.recordingControl.invokeMethod("stopTapped", arguments: nil)
        return .success
      }
      UIApplication.shared.beginReceivingRemoteControlEvents()
    }
    MPNowPlayingInfoCenter.default().nowPlayingInfo = [
      MPMediaItemPropertyTitle: paused ? "Paused for a call" : "Recording",
      MPMediaItemPropertyArtist: "fieldr",
      MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsedSeconds,
      MPNowPlayingInfoPropertyPlaybackRate: paused ? 0.0 : 1.0,
      MPNowPlayingInfoPropertyIsLiveStream: true,
    ]
  }

  private func hide() {
    guard showing else { return }
    showing = false
    MPRemoteCommandCenter.shared().stopCommand.removeTarget(nil)
    MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    UIApplication.shared.endReceivingRemoteControlEvents()
  }

  private static func onCloudBackup(_ call: FlutterMethodCall, _ result: FlutterResult) {
    guard call.method == "setExcluded",
      let args = call.arguments as? [String: Any],
      let excluded = args["excluded"] as? Bool,
      let paths = args["paths"] as? [String]
    else {
      result(FlutterMethodNotImplemented)
      return
    }
    do {
      for path in paths where FileManager.default.fileExists(atPath: path) {
        var url = URL(fileURLWithPath: path)
        var values = URLResourceValues()
        values.isExcludedFromBackup = excluded
        try url.setResourceValues(values)
      }
      result(nil)
    } catch {
      result(FlutterError(code: "exclude_failed", message: error.localizedDescription, details: nil))
    }
  }
}

final class BackupFilePicker: NSObject, UIDocumentPickerDelegate {
  private var pending: FlutterResult?
  private var saving = false
  private var into: URL?

  func onCall(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    guard pending == nil else {
      result(FlutterError(code: "busy", message: "A file picker is already open", details: nil))
      return
    }
    let args = call.arguments as? [String: Any]
    let picker: UIDocumentPickerViewController
    switch call.method {
    case "save":
      guard let path = args?["path"] as? String else {
        result(FlutterMethodNotImplemented)
        return
      }
      saving = true
      picker = UIDocumentPickerViewController(
        forExporting: [URL(fileURLWithPath: path)], asCopy: true)
    case "pick":
      guard let path = args?["into"] as? String else {
        result(FlutterMethodNotImplemented)
        return
      }
      saving = false
      into = URL(fileURLWithPath: path, isDirectory: true)
      picker = UIDocumentPickerViewController(
        forOpeningContentTypes: [.data], asCopy: true)
    default:
      result(FlutterMethodNotImplemented)
      return
    }
    guard let top = Self.topController() else {
      result(FlutterError(code: "no_window", message: "No screen to show Files on", details: nil))
      return
    }
    pending = result
    picker.delegate = self
    top.present(picker, animated: true)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    finish(nil)
  }

  func documentPicker(
    _ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]
  ) {
    guard let url = urls.first else {
      finish(nil)
      return
    }
    let saving = self.saving
    let into = self.into
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        let reply: Any
        if saving {
          let scoped = url.startAccessingSecurityScopedResource()
          defer { if scoped { url.stopAccessingSecurityScopedResource() } }
          let (bytes, sha) = try Self.digest(url)
          reply = ["name": url.lastPathComponent, "bytes": bytes, "sha256": sha]
        } else {
          let copy = into!.appendingPathComponent(
            "picked-\(Int(Date().timeIntervalSince1970 * 1000)).tar")
          try FileManager.default.moveItem(at: url, to: copy)
          reply = copy.path
        }
        DispatchQueue.main.async { self.finish(reply) }
      } catch {
        DispatchQueue.main.async {
          self.finish(
            FlutterError(code: "copy_failed", message: error.localizedDescription, details: nil))
        }
      }
    }
  }

  private func finish(_ value: Any?) {
    let result = pending
    pending = nil
    result?(value)
  }

  static func digest(_ url: URL) throws -> (Int, String) {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    var hasher = SHA256()
    var total = 0
    while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
      hasher.update(data: chunk)
      total += chunk.count
    }
    return (total, hasher.finalize().map { String(format: "%02x", $0) }.joined())
  }

  static func topController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    var top = scenes.flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController
    while let shown = top?.presentedViewController { top = shown }
    return top
  }
}
