import 'family_page.dart';
import 'drive_setup.dart';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as path;
import 'preferences.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'journal.dart';
import 'paper.dart';
import 'photo.dart';

class Settings extends StatefulWidget {
  const Settings(this.j, {super.key});
  final Journal j;
  @override
  State<Settings> createState() => _SettingsState();
}

class _SettingsState extends State<Settings> {
  Journal get j => widget.j;
  void message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  Future<void> add() async {
    final action = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, name) in [
              '照片和视频',
              'iPhone 实况照片',
              '实况文件（LIVP）',
              '配对照片和 MOV 文件',
            ].indexed)
              if (i != 1 || defaultTargetPlatform == TargetPlatform.iOS)
                ListTile(title: Text(name), onTap: () => Navigator.pop(ctx, i)),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    String name = '手机相册';
    final album = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('导入到相册'),
        content: TextFormField(
          initialValue: name,
          onChanged: (v) => name = v,
          decoration: const InputDecoration(labelText: '相册名称'),
          maxLength: 28,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, name.trim()),
            child: const Text('选择照片'),
          ),
        ],
      ),
    );
    if (album == null || !mounted) return;
    if (album.isEmpty || album.contains('/')) {
      message('请填写不含斜杠的相册名称');
      return;
    }
    try {
      if (action == 1) {
        final pair = await native.invokeListMethod<String>('live');
        if (pair == null) return;
        try {
          await j.importFiles([XFile(pair.first)], album, motion: pair.last);
        } finally {
          for (final name in pair) {
            final temp = File(name);
            if (await temp.exists()) await temp.delete();
          }
        }
      } else if (action == 2 || action == 3) {
        final choices = await FilePicker.pickFiles();
        if (choices.isEmpty) return;
        final paths = choices.map((f) => f.path).nonNulls.toList();
        if (action == 2 &&
            paths.length == 1 &&
            path.extension(paths.single).toLowerCase() == '.livp') {
          await j.importFiles([XFile(paths.single)], album);
        } else if (action == 3 &&
            paths.length == 2 &&
            paths
                    .where((p) => path.extension(p).toLowerCase() == '.mov')
                    .length ==
                1) {
          final video = paths.firstWhere(
            (p) => path.extension(p).toLowerCase() == '.mov',
          );
          final still = paths.firstWhere((p) => p != video);
          if (![
            '.heic',
            '.jpeg',
            '.jpg',
            '.png',
            '.heif',
          ].contains(path.extension(still).toLowerCase())) {
            message('请选择照片和 MOV 文件');
            return;
          }
          await j.importFiles([XFile(still)], album, motion: video);
        } else {
          message(action == 2 ? '请选择 .livp 文件' : '请选择一张照片和一个 MOV 文件');
          return;
        }
      } else {
        final files = await ImagePicker().pickMultipleMedia();
        if (files.isEmpty) return;
        await j.importFiles(files, album);
      }
      if (mounted && j.issue == null) Navigator.pop(context);
    } catch (_) {
      if (mounted) message('无法打开相册，请检查权限');
    }
  }

  Future<void> editBirthday() async {
    final today = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: j.birthday ?? today,
      firstDate: DateTime(1900),
      lastDate: today,
    );
    if (picked != null) j.setBirthday(picked);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('手账设置', style: pen(25))),
    body: Paper(
      SafeArea(
        child: ListenableBuilder(
          listenable: j,
          builder: (context, _) => ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
            children: [
              if (j.busy) const LinearProgressIndicator(),
              if (j.issue != null)
                Text(j.issue!, style: pen(16, color: cherry)),
              if (!kIsWeb)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.cloud_outlined),
                  title: Text('百度网盘', style: pen(20)),
                  subtitle: Text(
                    j.connected
                        ? '${j.directory} · ${j.photos.where((p) => p.remote).length} 项'
                        : '扫码连接，直接看网盘里的照片',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    final connected = await Navigator.push<bool>(
                      context,
                      MaterialPageRoute(builder: (_) => DriveSetup(j)),
                    );
                    if (connected == true && context.mounted) {
                      Navigator.pop(context);
                    }
                  },
                ),
              if (!kIsWeb)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.family_restroom),
                  title: Text('家庭相册', style: pen(20)),
                  subtitle: const Text('和家人一起看照片、分享视频'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => openFamily(context, j),
                ),
              if (j.demo) const Text('正在浏览示例相册。导入手机照片或连接网盘后，示例会自动隐藏。'),
              if (!kIsWeb)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.add_photo_alternate_outlined),
                  title: Text('导入照片、视频和实况', style: pen(20)),
                  subtitle: const Text('只在本机保存副本，不会上传到网盘'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: j.busy ? null : add,
                ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.cake_outlined),
                title: Text('宝宝生日', style: pen(20)),
                subtitle: Text(
                  j.birthday == null ? '设置后，成长足迹按月龄和年龄分组' : day(j.birthday!),
                ),
                onTap: editBirthday,
                trailing: j.birthday == null
                    ? const Icon(Icons.chevron_right)
                    : IconButton(
                        tooltip: '清除生日',
                        onPressed: () => j.setBirthday(null),
                        icon: const Icon(Icons.close),
                      ),
              ),
              const Text('优先使用本机照片的拍摄日期。网盘照片按拍摄信息或文件名中的日期归类。日期未知的照片仍可在相册中查看。'),
              const Divider(height: 36),
              Text('播放间隔', style: pen(20)),
              Wrap(
                spacing: 9,
                children: [
                  for (final t in [3, 5, 10, 30])
                    ChoiceChip(
                      label: Text('$t 秒'),
                      selected: j.seconds == t,
                      onSelected: (_) => j.playback(t, j.shuffle),
                    ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('随机播放', style: pen(20)),
                value: j.shuffle,
                onChanged: (v) => j.playback(j.seconds, v),
              ),
              Extras(j),
            ],
          ),
        ),
      ),
    ),
  );
}
