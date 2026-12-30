import 'package:icxl_rtemp_companion/app_info.dart';
import 'package:icxl_rtemp_companion/ota/compatibility.dart';
import 'package:icxl_rtemp_companion/ota/firmware.dart';

const repository = 'L-X-J/OpenCoreBodyTemp';
const androidPackage = 'com.icxl.icxl_rtemp_companion';
const releaseSigner =
    '4c314a4fc876b0e8a92789d26a029e43c7d68e2f36e91e28cd08098bdce14302';
const signerMigration = '当前 App 与正式版签名不同，无法覆盖安装。请先把数据导出到应用外，再自行迁移旧版。卸载会清除应用数据。';

class UpdateError implements Exception {
  const UpdateError(this.message, {this.status});
  final String message;
  final int? status;
}

class AndroidInfo {
  const AndroidInfo(
    this.name,
    this.code,
    this.package,
    this.abis,
    this.sdk,
    this.signer,
  );
  final String name;
  final int code;
  final String package;
  final List<String> abis;
  final int sdk;
  final String signer;
}

enum Product { android, firmware }

class ReleaseTag implements Comparable<ReleaseTag> {
  ReleaseTag._(this.name, this.version, this.number, this.code);
  final String name;
  final String version;
  final FirmwareVersion number;
  final int? code;
  Product get product => code == null ? Product.firmware : Product.android;
  static const _legacyPrefix = 'firmware-${FirmwarePolicy.legacyBoard}-';
  bool get legacyFirmware => name.startsWith(_legacyPrefix);
  int get manifestSchema =>
      product == Product.firmware && !legacyFirmware ? 2 : 1;

  static ReleaseTag? parse(Object? raw) {
    if (raw is! String || raw.length > 120) return null;
    final prefix = raw.startsWith(_legacyPrefix)
        ? _legacyPrefix
        : 'firmware-$deviceModel-';
    final android = RegExp(
      r'^android-([0-9.]+)-([1-9][0-9]{0,9})$',
    ).firstMatch(raw);
    if (android == null && !raw.startsWith(prefix)) return null;
    final version = android?[1] ?? raw.substring(prefix.length);
    final number = FirmwareVersion.parse(version, stable: true);
    final code = android == null ? null : int.tryParse(android[2]!);
    if (number == null || (code != null && code > 2100000000)) return null;
    return ReleaseTag._(raw, version, number, code);
  }

  @override
  int compareTo(ReleaseTag other) =>
      code?.compareTo(other.code!) ?? number.compareTo(other.number);
}

class ReleaseAsset {
  const ReleaseAsset(this.url, this.size, this.digest);
  final Uri url;
  final int size;
  final String? digest;
}

/// The list API is the only source of asset URLs. The manifest has no URL
/// field that can redirect a download to another repository.
class Candidate {
  Candidate._(this.tag, this.assets, this.commit);
  final ReleaseTag tag;
  final Map<String, ReleaseAsset> assets;
  final String? commit;
  static final sha = RegExp(r'^[0-9a-f]{64}$');
  static final _commit = RegExp(r'^[0-9a-f]{40}$');

