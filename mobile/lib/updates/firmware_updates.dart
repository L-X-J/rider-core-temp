import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:icxl_rtemp_companion/ble/ble_controller.dart';
import 'package:icxl_rtemp_companion/ota/compatibility.dart';

import 'github_releases.dart';
import 'release.dart';

/// A catalogue response belongs to one connection and its device metadata.
/// Even reconnecting the same peripheral invalidates the previous offer.
class FirmwareUpdates extends ChangeNotifier {
  FirmwareUpdates(this.ble, this.releases) {
    ble.addListener(_sync);
    _sync();
  }
  final BleController ble;
  final GitHubReleases releases;

  ({OtaTarget? target, String? model, String? revision, String? identity})?
  _session;
  Release? latest;
  String? message;
  bool checking = false;
  Timer? _timer;

  String? get blocked =>
      FirmwarePolicy.modelBlock(ble.updateModel) ??
      FirmwarePolicy.onlineBlock(
        ble.status.firmwareVersion,
        ble.updateIdentity,
      );

  void _sync() {
    final session = (
      target: ble.upgrading ? null : ble.otaTarget,
      model: ble.updateModel,
      revision: ble.status.firmwareVersion,
      identity: ble.updateIdentity,
    );
    if (_session == session) return;
    _session = session;
    _timer?.cancel();
    latest = null;
    message = null;
    checking = false;
    if (session.target != null && blocked == null) {
      _timer = Timer(const Duration(seconds: 2), check);
    }
    notifyListeners();
  }

  Future<void> check({bool manual = false}) async {
    final session = _session;
    if (session == null ||
        session.target == null ||
        checking ||
        ble.upgrading ||
        blocked != null) {
      return;
    }
    _timer?.cancel();
    checking = true;
    message = null;
    latest = null;
    notifyListeners();
    try {
      final found = await releases.firmware(
        session.revision,
        session.identity,
        refresh: manual,
      );
      if (_session != session) return;
      latest = found;
      if (found == null) message = '暂无适合这台设备的新固件。';
    } catch (e) {
      if (_session != session) return;
      message = e is UpdateError ? e.message : '在线检查暂时不可用，可选择本地文件。';
    } finally {
      if (_session == session) {
        checking = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _session = null;
    _timer?.cancel();
    ble.removeListener(_sync);
    super.dispose();
  }
}
