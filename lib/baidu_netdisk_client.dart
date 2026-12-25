import 'dart:convert';

import 'package:http/http.dart' as http;
import 'photo.dart';
import 'family_access.dart';

class DriveError implements Exception {
  const DriveError(this.message);
  final String message;
}

class BaiduNetdiskClient {
  BaiduNetdiskClient(this.token, {http.Client? client})
    : family = null,
      client = client ?? http.Client();
  BaiduNetdiskClient.family(
    this.token,
    FamilyAccess access, {
    http.Client? client,
  }) : family = access,
       client = client ?? http.Client();
  final FamilyAccess? family;
  final http.Client client;
  final _listed = <String, String>{};

  bool _familyFolder(String path) {
    final root = family!.root;
    if (path == root) return true;
    if (!path.startsWith('$root/') || !path.endsWith('上传')) return false;
    return validFamilyName(path.substring(root.length + 1, path.length - 2));
  }

  String _fileId(Photo p) {
    final prefix = family?.prefix ?? 'drive-';
    if (!p.id.startsWith(prefix) ||
        !RegExp(r'^[1-9]\d*$').hasMatch(p.id.substring(prefix.length)) ||
        (family != null && !_listed.containsKey(p.id))) {
      throw const DriveError('无效的照片');
    }
    return p.id.substring(prefix.length);
  }

  void _checkMeta(Photo p, List<dynamic> list) {
    if (family == null) return;
    if (list.length != 1 ||
        list.single['path'] != _listed[p.id] ||
        list.single['fs_id'].toString() != _fileId(p)) {
      throw const DriveError('照片已移出家庭相册，请刷新');
    }
  }

  String token;

  Future<List<dynamic>> _list(String api, Map<String, String> args) async {
    final uri = Uri.https('pan.baidu.com', '/rest/2.0/xpan/$api', {
      'access_token': token,
      ...args,
    });
    final res = await client.get(uri).timeout(const Duration(seconds: 20));
    final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map;
    final code = data['errno'] ?? data['error_code'];
    if (res.statusCode == 401 || [110, 111, -6, 31045].contains(code)) {
      throw const DriveError('百度授权已失效，请在设置中更新授权');
    }
    if (code == -9) throw const DriveError('找不到这个目录，请在设置中核对路径');
    if (res.statusCode != 200 ||
        (code != null && code != 0) ||
        data['list'] is! List) {
      throw const DriveError('网盘读取失败，请检查授权和网络');
    }
    return data['list'];
  }

  Stream<List<Photo>> pages(
    String root, {
    Map<String, int>? previous,
    Map<String, int>? revisions,
    List<Photo> known = const [],
  }) async* {
    if (family != null &&
        (root != family!.root || previous != null || known.isNotEmpty)) {
      throw const DriveError('只能浏览家庭相册');
    }
    // Revisit all directory headers. Reuse leaf files only with an unchanged
    // nonzero revision; descendants may change without a parent mtime bump.
    final folders = [root];
    final cached = groupBy(known, (p) => p.folder);
    final children = <String, List<String>>{};
    for (final path in previous?.keys ?? const <String>[]) {
      final cut = path.lastIndexOf('/');
      if (cut >= 0) {
        (children[cut == 0 ? '/' : path.substring(0, cut)] ??= []).add(path);
      }
    }
    final visited = <String>{};
    final ids = <String>{};
    const size = 500;
    while (folders.isNotEmpty) {
      final folder = folders.removeLast();
      if (!visited.add(folder)) continue;
      if (folder != root &&
          revisions?[folder] != null &&
          revisions![folder]! > 0 &&
          revisions[folder] == previous?[folder] &&
          (children[folder] ?? []).isEmpty) {
        final reused = (cached[folder] ?? [])
            .where((p) => ids.add(p.id.substring(6)))
            .toList();
        if (reused.isNotEmpty) yield reused;
        continue;
      }
      final starts = <String>{};
      for (int start = 0; ; start += size) {
        final list = await _list('file', {
          'method': 'list',
          'dir': folder,
          'start': '$start',
          'limit': '$size',
          'web': '1',
        });
        if (list.isEmpty) break;
        if (!starts.add(list.first['path'].toString())) {
          throw const DriveError('列表未完整返回，请稍后重试');
        }
        final batch = <Photo>[];
        for (final item in list) {
          final path = item['path'] as String? ?? '';
          if (family != null) {
            if (!path.startsWith('$folder/')) continue;
            final leaf = path.substring(folder.length + 1);
            if (leaf.isEmpty ||
                leaf.contains('/') ||
                leaf.contains('\\') ||
                leaf == '.' ||
                leaf == '..' ||
                leaf != item['server_filename']) {
              continue;
            }
            if (item['isdir'] == 1 && !_familyFolder(path)) continue;
          }
          if (item['isdir'] == 1) {
            if (path.isNotEmpty) {
              folders.add(path);
              revisions?[path] = int.tryParse('${item['server_mtime']}') ?? 0;
            }
            continue;
          }
          final name =
              item['server_filename'] as String? ?? path.split('/').last;
          if (!RegExp(
            r'\.(jpe?g|png|gif|webp|heic|heif|livp|mp4|mov|m4v|webm|3gp|mkv)$',
            caseSensitive: false,
          ).hasMatch(name)) {
            continue;
          }
          final id = item['fs_id']?.toString();
          if (id == null ||
              !RegExp(r'^[1-9]\d*$').hasMatch(id) ||
              !ids.add(id)) {
            continue;
          }
          final thumbs = item['thumbs'];
          final rev = int.tryParse('${item['server_mtime']}') ?? 0;
          final taken = int.tryParse('${item['shoot_time']}') ?? 0;
          final date = taken > 0
              ? DateTime.fromMillisecondsSinceEpoch(taken * 1000)
              : filenameDate(name);
          final key = "${family?.prefix ?? 'drive-'}$id";
          if (family != null) _listed[key] = path;
          batch.add(
            Photo(
              key,
              folder == '/' ? '根目录' : folder,
              date,
              revision: rev,
              ext: name.split('.').last.toLowerCase(),
              digest: (item['md5'] ?? '').toString().toLowerCase(),
              thumb: thumbs is Map
                  ? thumbs['url3'] ?? thumbs['url2'] ?? thumbs['url1'] ?? ''
                  : '',
            ),
          );
        }
        if (batch.isNotEmpty) yield batch;
        if (list.length < size) break;
      }
    }
  }

  Future<String> thumbnail(Photo p) async {
    final list = await _list('multimedia', {
      'method': 'filemetas',
      'fsids': '[${_fileId(p)}]',
      'thumb': '1',
    });
    _checkMeta(p, list);
    if (list.isEmpty) return '';
    final thumbs = list.first['thumbs'];
    return thumbs is Map
        ? thumbs['url3'] ?? thumbs['url2'] ?? thumbs['url1'] ?? ''
        : '';
  }

  Future<Uri> original(Photo p) async {
    final id = _fileId(p);
    final list = await _list('multimedia', {
      'method': 'filemetas',
      'fsids': '[$id]',
      'dlink': '1',
      'thumb': '0',
      'extra': '0',
    });
    _checkMeta(p, list);
    if (list.isEmpty || list.first['dlink'] == null) {
      throw const DriveError('原图暂时不可用');
    }
    final link = Uri.parse(list.first['dlink']);
    if (link.scheme != 'https' || !link.host.endsWith('.baidu.com')) {
      throw const DriveError('无效的原图链接');
    }
    return link.replace(
      queryParameters: {...link.queryParameters, 'access_token': token},
    );
  }

  void close() => client.close();
}
