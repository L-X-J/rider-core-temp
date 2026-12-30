import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:icxl_rtemp_companion/updates/github_http.dart';
import 'package:icxl_rtemp_companion/updates/github_releases.dart';
import 'package:icxl_rtemp_companion/updates/release.dart';
import 'package:icxl_rtemp_companion/updates/update_store.dart';

const installed = AndroidInfo(
  '1.5.2',
  8,
  androidPackage,
  ['arm64-v8a'],
  29,
  releaseSigner,
);

class MemoryStore extends UpdateStore {
  final values = <String, Map<String, dynamic>>{};
  @override
  Future<Map<String, dynamic>> read(String key) async => values[key] ?? {};
  @override
  Future<void> write(String key, Map<String, dynamic> data) async {
    values[key] = data;
  }
}

Reply reply(
  List<int> bytes, {
  int status = 200,
  Map<String, String> headers = const {},
}) => (
  status: status,
  headers: headers,
  body: Stream.value(bytes).asBroadcastStream(),
);

class Feed {
  final store = MemoryStore();
  late final repo = GitHubReleases(GitHubHttp(store, request: get));
  final entries = <Map<String, dynamic>>[];
  final files = <String, List<int>>{};
  final requests = <Uri>[];
  final tags = <String?>[];
  Request? override;

  Future<Reply> get(Uri url, String? etag) async {
    requests.add(url);
    tags.add(etag);
    if (override != null) return override!(url, etag);
    if (url.host == 'api.github.com') {
      final page = int.parse(url.queryParameters['page']!);
      if (etag == '"page-$page"') return reply([], status: 304);
      return reply(
        utf8.encode(
          jsonEncode(entries.skip((page - 1) * 100).take(100).toList()),
        ),
        headers: {'etag': '"page-$page"'},
      );
    }
    return reply(files[url.toString()]!);
  }

  Map<String, dynamic> add(
    String tag, {
    Map<String, dynamic> fields = const {},
    List<int>? data,
    String? fileName,
  }) {
    final parsed = ReleaseTag.parse(tag)!;
    final code = parsed.code;
    final version = parsed.version;
    final legacy = tag.startsWith('firmware-v004-');
    final name =
        fileName ??
        (code != null
            ? 'rider-core-temp-android-$version-$code-arm64-release.apk'
            : legacy
            ? 'rider-core-temp-v004-$version.ufw'
            : 'OCBT-T1-$version.ufw');
    final bytes = data ?? (Uint8List(512)..setAll(496, 'JLUFW'.codeUnits));
    final json = {
      'schema': code == null && !legacy ? 2 : 1,
      'product': parsed.product.name,
      'version': version,
      'commit': 'a' * 40,
      'notes': '改善更新流程，升级前请导出记录。',
      if (code == null) ...{
        if (legacy) 'board': 'v004' else 'model': 'OCBT-T1',
        'minimumVersion': '0.5.0',
        'partition': 'rlog64-v1',
        'method': 'jl-rcsp-single-bank',
      } else ...{
        'platform': 'android',
        'versionCode': code,
        'minSdk': 29,
        'certificateSha256': releaseSigner,
        'packageName': androidPackage,
        'abi': 'arm64-v8a',
      },
      'asset': {
        'name': name,
        'size': bytes.length,
        'sha256': sha256.convert(bytes).toString(),
      },
      ...fields,
    };
    Map<String, dynamic> asset(String name, List<int> content) {
      final url = 'https://github.com/$repository/releases/download/$tag/$name';
      files[url] = content;
      return {
        'name': name,
        'size': content.length,
        'digest': 'sha256:${sha256.convert(content)}',
        'state': 'uploaded',
        'browser_download_url': url,
      };
    }

    final entry = <String, dynamic>{
      'tag_name': tag,
      'draft': false,
      'prerelease': false,
      'target_commitish': 'a' * 40,
      'assets': [
        asset(name, bytes),
        asset('update.json', utf8.encode(jsonEncode(json))),
        asset('SHA256SUMS', [1]),
      ],
    };
    entries.add(entry);
    return entry;
  }
}
