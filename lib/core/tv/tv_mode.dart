import 'package:hiddify/features/profile/add/phone_import/phone_import_notifier.dart';

/// DgadenVPN: whether the app runs on Android TV / Google TV.
///
/// Read once at startup (see bootstrap) and then used synchronously: the TV
/// gets a remote-friendly home screen and no navigation rail.
abstract final class TvMode {
  static bool isTv = false;

  static Future<void> detect() async {
    try {
      isTv = await isAndroidTelevision();
    } catch (_) {
      isTv = false;
    }
  }
}
