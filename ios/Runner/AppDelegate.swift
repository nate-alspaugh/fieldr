import EventKit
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
  private let calendar: FlutterMethodChannel
  private let phoneCalendar = PhoneCalendar()
  private var showing = false

  init(messenger: FlutterBinaryMessenger) {
    recordingControl = FlutterMethodChannel(
      name: "fieldr/recording_control", binaryMessenger: messenger)
    cloudBackup = FlutterMethodChannel(
      name: "fieldr/cloud_backup", binaryMessenger: messenger)
    calendar = FlutterMethodChannel(name: "fieldr/calendar", binaryMessenger: messenger)
    recordingControl.setMethodCallHandler { [weak self] call, result in
      self?.onRecordingControl(call, result)
    }
    cloudBackup.setMethodCallHandler { call, result in
      FieldrPlatform.onCloudBackup(call, result)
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
      result(
        ids.compactMap { store.event(withIdentifier: $0) }.map {
          [
            "id": $0.eventIdentifier ?? "",
            "calendarId": $0.calendar.calendarIdentifier,
            "startMs": PhoneCalendar.ms($0.startDate, allDay: $0.isAllDay),
            "endMs": PhoneCalendar.ms(
              $0.isAllDay ? Calendar.current.date(byAdding: .day, value: 1, to: $0.endDate.startOfDay)! : $0.endDate,
              allDay: $0.isAllDay),
            "allDay": $0.isAllDay,
            "title": $0.title ?? "",
          ] as [String: Any]
        })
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
