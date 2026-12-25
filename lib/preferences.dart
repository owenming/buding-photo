import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:file_picker/file_picker.dart';

import 'journal.dart';
import 'paper.dart';
import 'photo.dart';

import 'style.dart';
import 'viewer.dart';

const modes = ['手账', '沉浸', '电影', '回忆'];
const widgets = ['关闭', '每日照片', '那年今天', '成长年龄', '生日倒计时'];
Widget options(
  Journal j,
  String name,
  List<String> names, {
  VoidCallback? after,
}) => Wrap(
  spacing: 7,
  children: [
    for (final (i, label) in names.indexed)
      ChoiceChip(
        label: Text(label),
        selected: j.option(name) == i,
        onSelected: (_) {
          j.change(name, i);
          after?.call();
        },
      ),
  ],
);

Future<void> playSettings(BuildContext context, Journal j) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => ListenableBuilder(
        listenable: j,
        builder: (context, _) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 28),
          child: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('播放模式', style: pen(21)),
                options(j, 'mode', modes),
                const Text('沉浸模式轻点画面可显示控制栏。回忆模式将相邻照片拼成一页。'),
                const SizedBox(height: 15),
                Text('切换效果', style: pen(19)),
                options(j, 'effect', ['滑动', '淡入淡出', '翻页']),
                const SizedBox(height: 15),
                Text('每张停留 ${j.seconds} 秒', style: pen(19)),
                Slider(
                  min: 1,
                  max: 60,
                  divisions: 59,
                  value: j.seconds.toDouble().clamp(1, 60),
                  onChanged: (v) => j.playback(v.round(), j.shuffle),
                ),
                Text('定时停止', style: pen(19)),
                options(j, 'sleep', ['不限时', '30 分钟', '60 分钟']),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('预加载下一张高清照片'),
                  subtitle: const Text('包含移动网络，视频和实况除外'),
                  value: j.option('preload') == 1,
                  onChanged: (v) => j.change('preload', v ? 1 : 0),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('完成'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

class Extras extends StatefulWidget {
  const Extras(this.j, {super.key});
  final Journal j;

  @override
  State<Extras> createState() => _ExtrasState();
}

class _ExtrasState extends State<Extras> {
  Journal get j => widget.j;
  void message(String s) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
    }
  }

  Future<void> backup(bool restore) async {
    try {
      if (!restore) {
        final result = await FilePicker.saveFile(
          fileName: '布丁手账-${day(DateTime.now())}.json',
          bytes: utf8.encode(
            jsonEncode({'version': 4, 'fields': j.records.fields}),
          ),
          mimeType: 'application/json',
        );
        if (result != null) message('已导出手账记录，请妥善保管备份');
        return;
      }
      final file = await FilePicker.pickFile();
      if (file == null) return;
      if ((await file.length() ?? 0) > 4194304) throw const FormatException();
      final data = jsonDecode(utf8.decode(await file.readAsBytes()));
      if (data['version'] != 4 || data['fields'] is! Map) {
        throw const FormatException();
      }
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('合并备份记录？'),
          content: const Text('相同记录以备份为准，包括取消收藏和删除标记。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('合并'),
            ),
          ],
        ),
      );
      if (ok != true) return;
      j.restore(data['fields'], backup: true);

      message('已恢复记录，照片需在本机导入或连接原网盘');
    } catch (_) {
      message(restore ? '无法恢复，请选择有效的手账备份文件' : '备份未能保存');
    }
  }

  Future<void> storage() async {
    final bytes = await j.cacheUsage();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => ListenableBuilder(
        listenable: j,
        builder: (ctx, _) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '缓存 ${(bytes / 1048576).toStringAsFixed(1)} MB',
                  style: pen(22),
                ),
                const Text('超过上限后优先清理较旧的缓存，本机导入原件会保留。'),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final size in [128, 512, 1024, 2048])
                      ChoiceChip(
                        label: Text('$size MB'),
                        selected: j.option('cacheMB', 512) == size,
                        onSelected: (_) {
                          j.change('cacheMB', size);
                          j.scheduleTrim();
                        },
                      ),
                  ],
                ),
                TextButton(
                  onPressed: () async {
                    Navigator.pop(ctx);
                    await j.cacheUsage(limit: 0);
                    PaintingBinding.instance.imageCache.clear();
                    message('已清理缓存');
                  },
                  child: const Text('立即清理'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> privacy(bool enabled) async {
    if (!await verify()) {
      message('验证未通过，请先在系统设置中配置面容、指纹或设备密码');
      return;
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      await native.invokeMethod('privacy', enabled);
    }
    j.change('lock', enabled ? 1 : 0);
    if (enabled) j.change('widget', 0);
    await publish();
  }

  Future<void> publish() async {
    try {
      await j.publishWidget();
    } catch (_) {
      message('更新小组件失败，请检查安装版本和系统权限');
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.tune),
        title: const Text('播放模式与定时'),
        subtitle: Text('${modes[j.option("mode")]} · ${j.seconds} 秒'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => playSettings(context, j),
      ),
      const Divider(height: 28),
      Text('手账主题', style: pen(21)),
      options(j, 'theme', styles),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('生日当天自动切换限定主题'),
        value: j.option('birthdayTheme', 1) == 1,
        onChanged: (v) => j.change('birthdayTheme', v ? 1 : 0),
      ),
      if (!kIsWeb) ...[
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('应用锁'),
          subtitle: const Text('通过面容、指纹或设备密码验证。开启后关闭桌面展示。'),
          value: j.option('lock') == 1,
          onChanged: privacy,
        ),
        if (j.option('lock') == 0) ...[
          Text('桌面小组件', style: pen(20)),
          const Text('开启后，桌面可直接看到所选内容。请在系统小组件中添加「布丁今日」，每周打开一次手账更新。'),
          options(j, 'widget', widgets, after: publish),
        ],
        const Divider(height: 28),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.folder_copy_outlined),
          title: const Text('查找重复照片和视频'),
          onTap: () => duplicates(context, j),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.cleaning_services_outlined),
          title: const Text('缓存与自动清理'),
          onTap: storage,
        ),
        Text('备份与恢复', style: pen(20)),
        const Text('包含收藏、备注、生日、相册设置和大事件。备份文件为明文，不包含照片、视频和账号密钥。'),
        Wrap(
          spacing: 12,
          children: [
            TextButton(
              onPressed: () => backup(false),
              child: const Text('导出备份'),
            ),
            TextButton(
              onPressed: () => backup(true),
              child: const Text('恢复备份'),
            ),
          ],
        ),
      ],
    ],
  );
}

void duplicates(BuildContext context, Journal j) {
  final groups = j.duplicates;
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (ctx) => Scaffold(
        appBar: AppBar(title: Text('重复内容 · ${groups.length} 组')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text('仅比较有文件摘要的项目。完全相同的本机导入会自动跳过，网盘文件保持原样。'),
            if (groups.isEmpty)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(30),
                  child: Text('暂未发现重复项'),
                ),
              ),
            for (final group in groups)
              Card(
                child: ListTile(
                  leading: SizedBox.square(
                    dimension: 54,
                    child: JournalImage(j, group.first),
                  ),
                  title: Text('${group.length} 份 · ${group.first.label}'),
                  subtitle: Text(group.map((p) => p.folder).join('、')),
                  onTap: () => view(ctx, j, group),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
