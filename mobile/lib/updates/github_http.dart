import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:icxl_rtemp_companion/app_info.dart';

import 'release.dart';
import 'update_store.dart';

typedef Reply = ({
  int status,
  Map<String, String> headers,
  Stream<List<int>> body,
});
typedef Request = Future<Reply> Function(Uri url, String? etag);

class Download {
  Download([this.onProgress]);
  final void Function(double)? onProgress;
  bool _cancelled = false;
  bool get cancelled => _cancelled;
  void Function()? _abort;
  void cancel() {
    _cancelled = true;
    _abort?.call();
  }

  void check() {
    if (_cancelled) throw const UpdateError('已取消下载。');
  }
}

class GitHubHttp {
  GitHubHttp(
    this.store, {
    this.request,
    this.timeout = const Duration(seconds: 15),
  });
  final UpdateStore store;
  final Request? request;
  final Duration timeout;
  static const _rate = 'rate';
  static final _assetPath = RegExp(
    '^/${RegExp.escape(repository)}/releases/download/'
    r'[A-Za-z0-9.-]+/[A-Za-z0-9._-]+$',
  );
  static const _hosts = {
    'release-assets.githubusercontent.com',
    'objects.githubusercontent.com',
    'github-releases.githubusercontent.com',
  };

  static bool trustedRedirect(Uri url) =>
      url.scheme == 'https' &&
      !url.hasPort &&
      url.userInfo.isEmpty &&
      !url.hasFragment &&
      _hosts.contains(url.host);

  Future<Reply> _request(HttpClient client, Uri url, String? etag) async {
    final req = await client.getUrl(url).timeout(timeout);
    req.followRedirects = false;
    req.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    if (url.host == 'api.github.com') {
      req.headers.set('Accept', 'application/vnd.github+json');
      req.headers.set('X-GitHub-Api-Version', '2022-11-28');
      if (etag != null) req.headers.set('If-None-Match', etag);
    }
    final response = await req.close().timeout(timeout);
    final headers = <String, String>{};
    response.headers.forEach(
      (key, values) => headers[key.toLowerCase()] = values.join(','),
    );
    return (status: response.statusCode, headers: headers, body: response);
  }

  Future<void> _checkStatus(Reply reply) async {
    final code = reply.status;
    if (code == 403 || code == 429) {
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final retry = int.tryParse(reply.headers['retry-after'] ?? '');
      final reset = int.tryParse(reply.headers['x-ratelimit-reset'] ?? '');
      final wait = retry ?? (reset == null ? 60 : reset - now);
      await store.write(_rate, {'until': now + wait.clamp(60, 86400)});
      throw UpdateError('GitHub 暂时限制了请求，请稍后再试。', status: code);
    }
    if (code == 404) {
      throw const UpdateError('找不到发布记录或附件，请重新检查更新。', status: 404);
    }
    if (code != 200) throw UpdateError('GitHub 暂时不可用，请稍后重试。', status: code);
  }

  /// Redirects are evaluated per hop, only after the canonical Release URL.
  /// A separate client per operation lets cancellation close just this stream.
  Future<({Uint8List bytes, String? etag, String? link})?> _read(
    Uri url,
    int limit, {
    String? etag,
    Download? task,
    IOSink? sink,
    int? exact,
  }) async {
    final api = url.host == 'api.github.com';
    if (url.scheme != 'https' ||
        url.userInfo.isNotEmpty ||
        url.hasPort ||
        url.hasFragment ||
        (api
            ? url.path != '/repos/$repository/releases'
            : url.host != 'github.com' ||
                  url.hasQuery ||
                  !_assetPath.hasMatch(url.path))) {
      throw const UpdateError('下载地址不属于官方发布，请重新检查。');
    }
    task?.check();
    final rate = await store.read(_rate);
    final until = rate['until'];
    if (until is int && until > DateTime.now().millisecondsSinceEpoch ~/ 1000) {
      throw const UpdateError('请求过于频繁，请稍后再试。', status: 429);
    }
    final client = request == null
        ? (HttpClient()
            ..userAgent = appName
            ..autoUncompress = false
            ..connectionTimeout = timeout)
        : null;
    void abort() => client?.close(force: true);
    task?._abort = abort;
    final deadline = Timer(
      task == null ? const Duration(seconds: 35) : const Duration(minutes: 10),
      abort,
    );
    try {
      for (var hop = 0; hop <= 4; hop++) {
        task?.check();
        final reply =
            await (request?.call(url, etag) ?? _request(client!, url, etag))
                .timeout(timeout);
        task?.check();
        if (api && reply.status == 304 && etag != null) return null;
        if (!api && const {301, 302, 303, 307, 308}.contains(reply.status)) {
          final location = Uri.tryParse(reply.headers['location'] ?? '');
          if (location == null || !trustedRedirect(location)) break;
          await reply.body.listen(null).cancel();
          url = location;
          continue;
        }
        await _checkStatus(reply);
        final length = int.tryParse(reply.headers['content-length'] ?? '');
        if (length != null &&
            (length > limit || exact != null && exact != length)) {
          throw const UpdateError('文件大小与发布记录不符。', status: 422);
        }
        final bytes = BytesBuilder(copy: false);
        var received = 0;
        await for (final chunk in reply.body.timeout(timeout)) {
          task?.check();
          received += chunk.length;
          if (received > limit) {
            throw const UpdateError('文件超过预期大小，已停止下载。', status: 422);
          }
          if (sink != null) {
            sink.add(chunk);
            if (received ~/ 524288 != (received - chunk.length) ~/ 524288) {
              await sink.flush();
            }
          } else {
            bytes.add(chunk);
          }
          task?.onProgress?.call(received / limit);
        }
        task?.check();
        if (exact != null && received != exact) {
          throw const UpdateError('下载不完整，请重试。', status: 422);
        }
        return (
          bytes: bytes.takeBytes(),
          etag: reply.headers['etag'],
          link: reply.headers['link'],
        );
      }
      throw const UpdateError('下载跳转地址不受信任，已停止下载。');
    } on TimeoutException {
      throw const UpdateError('连接 GitHub 超时，请检查网络后重试。');
    } on IOException {
      task?.check();
      throw const UpdateError('无法完成下载，请检查网络和可用空间后重试。');
    } finally {
      deadline.cancel();
      task?._abort = null;
      abort();
    }
  }

