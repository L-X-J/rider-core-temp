import 'dart:io';

import 'package:flutter/services.dart';

import 'release.dart';

typedef AppSnapshot = ({AndroidInfo info, File file, String? outcome});

class AndroidInstaller {
  static const _channel = MethodChannel('com.icxl.rtemp/update');

  Future<AppSnapshot> read() async {
    final raw = (await _channel.invokeMapMethod<String, dynamic>('info'))!;
    return (
      info: AndroidInfo(
        raw['version'],
        raw['code'],
        raw['package'],
        (raw['abis'] as List).cast<String>(),
        raw['sdk'],
        raw['signer'],
      ),
      file: File(raw['path']),
      outcome: raw['outcome'] as String?,
    );
  }

  Future<void> verify(Release release) => _check('verify', release);

  Future<void> install(Release release) async {
    if (await _channel.invokeMethod<bool>('authorize') != true) {
      throw const UpdateError('未授权安装。可稍后再试，原应用和数据会保留。');
    }
    await _check('install', release);
  }

  Future<void> _check(String action, Release release) async {
    final ok = await _channel.invokeMethod<bool>(action, {
      'hash': release.hash,
      'size': release.asset.size,
      'version': release.tag.version,
      'code': release.tag.code,
      'package': androidPackage,
      'sdk': release.minSdk,
      'signer': releaseSigner,
    });
    if (ok != true) throw const UpdateError('未能核实安装包，请重试。');
  }
}
