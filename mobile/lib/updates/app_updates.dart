import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'android_installer.dart';
import 'github_http.dart';
import 'github_releases.dart';
import 'release.dart';

enum AppStep {
  idle,
  checking,
  downloading,
  verifying,
  ready,
  authorizing,
  waiting,
}

class AppUpdates extends ChangeNotifier {
  AppUpdates(this.releases, this.installer);
  final GitHubReleases releases;
  final AndroidInstaller installer;
  AppSnapshot? _installed;
  AndroidInfo? get current => _installed?.info;
  Release? latest;
  AppStep step = AppStep.idle;
  String? message;
  String? _result;
  String? get result => _result;
  double progress = 0;
  Download? _task;
  Timer? _pending;
  int _polls = 0;
  bool _readingResult = false;
  bool _disposed = false;
  bool _hidden = false;
  bool get available =>
      latest != null && current != null && latest!.tag.code! > current!.code;
  bool get notify => available && !_hidden;
  bool get canInstall => current?.signer == releaseSigner;
  bool get busy => step != AppStep.idle && step != AppStep.ready;

  void _emit() {
    if (!_disposed) notifyListeners();
  }

  String _failure(Object e) => switch (e) {
    UpdateError() => e.message,
    PlatformException() => e.message ?? '系统无法处理更新，请稍后再试。',
    _ => '更新暂时不可用，请检查网络和可用空间。',
  };

  Future<void> _readInstalled() async {
    _installed = await installer.read();
    final outcome = _installed!.outcome;
    if (outcome == 'waiting') {
      step = AppStep.waiting;
      _poll();
      return;
    }
    _pending?.cancel();
    _polls = 0;
    if (outcome != null || step == AppStep.waiting) {
      _result = switch (outcome) {
        'installed' => '已安装 ${current!.name}（${current!.code}）',
        'cancelled' => '已取消安装，仍使用原版本。',
        'denied' => '系统未允许安装，请检查安装权限。',
        'storage' => '可用空间不足，请清理后重试。',
        'failed' => '系统安装失败，请重试。',
        _ => '未能确认安装结果，请核对当前版本。',
      };
      if (step == AppStep.waiting) {
        step = available && (outcome == 'cancelled' || outcome == 'denied')
            ? AppStep.ready
            : AppStep.idle;
      }
    }
  }

  // Install callbacks may arrive after onResume, or after a process restart.
  void _poll() {
    _pending?.cancel();
    if (!_disposed && _polls++ < 60) {
      _pending = Timer(const Duration(seconds: 2), reconcile);
    }
  }

  Future<void> reconcile() async {
    if (_disposed || step != AppStep.waiting || _readingResult) return;
    _readingResult = true;
    try {
      await _readInstalled();
    } catch (e) {
      message = _failure(e);
      step = AppStep.idle;
    } finally {
      _readingResult = false;
    }
    _emit();
  }

  Future<void> check({bool manual = false}) async {
    if (busy || _disposed) return;
    step = AppStep.checking;
    message = null;
    _emit();
    try {
      await _readInstalled();
      if (_disposed || step == AppStep.waiting) return;
      // Show the local version and any installer result even on a slow link.
      _emit();
      final prefs = await releases.http.store.read('reminders');
      final update = await releases.android(current!, refresh: manual);
      if (_disposed) return;
      latest = update;
      final later = prefs['later'];
      // Manual checks still show the offer on the details page. They must
      // not undo a saved preference for the scan screen.
      _hidden =
          prefs['ignore'] == update?.tag.code ||
          (prefs['deferred'] == update?.tag.code &&
              later is int &&
              later > DateTime.now().millisecondsSinceEpoch);
      if (update == null) {
        message = '暂时没有适用于此手机的正式版本。';
      } else if (!available && canInstall) {
        message = update.tag.code == current!.code
            ? '已是最新版本。'
            : '当前版本高于已发布的版本，无需更新。';
      }
    } catch (e) {
      latest = null;
      message = _failure(e);
    } finally {
      if (step == AppStep.checking) step = AppStep.idle;
      _emit();
    }
  }

  Future<void> defer({required bool ignore}) async {
    if (!available || busy) return;
    final code = latest!.tag.code;
    _hidden = true;
    _emit();
    await releases.http.store.write(
      'reminders',
      ignore
          ? {'ignore': code}
          : {
              'deferred': code,
              'later': DateTime.now()
                  .add(const Duration(days: 1))
                  .millisecondsSinceEpoch,
            },
    );
  }

  void cancel() => _task?.cancel();

  Future<void> download() async {
    if (!available || busy || !canInstall) return;
    final release = latest!;
    message = _result = null;
    progress = 0;
    step = AppStep.downloading;
    final task = _task = Download((fraction) {
      if ((progress * 100).floor() == (fraction * 100).floor()) return;
      progress = fraction;
      _emit();
    });
    _emit();
    try {
      await releases.http.apk(release, _installed!.file, task);
      task.check();
      step = AppStep.verifying;
      _emit();
      await installer.verify(release);
      step = AppStep.ready;
    } catch (e) {
      message = _failure(e);
      step = AppStep.idle;
    } finally {
      _task = null;
      _emit();
    }
  }

  Future<void> install() async {
    if (step != AppStep.ready || !available || !canInstall) return;
    message = _result = null;
    step = AppStep.authorizing;
    _emit();
    try {
      await installer.install(latest!);
      step = AppStep.waiting;
      _poll();
    } catch (e) {
      message = _failure(e);
      step = e is UpdateError ? AppStep.ready : AppStep.idle;
    }
    _emit();
  }

  @override
  void dispose() {
    _disposed = true;
    _pending?.cancel();
    cancel();
    super.dispose();
  }
}
