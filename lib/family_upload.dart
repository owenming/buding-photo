import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as path;
import 'baidu_netdisk_client.dart';
import 'photo.dart';

const _blockSize = 4 * 1024 * 1024;

extension FamilyUpload on BaiduNetdiskClient {
  Future<Map> _post(
    String method,
    Map<String, String> fields, {
    bool allowExisting = false,
  }) async {
    final uri = Uri.https('pan.baidu.com', '/rest/2.0/xpan/file', {
      'method': method,
      'access_token': token,
    });
    final request = http.Request('POST', uri)
      ..followRedirects = false
      ..bodyFields = fields;
    return _send(request, allowExisting: allowExisting);
  }

  Future<Map> _send(
    http.BaseRequest request, {
    bool allowExisting = false,
  }) async {
    final res = await client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 90));
    final result = jsonDecode(utf8.decode(res.bodyBytes)) as Map;
    final code = result['errno'] ?? result['error_code'] ?? 0;
    if (res.statusCode == 401 || [110, 111, -6, 31045].contains(code)) {
      throw const DriveError('百度授权已失效，请更新授权后重新配对');
    }
    if (code == -10) throw const DriveError('网盘剩余空间不足');
    if (res.statusCode != 200 ||
        (code != 0 && !(allowExisting && code == -8))) {
      throw DriveError('网盘写入失败（$code），请核对百度应用名称和上传权限');
    }
    return result;
  }

  Future<void> _mkdir(String folder) async {
    final result = await _post('create', {
      'path': folder,
      'isdir': '1',
      'size': '0',
      'rtype': '0',
      'block_list': '[]',
    }, allowExisting: true);
    if (result['errno'] != -8 && result['path'] != folder) {
      throw const DriveError('无法创建家庭相册，请核对应用名称');
    }
  }

  Future<void> createFamily() async {
    if (family?.owner != true) throw const DriveError('请先连接个人网盘');
    await _mkdir(family!.root);
  }

  Future<void> prepareFolder() => _mkdir(family!.folder);

  // Two passes bound memory to one 4 MiB slice even for large videos. Baidu
  // requests MD5s first, then only the missing slices, in its specified order.
  Future<bool> shareFile(
    File file,
    String name,
    void Function(double) progress,
  ) async {
    final folder = family!.folder;
    final ext = path.extension(name).toLowerCase();
    if (!const {
      '.jpg',
      '.jpeg',
      '.png',
      '.heic',
      '.heif',
      '.gif',
      '.webp',
      '.mp4',
      '.mov',
      '.m4v',
      '.webm',
      '.3gp',
      '.mkv',
    }.contains(ext)) {
      throw const DriveError('不支持这种文件格式');
    }
    final size = await file.length();
    if (size < 1 || size > 1024 * _blockSize) {
      throw const DriveError('文件为空或大于 4 GB');
    }
    final date = await photoDate(file, name);
    final input = await file.open();
    try {
      final hashes = <String>[];
      for (int offset = 0; offset < size; offset += _blockSize) {
        final bytes = await input.read(_blockSize);
        if (bytes.length != (size - offset).clamp(0, _blockSize)) {
          throw const DriveError('读取文件失败');
        }
        hashes.add(md5.convert(bytes).toString());
        progress(.25 * (offset + bytes.length) / size);
      }
      final id = sha256.convert(ascii.encode(hashes.join())).toString();
      final prefix = date == null ? 'BD' : day(date);
      final target = '$folder/${prefix}_$id$ext';
      final fields = {
        'path': target,
        'size': '$size',
        'isdir': '0',
        'rtype': '0',
        'block_list': jsonEncode(hashes),
      };
      final pre = await _post('precreate', {
        ...fields,
        'autoinit': '1',
      }, allowExisting: true);
      if (pre['errno'] == -8) return false;
      if (pre['return_type'] == 2) return true;
      final upload = pre['uploadid'];
      if (upload is! String || upload.isEmpty || pre['block_list'] is! List) {
        throw const DriveError('未能准备上传，请核对百度应用名称和权限');
      }
      final parts = List<int>.from(pre['block_list']);
      for (final (i, index) in parts.indexed) {
        if (index < 0 || index >= hashes.length) {
          throw const DriveError('分片序号无效');
        }
        await input.setPosition(index * _blockSize);
        final bytes = await input.read(_blockSize);
        if (md5.convert(bytes).toString() != hashes[index]) {
          throw const DriveError('文件已变动，请重新选择');
        }
        final uri = Uri.https('d.pcs.baidu.com', '/rest/2.0/pcs/superfile2', {
          'method': 'upload',
          'access_token': token,
          'type': 'tmpfile',
          'path': target,
          'uploadid': upload,
          'partseq': '$index',
        });
        final request = http.MultipartRequest('POST', uri)
          ..followRedirects = false
          ..files.add(
            http.MultipartFile.fromBytes('file', bytes, filename: 'part'),
          );
        final result = await _send(request);
        if (result['md5'] != hashes[index]) {
          throw const DriveError('上传校验失败，请重新选择');
        }
        progress(.25 + .7 * (i + 1) / parts.length);
      }
      final result = await _post('create', {
        ...fields,
        'uploadid': upload,
      }, allowExisting: true);
      if (result['errno'] == -8) return false;
      if (result['fs_id'] == null || result['path'] != target) {
        throw const DriveError('上传结果未确认，请刷新查看');
      }
      progress(1);
      return true;
    } finally {
      await input.close();
    }
  }
}
