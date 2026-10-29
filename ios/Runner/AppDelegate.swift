import Flutter
import MediaPlayer
import UIKit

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
  private var showing = false

  init(messenger: FlutterBinaryMessenger) {
    recordingControl = FlutterMethodChannel(
      name: "fieldr/recording_control", binaryMessenger: messenger)
    cloudBackup = FlutterMethodChannel(
      name: "fieldr/cloud_backup", binaryMessenger: messenger)
    recordingControl.setMethodCallHandler { [weak self] call, result in
      self?.onRecordingControl(call, result)
    }
    cloudBackup.setMethodCallHandler { call, result in
      FieldrPlatform.onCloudBackup(call, result)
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
