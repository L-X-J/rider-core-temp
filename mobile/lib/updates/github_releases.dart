import 'package:icxl_rtemp_companion/ota/compatibility.dart';
import 'package:icxl_rtemp_companion/ota/firmware.dart';

import 'github_http.dart';
import 'release.dart';
import 'update_store.dart';

class GitHubReleases {
  GitHubReleases(this.http);
  static final shared = GitHubReleases(GitHubHttp(UpdateStore()));
  final GitHubHttp http;
  Future<List<Candidate>>? _loading;

  Future<List<Candidate>> _pages(bool refresh) async {
    final candidates = <Candidate>[];
    for (var page = 1; page <= 50; page++) {
      final result = await http.page(page, refresh: refresh);
      for (final raw in result.records) {
        final candidate = Candidate.parse(raw);
        if (candidate != null) candidates.add(candidate);
      }
      if (!result.hasNext) return candidates;
    }
    // Never select from an incomplete list or follow an arbitrary Link URL.
    throw const UpdateError('发布列表过长，暂时无法确认最新版本。');
  }

  Future<Release?> _latest(
    Product product,
    bool refresh,
    bool Function(Release) accepts, {
    FirmwareVersion? newerThan,
  }) async {
    final all = await (_loading ??= _pages(
      refresh,
    ).whenComplete(() => _loading = null));
    final sorted = all.where((item) => item.tag.product == product).toList()
      ..sort((a, b) => b.tag.compareTo(a.tag));
    for (final candidate in sorted) {
      if (newerThan != null && candidate.tag.number.compareTo(newerThan) <= 0) {
        break;
      }
      try {
        final json = await http.manifest(
          candidate.assets['update.json']!,
          refresh: refresh,
        );
        final release = candidate.validate(json);
        if (release != null && accepts(release)) return release;
      } on FormatException {
        continue;
      } on UpdateError catch (error) {
        // A deleted/broken manifest only disqualifies this release. Never
        // translate an outage or a rate limit into "up to date".
        if (error.status != 404 && error.status != 422) rethrow;
      }
    }
    return null;
  }

  Future<Release?> android(AndroidInfo installed, {bool refresh = false}) =>
      _latest(
        Product.android,
        refresh,
        (release) => release.supports(installed),
      );

  Future<Release?> firmware(
    String? current,
    String? profile, {
    bool refresh = false,
  }) async {
    final blocked = FirmwarePolicy.onlineBlock(current, profile);
    if (blocked != null) throw UpdateError(blocked);
    return _latest(
      Product.firmware,
      refresh,
      (r) => r.firmwareBlock(current, profile) == null,
      newerThan: FirmwareVersion.parse(current),
    );
  }
}

class OnlineFirmwareSource implements FirmwareSource {
  OnlineFirmwareSource(this.http, this.release, this.download);
  final GitHubHttp http;
  final Release release;
  final Download download;

  @override
  Future<FirmwarePackage> select() async {
    final bytes = await http.firmware(release, download);
    download.check();
    return FirmwarePackage.fromBytes(
      release.name,
      bytes,
      onlineMinimum: release.minimum,
    );
  }
}