  Future<({List records, bool hasNext})> page(
    int page, {
    required bool refresh,
  }) async {
    final key = 'releases-$page';
    final saved = await store.read(key);
    final stamp = saved['time'];
    final now = DateTime.now().millisecondsSinceEpoch;
    // Release URLs and ETags from before a repository rename are stale.
    final cached = saved['repository'] == repository ? saved['data'] : null;
    final next = saved['hasNext'];
    if (!refresh &&
        cached is List &&
        stamp is int &&
        now >= stamp &&
        now - stamp < const Duration(hours: 6).inMilliseconds) {
      return (
        records: cached,
        hasNext: next is bool ? next : cached.length == 100,
      );
    }
    final url = Uri.https('api.github.com', '/repos/$repository/releases', {
      'per_page': '100',
      'page': '$page',
    });
    final tag = saved['etag'];
    final result = await _read(
      url,
      8 * 1024 * 1024,
      etag: cached is List && tag is String && !tag.contains(RegExp(r'[\r\n]'))
          ? tag
          : null,
    );
    final data = result == null
        ? cached
        : jsonDecode(utf8.decode(result.bytes));
    if (data is! List || data.length > 100) {
      throw const UpdateError('更新列表格式异常，请稍后重试。');
    }
    // Use Link only as a continuation flag. The next request is always
    // built here from a numeric page and the pinned repository.
    final hasNext = result == null && next is bool
        ? next
        : result?.link?.contains('rel="next"') ?? data.length == 100;
    await store.write(key, {
      'repository': repository,
      'data': data,
      'hasNext': hasNext,
      'etag': result == null ? tag : result.etag,
      'time': now,
    });
    return (records: data, hasNext: hasNext);
  }

  Future<Object?> manifest(ReleaseAsset asset, {required bool refresh}) async {
    final key = 'manifest-${sha256.convert(utf8.encode(asset.url.toString()))}';
    final saved = await store.read(key);
    final encoded = saved['bytes'];
    if (encoded is String && (!refresh || asset.digest != null)) {
      try {
        final bytes = base64Decode(encoded);
        if (bytes.length == asset.size &&
            sha256.convert(bytes).toString() ==
                (asset.digest ?? saved['hash'])) {
          return jsonDecode(utf8.decode(bytes));
        }
      } on FormatException {
        /* Re-fetch damaged cache entries. */
      }
    }
    final result = (await _read(asset.url, asset.size, exact: asset.size))!;
    final hash = sha256.convert(result.bytes).toString();
    if (asset.digest != null && hash != asset.digest) {
      throw const FormatException();
    }
    final json = jsonDecode(utf8.decode(result.bytes));
    await store.write(key, {'bytes': base64Encode(result.bytes), 'hash': hash});
    return json;
  }

  Future<Uint8List> firmware(Release release, Download task) async {
    if (release.tag.product != Product.firmware) {
      throw const UpdateError('请选择固件升级包。');
    }
    final size = release.asset.size;
    final data = (await _read(
      release.asset.url,
      size,
      task: task,
      exact: size,
    ))!.bytes;
    if (sha256.convert(data).toString() != release.hash) {
      throw const UpdateError('固件校验失败，请重新下载。');
    }
    return data;
  }

  Future<void> apk(Release release, File file, Download task) async {
    if (release.tag.product != Product.android) {
      throw const UpdateError('请选择 Android 安装包。');
    }
    final size = release.asset.size;
    await file.parent.create(recursive: true);
    final output = file.openWrite();
    // Observe asynchronous write errors even if the network fails first.
    unawaited(output.done.catchError((Object _) {}));
    var verified = false;
    try {
      try {
        await _read(
          release.asset.url,
          size,
          task: task,
          sink: output,
          exact: size,
        );
        await output.flush();
      } finally {
        await output.close();
      }
      task.check();
      if (await file.length() != size ||
          (await sha256.bind(file.openRead()).first).toString() !=
              release.hash) {
        throw const UpdateError('安装包校验失败，请重新下载。');
      }
      task.check();
      verified = true;
    } finally {
      if (!verified && await file.exists()) await file.delete();
    }
  }
}
