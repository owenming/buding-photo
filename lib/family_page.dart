import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'baidu_netdisk_client.dart';
import 'drive_setup.dart';
import 'family_access.dart';
import 'family_code.dart';
import 'family_upload.dart';
import 'journal.dart';
import 'paper.dart';
import 'photo.dart';
import 'timeline.dart';
import 'viewer.dart';

void openFamily(BuildContext context, Journal journal) {
  Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => FamilyPage(journal)),
  );
}

class FamilyPage extends StatefulWidget {
  const FamilyPage(this.journal, {super.key});
  final Journal journal;
  @override
  State<FamilyPage> createState() => _FamilyPageState();
}

class _FamilyPageState extends State<FamilyPage> {
  Journal get personal => widget.journal;
  FamilyAccess? access;
  Journal? album;
  BaiduNetdiskClient? drive;
  String? error, selected, progress;
  double? fraction;
  bool busy = false;
  bool uploading = false;
  final nickname = TextEditingController();
  final product = TextEditingController(text: '无敌布丁');

  @override
  void initState() {
    super.initState();
    run(() async {
      final saved = await Journal.vault.read(key: FamilyAccess.storageKey);
      if (saved == null || !mounted) return;
      try {
        access = FamilyAccess.read(saved);
      } on FormatException {
        await Journal.vault.delete(key: FamilyAccess.storageKey);
        throw const DriveError('家庭授权已失效，请重新加入家庭');
      }
      await load();
    });
  }

