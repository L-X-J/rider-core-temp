import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icxl_rtemp_companion/ble/ble_controller.dart';
import 'package:icxl_rtemp_companion/ota/compatibility.dart';
import 'package:icxl_rtemp_companion/ota/firmware.dart';
import 'package:icxl_rtemp_companion/theme/app_theme.dart';
import 'package:icxl_rtemp_companion/ui/scan_page.dart';
import 'package:icxl_rtemp_companion/updates/android_installer.dart';
import 'package:icxl_rtemp_companion/updates/app_updates.dart';
import 'package:icxl_rtemp_companion/updates/github_http.dart';
import 'package:icxl_rtemp_companion/updates/github_releases.dart';
import 'package:icxl_rtemp_companion/updates/release.dart';

import 'release_fixture.dart';

class _Installer extends AndroidInstaller {
  AndroidInfo app = installed;
  String? outcome;
  late File file;
  bool granted = true;
  int installs = 0;
  int checks = 0;
  @override
  Future<AppSnapshot> read() async => (info: app, file: file, outcome: outcome);
  @override
  Future<void> verify(Release release) async {
    checks++;
  }

  @override
  Future<void> install(Release release) async {
    if (!granted) throw const UpdateError('未授权安装');
    installs++;
    outcome = 'waiting';
  }
}

