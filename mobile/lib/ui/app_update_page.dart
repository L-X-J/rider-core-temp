import 'package:flutter/material.dart';
import 'package:icxl_rtemp_companion/app_info.dart';
import 'package:icxl_rtemp_companion/theme/app_theme.dart';
import 'package:icxl_rtemp_companion/updates/app_updates.dart';
import 'package:icxl_rtemp_companion/updates/release.dart';

class AppUpdatePage extends StatelessWidget {
  const AppUpdatePage({super.key, required this.updates});
  final AppUpdates updates;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: updates,
    builder: (context, _) {
      final app = updates.current;
      final release = updates.latest;
      final step = updates.step;
      final downloading = step == AppStep.downloading;
      final ready = step == AppStep.ready;
      final canDownload = updates.available && updates.canInstall;
      void defer(bool ignore) {
        updates.defer(ignore: ignore);
        Navigator.pop(context);
      }

      return Scaffold(
        appBar: AppBar(
          title: const Text('App 更新'),
          backgroundColor: AppTokens.mint,
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: AppTokens.maxWidth),
              child: ListView(
                padding: const EdgeInsets.all(AppTokens.margin),
                children: [
                  const Text(appName, style: AppTokens.headline),
                  const SizedBox(height: 8),
                  Text(
                    app != null
                        ? '当前版本  ${app.name}（${app.code}）'
                        : updates.busy
                        ? '正在读取应用版本'
                        : '未能读取应用版本',
                    style: AppTokens.body,
                  ),
                  const SizedBox(height: AppTokens.gap),
                  const Divider(),
                  if (release != null) ...[
                    const SizedBox(height: 20),
                    Text(
                      updates.available ? '有新版本可用' : '最新正式版',
                      style: AppTokens.status,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${release.tag.version}（${release.tag.code}）',
                      style: AppTokens.rowValue,
                    ),
                    Text(
                      'Android · ARM64 · ${release.sizeLabel}',
                      style: AppTokens.caption,
                    ),
                    const SizedBox(height: 18),
                    Text(release.notes, style: AppTokens.body),
                    if (!updates.canInstall) ...[
                      const SizedBox(height: 16),
                      const Text(signerMigration, style: AppTokens.status),
                    ],
                  ],
                  const SizedBox(height: 22),
                  if (updates.result case final String result)
                    Text(result, style: AppTokens.status),
                  if (updates.message case final String text)
                    Text(text, style: AppTokens.body),
                  if (updates.busy || ready) ...[
                    Text(switch (step) {
                      AppStep.checking => '正在检查更新…',
                      AppStep.downloading =>
                        '正在下载  ${(updates.progress * 100).floor()}%',
                      AppStep.verifying => '正在核对安装包和签名…',
                      AppStep.authorizing => '正在请求系统安装授权…',
                      AppStep.waiting => '请在系统中确认安装，重新打开后将核对版本。',
                      _ => '安装包校验通过。系统会请你确认安装，可能需要允许安装未知应用。',
                    }, style: AppTokens.body),
                    if (updates.busy) ...[
                      const SizedBox(height: 12),
                      LinearProgressIndicator(
                        value: downloading ? updates.progress : null,
                      ),
                    ],
                  ],
                  const SizedBox(height: 24),
                  if (downloading)
                    TextButton(
                      onPressed: updates.cancel,
                      child: const Text('取消下载'),
                    ),
                  if (step == AppStep.waiting)
                    TextButton(
                      onPressed: updates.reconcile,
                      child: const Text('核对安装结果'),
                    ),
                  if (!updates.busy) ...[
                    if (canDownload)
                      FilledButton.icon(
                        icon: Icon(
                          ready
                              ? Icons.system_update_rounded
                              : Icons.download_rounded,
                        ),
                        onPressed: ready ? updates.install : updates.download,
                        label: Text(
                          ready
                              ? '确认安装'
                              : updates.message == null
                              ? '下载更新'
                              : '重新下载',
                        ),
                      ),
                    if (updates.available)
                      Wrap(
                        alignment: WrapAlignment.spaceEvenly,
                        children: [
                          TextButton(
                            onPressed: () => defer(false),
                            child: const Text('稍后提醒'),
                          ),
                          TextButton(
                            onPressed: () => defer(true),
                            child: const Text('忽略此版本'),
                          ),
                        ],
                      ),
                    if (!ready)
                      TextButton(
                        onPressed: () => updates.check(manual: true),
                        child: const Text('检查更新'),
                      ),
                  ],
                  const SizedBox(height: AppTokens.gap),
                  const Text(
                    '更新来自 GitHub Releases。检查时不会上传设备标识或测量记录。',
                    style: AppTokens.caption,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