  @override
  void dispose() {
    nickname.dispose();
    product.dispose();
    album?.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } on DriveError catch (e) {
      error = e.message;
    } on FormatException {
      error = '二维码不匹配或已过期，请两部手机重新配对';
    } catch (_) {
      error = '操作未完成，请检查网络、相册权限或重新配对';
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          uploading = false;
          fraction = null;
          progress = null;
        });
      }
    }
  }

  Future<void> load({FamilyAccess? first}) async {
    final config = first ?? access!;
    if (config.grant == null && personal.managed) await personal.familyGrant();
    if (config.grant != null &&
        config.grant!.expires <= DateTime.now().millisecondsSinceEpoch) {
      throw const DriveError('家庭授权已到期，请退出后重新加入');
    }
    final client = personal.familyClient(config);
    try {
      setState(() => progress = '正在连接家庭相册…');
      if (first?.owner == true) await client.createFamily();
      final photos = <Photo>[];
      await for (final batch in client.pages(config.root)) {
        if (!mounted) return;
        photos.addAll(batch);
        setState(() => progress = '已找到 ${photos.length} 项');
      }
      if (!mounted) return;
      if (first != null) {
        await Journal.vault.write(
          key: FamilyAccess.storageKey,
          value: jsonEncode(config),
        );
      }
      if (!mounted) return;
      album?.dispose();
      access = config;
      drive = client;
      album = Journal.family(personal, client)
        ..photos = photos
        ..photos.sort(newest);
      if (!photos.any((p) => p.album == selected)) selected = null;
    } finally {
      if (drive != client) client.close();
    }
  }

  Future<bool> confirm(String title, String text, String label) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(child: Text(text)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(label),
            ),
          ],
        ),
      ) ??
      false;

  String get name {
    final text = nickname.text.trim();
    if (!validFamilyName(text)) {
      throw const DriveError('请先填写称呼，可用 1 到 12 个汉字、字母、数字、横线或下划线');
    }
    return text;
  }

  Future<void> create() async {
    final user = name;
    final app = product.text.trim();
    if (!validFamilyName(app, max: 50)) {
      throw const DriveError('请核对百度开放平台上的应用名称');
    }
    final separate = !personal.connected || personal.option('expires') == 0;
    if (await confirm(
      '创建家庭相册？',
      '保存位置为百度网盘「我的应用数据 / $app / 布丁家庭相册」。已有的照片和视频也会对受邀家人可见。'
          '${separate ? '请扫描 Mac 上的个人网盘授权码，这次授权仅用于家庭入口。' : ''}',
      separate ? '扫码创建' : '创建或打开',
    )) {
      if (!mounted) return;
      final grant = separate ? await scanDriveGrant(context) : null;
      if (separate && grant == null) return;
      if (mounted) {
        await load(
          first: FamilyAccess(app, user, grant: grant, direct: separate),
        );
      }
    }
  }

  Future<String?> scan(bool invite) => Navigator.push<String>(
    context,
    MaterialPageRoute(builder: (_) => FamilyScanner(invite)),
  );

  Future<void> join() async {
    final user = name;
    final pair = await FamilyPair.start();
    if (!mounted) return;
    final next = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('出示加入码'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('请创建相册的家人点「邀请家人」，扫描下面的码。'),
              const SizedBox(height: 12),
              SizedBox(width: 320, child: FamilyCode(pair.request)),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('下一步，扫邀请码'),
          ),
        ],
      ),
    );
    if (!mounted || next != true) return;
    final raw = await scan(false);
    if (!mounted || raw == null) return;
    FamilyAccess config;
    try {
      config = await pair.accept(raw, user);
    } catch (_) {
      throw const FormatException();
    }
    if (!mounted) return;
    if (await confirm(
      '以「$user」加入？',
      '分享的照片将存入对方的百度网盘「${config.app} / 布丁家庭相册」。只上传你主动选择的内容。',
      '加入家庭',
    )) {
      if (mounted) await load(first: config);
    }
  }

  Future<void> invite() async {
    final grant = access!.grant ?? await personal.familyGrant();
    if (!mounted ||
        !await confirm(
          '只邀请信任的家人',
          '家人的 APP 只能浏览和上传家庭相册里的照片、视频。\n\n配对会把你的百度访问令牌加密传到对方手机。令牌本身可能访问其他目录，无法单独撤销某一台手机。建议使用家庭专用网盘账号。\n\n请家人在「家庭相册」中填写称呼，点「加入家庭」。',
          '扫描家人的加入码',
        )) {
      return;
    }
    if (!mounted) return;
    final raw = await scan(true);
    if (raw == null || !mounted) return;
    final answer = await FamilyPair.reply(raw, access!, grant);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => _InviteDialog(answer),
    );
  }

  Future<void> leave() async {
    if (!await confirm(
      '退出家庭相册？',
      '清除本机的家庭连接，保留网盘文件、个人网盘连接和已下载的缓存。其他手机仍可访问，若要停用请在百度撤销应用授权。',
      '退出',
    )) {
      return;
    }
    await Journal.vault.delete(key: FamilyAccess.storageKey);
    if (!mounted) return;
    album?.dispose();
    album = null;
    access = null;
    drive = null;
    selected = null;
    nickname.clear();
  }

  Future<void> share() async {
    final files = await ImagePicker().pickMultipleMedia();
    if (!mounted || files.isEmpty) return;
    final config = access!;
    if (!await confirm(
      '分享 ${files.length} 项？',
      '将上传至「布丁家庭相册 / ${config.name}上传」，所有家人都能查看和保存。文件可能包含拍摄位置等信息。',
      '分享至家庭相册',
    )) {
      return;
    }
    if (!mounted) return;
    setState(() {
      uploading = true;
      progress = '准备上传…';
    });
    final client = drive!;
    await client.prepareFolder();
    int uploaded = 0, duplicates = 0, failures = 0;
    String? lastError;
    for (final (i, file) in files.indexed) {
      if (!mounted) return;
      void report(double value) {
        if (mounted) {
          setState(() {
            progress = '正在分享 ${i + 1} / ${files.length}';
            fraction = (i + value) / files.length;
          });
        }
      }

      report(0);
      try {
        if (await client.shareFile(File(file.path), file.name, report)) {
          uploaded++;
        } else {
          duplicates++;
        }
      } catch (e) {
        failures++;
        lastError = e is DriveError ? e.message : '请检查网络后重试';
      }
    }
    if (!mounted) return;
    setState(() {
      selected = null;
      fraction = null;
      progress = '正在更新家庭相册…';
      if (failures > 0) error = '$failures 项未上传。$lastError';
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('已分享 $uploaded 项，重复 $duplicates 项，失败 $failures 项'),
      ),
    );
    await load();
  }

  Widget setup() => ListView(
    padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
    children: [
      Center(child: pudding(88)),
      const SizedBox(height: 12),
      Text('一起记录布丁的成长', textAlign: TextAlign.center, style: pen(24)),
      const SizedBox(height: 8),
      const Text(
        '家人都能查看和上传。只分享你选中的照片和视频，其他内容留在手机里。',
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 24),
      TextField(
        controller: nickname,
        enabled: !busy,
        maxLength: 12,
        decoration: const InputDecoration(
          labelText: '家人怎么称呼你？',
          hintText: '例如 妈妈、爸爸、奶奶',
          border: OutlineInputBorder(),
        ),
      ),
      FilledButton.icon(
        onPressed: busy ? null : () => run(join),
        icon: const Icon(Icons.qr_code_2),
        label: const Text('加入家庭'),
      ),
      const SizedBox(height: 8),
      const Text('已有家人创建相册？出示加入码后，再扫对方的邀请码，无需登录个人网盘。'),
      const Divider(height: 40),
      Text('第一次使用', style: pen(20)),
      const SizedBox(height: 8),
      Text(
        personal.connected && personal.option('expires') > 0
            ? '家庭照片保存在已连接的百度网盘。请核对百度开放平台登记的应用名称。'
            : '创建人扫码连接百度网盘。请填写百度开放平台登记的应用名称。',
      ),
      const SizedBox(height: 12),
      TextField(
        controller: product,
        enabled: !busy,
        decoration: const InputDecoration(
          labelText: '百度应用名称',
          border: OutlineInputBorder(),
        ),
      ),
      const SizedBox(height: 10),
      OutlinedButton.icon(
        onPressed: busy ? null : () => run(create),
        icon: const Icon(Icons.create_new_folder_outlined),
        label: const Text('创建家庭相册'),
      ),
    ],
  );

  Future<void> reconnect() async {
    final current = access!;
    final grant = await scanDriveGrant(context);
    if (grant == null || !mounted) return;
    await load(
      first: FamilyAccess(
        current.app,
        current.name,
        grant: grant,
        direct: true,
      ),
    );
  }

  Widget gallery(FamilyAccess config) {
    final journal = album;
    final all = journal?.photos ?? <Photo>[];
    final folders = all.map((p) => p.album).toSet().toList()..sort();
    final shown = selected == null
        ? all
        : all.where((p) => p.album == selected).toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${config.name} · 共 ${all.length} 项',
                  style: pen(19),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (config.owner && journal != null)
                TextButton.icon(
                  onPressed: busy ? null : () => run(invite),
                  icon: const Icon(Icons.person_add_alt),
                  label: const Text('邀请家人'),
                ),
              if (shown.isNotEmpty && journal != null)
                IconButton(
                  tooltip: '播放家庭相册',
                  onPressed: busy
                      ? null
                      : () => view(context, journal, shown, play: true),
                  icon: const Icon(Icons.slideshow),
                ),
            ],
          ),
        ),
        if (folders.isNotEmpty)
          SizedBox(
            height: 50,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final folder in <String?>[null, ...folders])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      showCheckmark: false,
                      label: Text(folder ?? '全部'),
                      selected: selected == folder,
                      onSelected: (_) => setState(() => selected = folder),
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => run(load),
            child: shown.isNotEmpty && journal != null
                ? AbsorbPointer(
                    absorbing: busy,
                    child: Timeline(
                      journal,
                      shown,
                      key: ValueKey((journal, selected)),
                    ),
                  )
                : ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(24),
                    children: [
                      Center(child: pudding(92)),
                      const SizedBox(height: 16),
                      Text(
                        journal == null ? '等待连接家庭相册' : '分享第一张照片吧',
                        textAlign: TextAlign.center,
                        style: pen(22),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '百度网盘 · 我的应用数据\n${config.app} / 布丁家庭相册',
                        textAlign: TextAlign.center,
                      ),
                      if (!busy && journal == null && config.owner)
                        OutlinedButton(
                          onPressed: () => run(reconnect),
                          child: const Text('更新个人网盘授权'),
                        ),
                      if (!busy && journal == null)
                        TextButton(
                          onPressed: () => run(leave),
                          child: const Text('退出并重新设置'),
                        ),
                    ],
                  ),
          ),
        ),
        if (journal != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: busy ? null : () => run(share),
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: const Text('分享照片和视频'),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !uploading,
    child: Scaffold(
      appBar: AppBar(
        title: Text('家庭相册', style: pen(24)),
        actions: [
          if (access != null) ...[
            IconButton(
              tooltip: '刷新',
              icon: const Icon(Icons.refresh),
              onPressed: busy ? null : () => run(load),
            ),
            PopupMenuButton<int>(
              enabled: !busy,
              onSelected: (_) => run(leave),
              itemBuilder: (_) => [
                const PopupMenuItem(value: 1, child: Text('退出家庭相册')),
              ],
            ),
          ],
        ],
      ),
      body: Paper(
        SafeArea(
          child: Column(
            children: [
              if (progress != null) LinearProgressIndicator(value: fraction),
              if (progress != null) Text(progress!),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(error!, style: pen(16, color: cherry)),
                ),
              Expanded(child: access == null ? setup() : gallery(access!)),
            ],
          ),
        ),
      ),
    ),
  );
}

class _InviteDialog extends StatefulWidget {
  const _InviteDialog(this.answer);
  final String answer;
  @override
  State<_InviteDialog> createState() => _InviteDialogState();
}

class _InviteDialogState extends State<_InviteDialog> {
  late final Timer timer;
  @override
  void initState() {
    super.initState();
    timer = Timer(const Duration(minutes: 5), () {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context);
      }
    });
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('家庭邀请码'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(width: 340, child: FamilyCode(widget.answer)),
          const SizedBox(height: 12),
          const Text('请家人点「下一步，扫邀请码」。只适用于刚才那部手机，5 分钟内有效。'),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('完成'),
      ),
    ],
  );
}