  static Candidate? parse(Object? raw) {
    if (raw is! Map || raw['draft'] != false || raw['prerelease'] != false) {
      return null;
    }
    final tag = ReleaseTag.parse(raw['tag_name']);
    final entries = raw['assets'];
    if (tag == null || entries is! List) return null;
    final assets = <String, ReleaseAsset>{};
    for (final a in entries) {
      if (a is! Map || a['state'] != 'uploaded') continue;
      final name = a['name'], size = a['size'], digest = a['digest'];
      if (name is! String ||
          size is! int ||
          size <= 0 ||
          !RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9._-]{0,179}$').hasMatch(name)) {
        continue;
      }
      final url =
          'https://github.com/$repository/releases/download/${tag.name}/$name';
      if (assets.containsKey(name)) return null;
      if (a['browser_download_url'] != url) continue;
      if (digest != null &&
          (digest is! String ||
              !RegExp(r'^sha256:[a-f0-9]{64}$').hasMatch(digest))) {
        continue;
      }
      assets[name] = ReleaseAsset(
        Uri.parse(url),
        size,
        (digest as String?)?.substring(7),
      );
    }
    final manifest = assets['update.json'];
    if (manifest == null ||
        manifest.size > 32768 ||
        !assets.containsKey('SHA256SUMS')) {
      return null;
    }
    final target = raw['target_commitish'];
    return Candidate._(
      tag,
      assets,
      target is String && _commit.hasMatch(target) ? target : null,
    );
  }

  Release? validate(Object? json) {
    if (json is! Map ||
        json['schema'] is! int ||
        json['schema'] != tag.manifestSchema ||
        json['product'] != tag.product.name ||
        json['version'] != tag.version) {
      return null;
    }
    final source = json['commit'], notes = json['notes'], file = json['asset'];
    if (source is! String ||
        !_commit.hasMatch(source) ||
        source == '0' * 40 ||
        (commit != null && commit != source) ||
        notes is! String ||
        notes.trim().isEmpty ||
        notes.length > 8000 ||
        file is! Map) {
      return null;
    }
    final name = file['name'], hash = file['sha256'];
    final asset = assets[name];
    if (asset == null ||
        name is! String ||
        file['size'] is! int ||
        file['size'] != asset.size ||
        hash is! String ||
        !sha.hasMatch(hash) ||
        (asset.digest != null && asset.digest != hash)) {
      return null;
    }
    if (tag.product == Product.android) {
      if (json['platform'] != 'android' ||
          json['versionCode'] is! int ||
          tag.code != json['versionCode'] ||
          json['packageName'] != androidPackage ||
          json['certificateSha256'] != releaseSigner ||
          json['abi'] != 'arm64-v8a' ||
          json['minSdk'] is! int ||
          (json['minSdk'] as int) < 29 ||
          asset.size > 150 * 1024 * 1024 ||
          name !=
              'rider-core-temp-android-${tag.version}-${tag.code}-arm64-release.apk') {
        return null;
      }
      return Release._(tag, asset, hash, notes, minSdk: json['minSdk'] as int);
    }
    final min = json['minimumVersion'];
    final oldSuffix = '${FirmwarePolicy.legacyBoard}-${tag.version}.ufw';
    final matchesTarget = tag.legacyFirmware
        ? json['board'] == FirmwarePolicy.legacyBoard &&
              !json.containsKey('model') &&
              (name == '$deviceModel-$oldSuffix' ||
                  name == 'rider-core-temp-$oldSuffix')
        : json['model'] == deviceModel &&
              !json.containsKey('board') &&
              name == '$deviceModel-${tag.version}.ufw';
    final floor = min is String
        ? FirmwareVersion.parse(min, stable: true)
        : null;
    if (floor == null ||
        floor.compareTo(FirmwarePolicy.boundary) < 0 ||
        tag.number.compareTo(floor) <= 0 ||
        json['method'] != FirmwarePolicy.method ||
        !matchesTarget ||
        json['partition'] != FirmwarePolicy.partition ||
        asset.size < 192 ||
        asset.size > FirmwarePackage.maxBytes) {
      return null;
    }
    return Release._(tag, asset, hash, notes, minimum: min as String);
  }
}

class Release {
  const Release._(
    this.tag,
    this.asset,
    this.hash,
    this.notes, {
    this.minSdk,
    this.minimum,
  });
  final ReleaseTag tag;
  final ReleaseAsset asset;
  final String hash;
  final String notes;
  final int? minSdk;
  final String? minimum;
  String get name => asset.url.pathSegments.last;
  String get sizeLabel => asset.size >= 1048576
      ? '${(asset.size / 1048576).toStringAsFixed(1)} MiB'
      : '${(asset.size / 1024).toStringAsFixed(1)} KiB';

  bool supports(AndroidInfo app) =>
      tag.product == Product.android &&
      app.package == androidPackage &&
      app.sdk >= minSdk! &&
      app.abis.contains('arm64-v8a');

  String? firmwareBlock(String? current, String? profile) =>
      FirmwarePolicy.packageBlock(
        current: current,
        profile: profile,
        target: tag.version,
        modelHint: deviceModel,
        onlineMinimum: minimum,
      );
}
