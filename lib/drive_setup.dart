import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'journal.dart';
import 'paper.dart';
import 'photo.dart';
import 'records.dart';
import 'baidu_netdisk_client.dart';

Future<DriveGrant?> scanDriveGrant(BuildContext context) =>
    Navigator.push<DriveGrant>(
      context,
      MaterialPageRoute(builder: (_) => const _Scan()),
    );

class DriveSetup extends StatefulWidget {
  const DriveSetup(this.j, {this.startScan = false, super.key});
  final bool startScan;
  final Journal j;
  @override
  State<DriveSetup> createState() => _DriveSetupState();
}

class _DriveSetupState extends State<DriveSetup> {
  Journal get j => widget.j;
  late final folder = TextEditingController(text: j.directory);
  final token = TextEditingController();
  bool checking = false;
  String? status;

  @override
  void initState() {
    super.initState();
    if (widget.startScan) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) scan();
      });
    }
  }

  @override
  void dispose() {
    token.dispose();
    folder.dispose();
    super.dispose();
  }

  String? path() {
    final value = folder.text.trim().replaceAll(RegExp('/+'), '/');
    if (!value.startsWith('/')) {
      setState(() => status = '请填写以 / 开头的网盘目录');
      return null;
    }
    return value.length > 1 && value.endsWith('/')
        ? value.substring(0, value.length - 1)
        : value;
  }

  Future<void> scan() async {
    if (path() == null) return;
    final grant = await scanDriveGrant(context);
    if (!mounted || grant == null) return;
    await connect(grant: grant);
  }

  Future<void> connect({DriveGrant? grant}) async {
    final dir = path();
    if (dir == null || checking || j.busy) return;
    final key = grant?.token ?? token.text.trim();
    if (key.isEmpty && !j.connected) {
      setState(() => status = '请先扫码或填入访问令牌');
      return;
    }
    if (key.contains(RegExp(r'\s')) || key.startsWith('{')) {
      setState(() => status = '请只填写 access_token');
      return;
    }
    setState(() {
      checking = true;
      status = null;
    });
    try {
      List<Photo>? first;
      if (key.isNotEmpty) {
        final client = BaiduNetdiskClient(key);
        try {
          first = await client
              .pages(dir)
              .firstWhere((page) => page.isNotEmpty, orElse: () => []);
          if (first.isEmpty) {
            throw const DriveError('该目录没有可显示的照片或视频，请核对目录');
          }
        } finally {
          client.close();
        }
      }
      if (!mounted) return;
      token.clear();
      await j.configure(
        dir,
        key.isEmpty ? null : key,
        expires: grant?.expires,
        initial: first,
      );
      if (mounted && j.issue == null) Navigator.pop(context, true);
    } on DriveError catch (e) {
      status = e.message;
    } catch (_) {
      status = '连接百度网盘失败，请检查网络或重新扫码';
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('百度网盘')),
    body: Paper(
      SafeArea(
        child: ListenableBuilder(
          listenable: j,
          builder: (context, _) {
            final wait = checking || j.busy;
            final expires = j.option('expires');
            return ListView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              children: [
                Row(
                  children: [
                    pudding(55),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        j.connected ? '已连接百度网盘' : '此设备尚未连接百度网盘',
                        style: pen(21),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  j.connected
                      ? '已读取 ${j.photos.where((p) => p.remote).length} 个网盘项目。打开手账或下拉即可更新。'
                      : '手机直接读取网盘照片、视频和实况，收藏与备注保存在本机。',
                ),
                if (j.connected && expires > 0)
                  Text(
                    j.managed
                        ? '授权由网盘助手续期'
                        : '授权至 ${day(DateTime.fromMillisecondsSinceEpoch(expires))}，到期后请重新扫码。',
                  ),
                const SizedBox(height: 19),
                TextField(
                  controller: folder,
                  enabled: !wait,
                  decoration: const InputDecoration(
                    labelText: '照片和视频目录（包含子目录）',
                    prefixIcon: Icon(Icons.folder_outlined),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 14),
                if (status != null || j.issue != null)
                  Text(status ?? j.issue!, style: pen(16, color: cherry)),
                if (wait) ...[
                  const LinearProgressIndicator(),
                  Text(
                    j.progress > 0 ? '已找到 ${j.progress} 项' : '正在读取百度网盘的照片和视频…',
                  ),
                ],
                if (j.connected)
                  FilledButton.icon(
                    onPressed: wait ? null : () => connect(),
                    icon: const Icon(Icons.refresh),
                    label: const Text('更新网盘照片'),
                  ),
                const SizedBox(height: 8),
                FilledButton.tonalIcon(
                  onPressed: wait ? null : scan,
                  icon: const Icon(Icons.qr_code_scanner),
                  label: Text(j.connected ? '重新扫码授权' : '扫码连接百度网盘'),
                ),
                const SizedBox(height: 8),
                const Text(
                  '在 Mac 上打开「网盘扫码」，点「显示网盘授权码」。已在电脑上登录百度的设备也需要首次扫码。请勿分享授权码。',
                ),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text('手动填写访问令牌'),
                  children: [
                    TextField(
                      controller: token,
                      enabled: !wait,
                      obscureText: true,
                      enableSuggestions: false,
                      autocorrect: false,
                      decoration: const InputDecoration(
                        labelText: 'access_token',
                      ),
                    ),
                    TextButton(
                      onPressed: wait ? null : () => connect(),
                      child: const Text('验证并连接'),
                    ),
                  ],
                ),
                if (j.connected) ...[
                  TextButton(
                    onPressed: wait ? null : () => j.refresh(full: true),
                    child: const Text('重新扫描全部目录'),
                  ),
                  TextButton(
                    onPressed: wait
                        ? null
                        : () async {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (c) => AlertDialog(
                                title: const Text('断开百度网盘？'),
                                content: const Text(
                                  '仅清除本机连接和网盘索引，网盘原件、收藏和手账记录都会保留。',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(c),
                                    child: const Text('取消'),
                                  ),
                                  TextButton(
                                    onPressed: () => Navigator.pop(c, true),
                                    child: const Text('断开'),
                                  ),
                                ],
                              ),
                            );
                            if (ok == true) {
                              await j.configure(
                                j.directory,
                                null,
                                disconnect: true,
                              );
                            }
                          },
                    child: const Text('断开网盘'),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    ),
  );
}

class _Scan extends StatefulWidget {
  const _Scan();
  @override
  State<_Scan> createState() => _ScanState();
}

class _ScanState extends State<_Scan> {
  bool done = false;
  String tip = '请扫描 Mac「网盘扫码」页面上的授权码';
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('扫描网盘授权码')),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: MobileScanner(
              errorBuilder: (_, _) =>
                  const Center(child: Text('无法打开相机，请检查相机权限或使用手动授权。')),
              onDetect: (capture) {
                if (!mounted || done) return;
                final raw = capture.barcodes.firstOrNull?.rawValue;
                if (raw == null) return;
                try {
                  final grant = DriveGrant.from(jsonDecode(raw));
                  done = true;
                  Navigator.pop(context, grant);
                } on FormatException {
                  setState(() => tip = '授权码无效或过期，请重新生成');
                }
              },
            ),
          ),
          Padding(padding: const EdgeInsets.all(24), child: Text(tip)),
        ],
      ),
    ),
  );
}