void main() {
  final failed = throwsA(isA<UpdateError>());
  test('strict SemVer, metadata and migration boundaries', () {
    int cmp(String a, String b) =>
        FirmwareVersion.parse(a)!.compareTo(FirmwareVersion.parse(b)!);
    expect(cmp('0.10.0', '0.9.9'), greaterThan(0));
    expect(cmp('1.0.0-rc.10', '1.0.0-rc.2'), greaterThan(0));
    expect(cmp('1.0.0+build.1', '1.0.0+build.2'), 0);
    for (final bad in [
      '01.2.3',
      '0.04.1',
      '1.2',
      'v1.2.3',
      '1.0.0-00',
      '0.6.0-',
      '0.1.0+',
      '1.2.3\n',
    ]) {
      expect(FirmwareVersion.parse(bad), isNull, reason: bad);
    }
    for (final old in ['0.3.1-rc.1', '0.4.9', '0.5.0-rc.1']) {
      for (final target in ['0.5.0', '0.5.1', '0.10.0', '1.0.0']) {
        expect(
          FirmwarePolicy.packageBlock(
            current: old,
            profile: null,
            target: target,
            modelHint: 'OCBT-T1',
          ),
          contains('有线'),
        );
      }
    }
    for (final target in ['0.4.9', '0.6.0', 'bad', null]) {
      expect(
        FirmwarePolicy.packageBlock(
          current: '0.6.0',
          profile: FirmwarePolicy.identity,
          target: target,
          modelHint: 'OCBT-T1',
        ),
        isNotNull,
      );
    }
    for (final profile in [null, 'RCT1:unverified', FirmwarePolicy.identity]) {
      expect(
        FirmwarePolicy.packageBlock(
          current: '0.6.2',
          profile: profile,
          target: '0.7.0',
          modelHint: 'OCBT-T1',
        ),
        isNull,
      );
      for (final hint in [null, 'OCBT-T2']) {
        expect(
          FirmwarePolicy.packageBlock(
            current: '0.6.2',
            profile: profile,
            target: '0.7.0',
            modelHint: hint,
          ),
          isNotNull,
        );
      }
    }
    for (final profile in ['RCT1:factory', 'RCT1:legacy', 'RCT1:layout']) {
      for (final hint in [null, 'OCBT-T1', 'OCBT-T2']) {
        expect(
          FirmwarePolicy.packageBlock(
            current: '0.6.0',
            profile: profile,
            target: '0.7.0',
            modelHint: hint,
          ),
          isNotNull,
        );
      }
    }
    expect(
      FirmwarePolicy.packageBlock(
        current: '0.3.1-rc.1',
        profile: null,
        target: '0.4.0',
        modelHint: null,
      ),
      isNull,
    );
  });

  test('no release, cached result and manual conditional request', () async {
    final feed = Feed();
    expect(await feed.repo.android(installed), isNull);
    expect(await feed.repo.android(installed), isNull);
    expect(feed.requests, hasLength(1));
    expect(await feed.repo.android(installed, refresh: true), isNull);
    expect(feed.tags, [null, '"page-1"']);
  });

  test(
    'a short page with a next link stays paginated after 304 without following arbitrary URLs',
    () async {
      final feed = Feed()..add('android-1.6.0-9');
      feed.override = (url, etag) async {
        if (url.host == 'github.com') return reply(feed.files[url.toString()]!);
        expect(url.host, 'api.github.com');
        if (etag != null) return reply([], status: 304);
        if (url.queryParameters['page'] == '1') {
          return reply(
            utf8.encode('[]'),
            headers: {
              'link': '<https://untrusted.test/>; rel="next"',
              'etag': '"one"',
            },
          );
        }
        return reply(
          utf8.encode(jsonEncode(feed.entries)),
          headers: {'etag': '"two"'},
        );
      };
      for (final refresh in [false, true]) {
        expect(
          (await feed.repo.android(installed, refresh: refresh))?.tag.code,
          9,
        );
      }
      expect(feed.tags, containsAllInOrder(['"one"', '"two"']));
    },
  );

  test(
    'mixed multi-page releases sort numerically and skip invalid or incompatible releases',
    () async {
      final feed = Feed();
      feed.add('android-9.0.0-100')['draft'] = true;
      feed.add('android-9.0.0-99')['prerelease'] = true;
      feed.add('android-9.0.0-98', fields: {'packageName': 'wrong'});
      feed.add('android-9.0.0-97', fields: {'certificateSha256': 'b' * 64});
      feed.add('android-9.0.0-96', fields: {'abi': 'x86_64'});
      feed.add('android-9.0.0-95', fields: {'minSdk': 31});
      feed.add('android-9.0.0-94', fields: {'platform': 'ios'});
      feed.add('android-9.0.0-93', fields: {'schema': 2});
      feed.add('android-9.0.0-92', fields: {'commit': 'b' * 40});
      feed.add('android-9.0.0-91', fields: {'versionCode': 90});
      (feed.add('android-9.0.0-90')['assets'] as List).removeAt(1);
      feed.add('android-9.0.0-9');
      feed.add('firmware-v004-0.9.9');
      feed.add('firmware-OCBT-T1-0.13.0', fields: {'model': 'OCBT-T2'});
      feed.add('firmware-OCBT-T1-0.12.0', fields: {'partition': 'other'});
      feed.add('firmware-OCBT-T1-0.11.0', fields: {'minimumVersion': '0.10.0'});
      feed.entries.addAll(
        List.filled(100, {
          'tag_name': 'snapshot',
          'draft': false,
          'prerelease': false,
        }),
      );
      feed.add('firmware-OCBT-T1-0.10.0');
      feed.add('android-2.0.0-10');
      expect((await feed.repo.android(installed))!.tag.code, 10);
      expect(
        (await feed.repo.firmware(
          '0.6.0',
          FirmwarePolicy.identity,
        ))!.tag.version,
        '0.10.0',
      );
      expect(
        feed.requests.where((url) => url.host == 'api.github.com'),
        hasLength(2),
      );
      expect(
        await feed.repo.firmware('0.15.0', FirmwarePolicy.identity),
        isNull,
      );
      expect(ReleaseTag.parse('firmware-OCBT-T1-0.11.0-rc.1'), isNull);
      expect(ReleaseTag.parse('firmware-v003-0.11.0'), isNull);
      expect(ReleaseTag.parse('firmware-OCBT-T2-0.11.0'), isNull);
    },
  );

  test(
    'firmware tags require matching target metadata and asset names',
    () async {
      final feed = Feed()
        ..add('firmware-OCBT-T1-0.12.0', fields: {'schema': 1})
        ..add('firmware-v004-0.11.0', fields: {'schema': 2})
        ..add('firmware-OCBT-T1-0.10.0', fields: {'board': 'v004'})
        ..add('firmware-OCBT-T1-0.9.0', fields: {'model': null})
        ..add('firmware-OCBT-T1-0.8.0', fileName: 'OCBT-T2-0.8.0.ufw')
        ..add('firmware-v004-0.7.3', fields: {'board': 'v003'})
        ..add('firmware-v004-0.7.2', fields: {'model': 'OCBT-T2'})
        ..add('firmware-v004-0.7.1', fileName: 'OCBT-T1-0.7.1.ufw')
        ..add('firmware-v004-0.7.0');
      final legacy = await feed.repo.firmware('0.6.2', 'RCT1:unverified');
      expect(legacy?.name, 'rider-core-temp-v004-0.7.0.ufw');
      final transitional = Feed()
        ..add('firmware-v004-0.6.2', fileName: 'OCBT-T1-v004-0.6.2.ufw');
      expect(
        (await transitional.repo.firmware('0.6.1', null))?.name,
        'OCBT-T1-v004-0.6.2.ufw',
      );
    },
  );

  test('online updates accept missing or unverified registration', () async {
    final feed = Feed()..add('firmware-OCBT-T1-0.7.0');
    for (final profile in [null, 'RCT1:unverified']) {
      final release = await feed.repo.firmware('0.6.2', profile);
      expect(release?.tag.version, '0.7.0');
      expect(release!.firmwareBlock('0.6.2', profile), isNull);
      expect(release.firmwareBlock('0.7.0', profile), isNotNull);
      expect(release.firmwareBlock('0.4.9', profile), isNotNull);
    }
  });

  test(
    'incompatible hardware, malformed profile or unknown version blocks online updates',
    () async {
      final feed = Feed();
      for (final id in [
        'RCT1:layout',
        'RCT1:factory',
        'RCT1:legacy',
        'v004',
        'RCT1:v004:rlog64-v1\x00',
      ]) {
        await expectLater(feed.repo.firmware('0.6.0', id), failed);
      }
      await expectLater(
        feed.repo.firmware(null, FirmwarePolicy.identity),
        failed,
      );
      expect(feed.requests, isEmpty);
    },
  );

  test(
    'refuses untrusted asset URLs and redirects, including credential and hostname tricks',
    () async {
      final feed = Feed();
      final entry = feed.add('android-2.0.0-10');
      final assets = entry['assets'] as List;
      assets.first['browser_download_url'] =
          'https://github.com/elsewhere/asset.apk';
      expect(await feed.repo.android(installed), isNull);
      for (final url in [
        'http://objects.githubusercontent.com/file',
        'https://evil.test/asset',
        'https://release-assets.githubusercontent.com.evil.test/file',
        'https://u@objects.githubusercontent.com/a',
        'https://objects.githubusercontent.com:9000/a',
      ]) {
        expect(GitHubHttp.trustedRedirect(Uri.parse(url)), isFalse);
      }
      final safe = Feed()..add('firmware-OCBT-T1-0.7.0');
      final release = (await safe.repo.firmware(
        '0.6.0',
        FirmwarePolicy.identity,
      ))!;
      safe.override = (url, _) async =>
          reply([], status: 302, headers: {'location': 'https://evil.test'});
      await expectLater(safe.repo.http.firmware(release, Download()), failed);
      safe.override = (url, _) async => url.host == 'github.com'
          ? reply(
              [],
              status: 302,
              headers: {
                'location':
                    'https://release-assets.githubusercontent.com/asset?sig=test',
              },
            )
          : reply(safe.files[release.asset.url.toString()]!);
      expect(
        (await OnlineFirmwareSource(
          safe.repo.http,
          release,
          Download(),
        ).select()).versionHint,
        '0.7.0',
      );
    },
  );

  test('timeout, missing list, rate limits and retry after failure', () async {
    for (final status in [403, 404, 429, 500]) {
      final feed = Feed()
        ..override = (url, _) async =>
            reply([], status: status, headers: {'retry-after': '120'});
      await expectLater(
        feed.repo.android(installed),
        throwsA(isA<UpdateError>().having((e) => e.status, 'status', status)),
      );
      feed.override = null;
      if (status == 403 || status == 429) {
        await expectLater(feed.repo.android(installed, refresh: true), failed);
        expect(feed.requests, hasLength(1));
        feed.store.values.clear();
      }
      expect(await feed.repo.android(installed, refresh: true), isNull);
    }
    final http = GitHubHttp(
      MemoryStore(),
      timeout: const Duration(milliseconds: 5),
      request: (_, _) => Completer<Reply>().future,
    );
    await expectLater(GitHubReleases(http).android(installed), failed);
  });

  test(
    'corrupt, truncated, oversized, interrupted, wrong format or cancelled downloads fail closed',
    () async {
      final feed = Feed()..add('firmware-OCBT-T1-0.7.0');
      final release = (await feed.repo.firmware(
        '0.6.0',
        FirmwarePolicy.identity,
      ))!;
      for (final length in [500, 512, 513]) {
        feed.override = (url, _) async => reply(List.filled(length, 0));
        await expectLater(
          OnlineFirmwareSource(feed.repo.http, release, Download()).select(),
          failed,
        );
      }
      feed.override = (url, _) async => (
        status: 200,
        headers: <String, String>{},
        body: Stream<List<int>>.error(const SocketException('lost')),
      );
      await expectLater(
        OnlineFirmwareSource(feed.repo.http, release, Download()).select(),
        failed,
      );
      final bad = Feed()
        ..add('firmware-OCBT-T1-0.7.0', data: List.filled(512, 1));
      final wrong = (await bad.repo.firmware(
        '0.6.0',
        FirmwarePolicy.identity,
      ))!;
      await expectLater(
        OnlineFirmwareSource(bad.repo.http, wrong, Download()).select(),
        throwsA(isA<OtaException>()),
      );
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/test.apk');
      final apk = Feed()..add('android-2.0.0-10');
      final update = (await apk.repo.android(installed))!;
      late Download task;
      task = Download((_) {
        task.cancel();
      });
      await expectLater(apk.repo.http.apk(update, file, task), failed);
      expect(await file.exists(), isFalse);
      apk.override = (_, _) async => reply(List.filled(512, 0));
      await expectLater(apk.repo.http.apk(update, file, Download()), failed);
      expect(await file.exists(), isFalse);
    },
  );

  test(
    'Android checks actual code, signer, deferrals, permission denial, installer cancellation and readback',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      final native = _Installer()..file = File('${dir.path}/test.apk');
      final feed = Feed()..add('android-1.6.0-9');
      final updates = AppUpdates(feed.repo, native);
      addTearDown(updates.dispose);
      for (final code in [9, 10]) {
        native.app = AndroidInfo(
          '1.0.0',
          code,
          androidPackage,
          ['arm64-v8a'],
          33,
          releaseSigner,
        );
        await updates.check();
        expect(updates.available, isFalse);
        await updates.download();
        expect(native.checks, 0);
      }
      native.app = const AndroidInfo(
        '1.5.2',
        8,
        androidPackage,
        ['arm64-v8a'],
        33,
        'debug',
      );
      await updates.check();
      expect(updates.canInstall, isFalse);
      await updates.download();
      expect(native.checks, 0);
      native.app = installed;
      await updates.check();
      for (final ignore in [false, true]) {
        await updates.defer(ignore: ignore);
        await updates.check();
        expect(updates.notify, isFalse);
        await updates.check(manual: true);
        expect(updates.available, isTrue);
        expect(updates.notify, isFalse);
      }
      await updates.download();
      expect(native.checks, 1);
      expect(updates.step, AppStep.ready);
      native.granted = false;
      await updates.install();
      expect(native.installs, 0);
      native.granted = true;
      await updates.install();
      expect(updates.step, AppStep.waiting);
      expect(updates.result, isNull);
      native.outcome = 'cancelled';
      await updates.reconcile();
      expect(updates.result, contains('取消'));
      await updates.install();
      native.outcome = 'installed';
      native.app = const AndroidInfo(
        '1.6.0',
        9,
        androidPackage,
        ['arm64-v8a'],
        33,
        releaseSigner,
      );
      await updates.reconcile();
      expect(updates.result, contains('已安装'));
      expect(updates.available, isFalse);
    },
  );

  testWidgets(
    'scan page offers updates without a BLE connection, incompatible signatures give migration advice',
    (tester) async {
      final native = _Installer()
        ..file = File('unused')
        ..app = const AndroidInfo(
          '1.5.2',
          8,
          androidPackage,
          ['arm64-v8a'],
          33,
          'debug',
        );
      final feed = Feed()..add('android-1.6.0-9');
      final updates = AppUpdates(feed.repo, native);
      final link = BleController();
      addTearDown(link.dispose);
      addTearDown(updates.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: ScanPage(controller: link, updates: updates),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('有新版本'));
      await tester.pumpAndSettle();
      expect(find.text(signerMigration), findsOneWidget);
      expect(find.text('下载更新'), findsNothing);
      expect(find.text('检查更新'), findsOneWidget);
    },
  );

  test(
    'a verified installation result survives an offline startup and manual retry',
    () async {
      final native = _Installer()
        ..file = File('unused')
        ..outcome = 'installed';
      final feed = Feed()
        ..override = (url, etag) async =>
            throw const SocketException('offline');
      final updates = AppUpdates(feed.repo, native);
      addTearDown(updates.dispose);
      await updates.check();
      expect(updates.result, contains('已安装'));
      expect(updates.busy, isFalse);
      native.outcome = null;
      feed.override = null;
      await updates.check(manual: true);
      expect(updates.result, contains('已安装'));
      expect(updates.latest, isNull);
    },
  );

  testWidgets(
    'installer requires explicit authorization before the native install call',
    (tester) async {
      const channel = MethodChannel('com.icxl.rtemp/update');
      final calls = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return false;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final feed = Feed()..add('android-1.6.0-9');
      await expectLater(
        AndroidInstaller().install((await feed.repo.android(installed))!),
        failed,
      );
      expect(calls, ['authorize']);
    },
  );
}
