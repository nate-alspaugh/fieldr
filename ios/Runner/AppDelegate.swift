import CryptoKit
import EventKit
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
  private let calendar: FlutterMethodChannel
  private let phoneCalendar = PhoneCalendar()
  private var showing = false

  init(messenger: FlutterBinaryMessenger) {
    recordingControl = FlutterMethodChannel(
      name: "fieldr/recording_control", binaryMessenger: messenger)
    cloudBackup = FlutterMethodChannel(
      name: "fieldr/cloud_backup", binaryMessenger: messenger)
    files = FlutterMethodChannel(name: "fieldr/files", binaryMessenger: messenger)
    calendar = FlutterMethodChannel(name: "fieldr/calendar", binaryMessenger: messenger)
    recordingControl.setMethodCallHandler { [weak self] call, result in
      self?.onRecordingControl(call, result)
    }
    cloudBackup.setMethodCallHandler { call, result in
      FieldrPlatform.onCloudBackup(call, result)
    }
    files.setMethodCallHandler { [weak self] call, result in
      self?.picker.onCall(call, result)
    }
    calendar.setMethodCallHandler { [weak self] call, result in
      self?.phoneCalendar.handle(call, result)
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

final class PhoneCalendar {
  private let store = EKEventStore()

  func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "calendars":
      result(
        store.calendars(for: .event).filter { $0.allowsContentModifications }.map {
          [
            "id": $0.calendarIdentifier,
            "name": $0.title,
            "account": $0.source.title,
            "color": nil,
          ] as [String: Any?]
        })
    case "create":
      guard let id = args["calendarId"] as? String,
        let target = store.calendar(withIdentifier: id)
      else {
        result(FlutterError(code: "calendar_failed", message: "no such calendar", details: nil))
        return
      }
      let event = EKEvent(eventStore: store)
      event.calendar = target
      save(event, args, result) { result(event.eventIdentifier) }
    case "update":
      guard let id = args["eventId"] as? String, let event = store.event(withIdentifier: id)
      else {
        result(nil)
        return
      }
      save(event, args, result) { result(nil) }
    case "delete":
      if let id = args["eventId"] as? String, let event = store.event(withIdentifier: id) {
        do {
          try store.remove(event, span: .thisEvent)
        } catch {
          result(FlutterError(code: "calendar_failed", message: error.localizedDescription, details: nil))
          return
        }
      }
      result(nil)
    case "read":
      let ids = args["eventIds"] as? [String] ?? []
      result(ids.compactMap { store.event(withIdentifier: $0) }.map(PhoneCalendar.row))
    case "startingAt":
      guard let id = args["calendarId"] as? String,
        let target = store.calendar(withIdentifier: id)
      else {
        result([])
        return
      }
      let allDay = args["allDay"] as? Bool ?? false
      let startMs = (args["startMs"] as? NSNumber)?.int64Value ?? 0
      let start = PhoneCalendar.date(Double(startMs), allDay: allDay)
      let found = store.events(
        matching: store.predicateForEvents(
          withStart: start, end: start.addingTimeInterval(60), calendars: [target]))
      result(
        found.filter {
          $0.isAllDay == allDay && PhoneCalendar.ms($0.startDate, allDay: allDay) == startMs
        }.map(PhoneCalendar.row))
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func save(
    _ event: EKEvent, _ args: [String: Any], _ result: @escaping FlutterResult,
    _ done: () -> Void
  ) {
    let allDay = args["allDay"] as? Bool ?? false
    event.title = args["title"] as? String ?? ""
    event.notes = args["notes"] as? String
    event.location = args["place"] as? String
    event.isAllDay = allDay
    event.startDate = PhoneCalendar.date((args["startMs"] as? NSNumber)?.doubleValue ?? 0, allDay: allDay)
    event.endDate = PhoneCalendar.date((args["endMs"] as? NSNumber)?.doubleValue ?? 0, allDay: allDay)
    if allDay { event.endDate = event.endDate.addingTimeInterval(-1) }
    do {
      try store.save(event, span: .thisEvent)
      done()
    } catch {
      result(FlutterError(code: "calendar_failed", message: error.localizedDescription, details: nil))
    }
  }

  private static func row(_ event: EKEvent) -> [String: Any] {
    [
      "id": event.eventIdentifier ?? "",
      "calendarId": event.calendar.calendarIdentifier,
      "startMs": ms(event.startDate, allDay: event.isAllDay),
      "endMs": ms(
        event.isAllDay
          ? Calendar.current.date(byAdding: .day, value: 1, to: event.endDate.startOfDay)!
          : event.endDate,
        allDay: event.isAllDay),
      "allDay": event.isAllDay,
      "title": event.title ?? "",
      "notes": event.notes ?? "",
    ]
  }

  private static var utc: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
  }

  private static func date(_ ms: Double, allDay: Bool) -> Date {
    let at = Date(timeIntervalSince1970: ms / 1000)
    guard allDay else { return at }
    let parts = utc.dateComponents([.year, .month, .day], from: at)
    return Calendar.current.date(from: parts)!
  }

  private static func ms(_ date: Date, allDay: Bool) -> Int64 {
    guard allDay else { return Int64(date.timeIntervalSince1970 * 1000) }
    let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
    return Int64(utc.date(from: parts)!.timeIntervalSince1970 * 1000)
  }
}

extension Date {
  fileprivate var startOfDay: Date { Calendar.current.startOfDay(for: self) }
}
