import 'dart:io';

import 'package:permission_handler/permission_handler.dart';

enum Access { microphone, contacts, calendar, location, notifications }

enum AccessState { allowed, notAsked, denied, blocked, notOnDevice }

extension AccessStateRead on AccessState {
  bool get settled =>
      this == AccessState.allowed || this == AccessState.notOnDevice;
}

abstract class PhoneAccess {
  Future<AccessState> state(Access access);

  Future<AccessState> ask(Access access);

  Future<void> openSettings();
}

class NoPhoneAccess implements PhoneAccess {
  const NoPhoneAccess();

  @override
  Future<AccessState> state(Access access) async => AccessState.notOnDevice;

  @override
  Future<AccessState> ask(Access access) async => AccessState.notOnDevice;

  @override
  Future<void> openSettings() async {}
}

class PermissionPhoneAccess implements PhoneAccess {
  const PermissionPhoneAccess();

  static Permission _permission(Access access) => switch (access) {
        Access.microphone => Permission.microphone,
        Access.contacts => Permission.contacts,
        Access.calendar => Permission.calendarFullAccess,
        Access.location => Permission.locationWhenInUse,
        Access.notifications => Permission.notification,
      };

  static bool get _onDevice => Platform.isAndroid || Platform.isIOS;

  static AccessState _read(PermissionStatus status, {required bool asked}) {
    if (status.isGranted || status.isLimited || status.isProvisional) {
      return AccessState.allowed;
    }
    if (status.isPermanentlyDenied || status.isRestricted) {
      return AccessState.blocked;
    }
    return asked ? AccessState.denied : AccessState.notAsked;
  }

  @override
  Future<AccessState> state(Access access) async {
    if (!_onDevice) {
      return access == Access.microphone
          ? AccessState.allowed
          : AccessState.notOnDevice;
    }
    return _read(await _permission(access).status, asked: false);
  }

  @override
  Future<AccessState> ask(Access access) async {
    if (!_onDevice) return state(access);
    return _read(await _permission(access).request(), asked: true);
  }

  @override
  Future<void> openSettings() => openAppSettings();
}
