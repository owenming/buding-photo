import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'baidu_netdisk_client.dart';
import 'photo.dart';
import 'family_access.dart';
import 'records.dart';
import 'package:path/path.dart' as path;
import 'package:flutter/services.dart';
import 'package:archive/archive.dart';
import 'package:http/http.dart' as http;
import 'dart:ui' as ui;

part 'library.dart';
part 'companion.dart';

class Journal extends ChangeNotifier {
  Journal(this.prefs, {BaiduNetdiskClient Function(String)? driveFactory})
    : _createDrive = driveFactory ?? BaiduNetdiskClient.new;
  final BaiduNetdiskClient Function(String) _createDrive;
  int get driveCount => _cloud.length;
  void changed() => notifyListeners();
  int _widgetGeneration = 0;
  final SharedPreferences prefs;
  static const vault = FlutterSecureStorage();
  static const credential = 'journal.access';
  late final records = _sharedRecords ?? Records(prefs);
  // Family mode uses the viewer and disk cache, but never reads or updates
  // the personal drive index, its OAuth slot, or the imported library.
  Journal.family(Journal personal, BaiduNetdiskClient scoped)
    : prefs = personal.prefs,
      _createDrive = personal._createDrive {
    if (scoped.family == null) throw ArgumentError('需要家庭相册');
    _drive = scoped;
    _cache = personal._cache;
    directory = scoped.family!.root;
    _sharedRecords = personal.records;
    photos = [];
  }
  Records? _sharedRecords;
  bool get familyMode => _drive?.family != null;
  Future<DriveGrant> familyGrant() async {
    if (!connected || familyMode) throw const DriveError('请先连接个人网盘');
    if (managed &&
        option('expires') <= DateTime.now().millisecondsSinceEpoch + 300000) {
      await renew();
    }
    final expires = option('expires');
    if (expires <= DateTime.now().millisecondsSinceEpoch) {
      throw const DriveError('请在百度网盘设置中重新扫码授权后再邀请');
    }
    return DriveGrant.from({
      'type': 'buding-drive-v1',
      'access_token': _drive!.token,
      'expires_at': expires,
    });
  }

  BaiduNetdiskClient familyClient(FamilyAccess access) {
    if (familyMode || (access.grant == null && !connected)) {
      throw const DriveError('请先连接个人网盘');
    }
    return BaiduNetdiskClient.family(
      access.grant?.token ?? _drive!.token,
      access,
    );
  }

  Set<String> get hearts => {
    for (final key in records.fields.keys)
      if (key.startsWith('favorite:') && records[key] == '1') key.substring(9),
  };
  Bridge? bridge;
  Timer? _cacheSweep, _widgetRefresh;

  int progress = 0;
  Future<void>? _renewing;
  int _generation = 0;
  String? _bridgeToken;
  bool get managed => _bridgeToken != null;
  DateTime? get born => birthday ?? (demo ? DateTime(2023, 10, 2) : null);
  int option(String key, [int fallback = 0]) => prefs.getInt(key) ?? fallback;
  void change(String key, int value) {
    prefs.setInt(key, value);
    notifyListeners();
  }

  void record(String key, String? value) {
    records.put(key, value);
    notifyListeners();
    queueWidget();
  }

  void restore(Map<String, dynamic> data, {bool backup = false}) {
    records.merge(data, restore: backup);
    records.persist();
    birthday = DateTime.tryParse(records['birthday'] ?? '');
    notifyListeners();
    queueWidget();
  }

  List<String> folders(Iterable<String> names) {
    final seen = names.toSet();
    final list = {...records.order.where(seen.contains), ...seen};
    return [
      for (final pinned in [true, false])
        for (final f in list)
          if ((records['pin:$f'] == '1') == pinned) f,
    ];
  }

  late String directory = prefs.getString('directory') ?? '/我的资源/宝宝照片';
  late int seconds = prefs.getInt('interval') ?? 5;
  late bool shuffle = prefs.getBool('shuffle') ?? false;
  late DateTime? birthday = DateTime.tryParse(records['birthday'] ?? '');
  List<Photo> _local = [], _cloud = [];
  List<Photo> photos = kIsWeb ? samples : [];
  bool busy = false;
  String? issue;
  String? _root, _cache;
  BaiduNetdiskClient? _drive;
  bool get connected => _drive != null;
  bool get demo => identical(photos, samples);
  List<Photo> get liked =>
      photos.where((p) => records['favorite:${p.id}'] == '1').toList();
  Map<String, List<Photo>> get tracks => milestones(photos, born);

  void _merge() {
    photos = [..._local, ..._cloud]..sort(newest);
    notifyListeners();
    queueWidget();
  }

  Future<void> init() async {
    if (kIsWeb) return;
    photos = [];
    busy = true;
    try {
      _root = (await getApplicationSupportDirectory()).path;
      _cache = (await getTemporaryDirectory()).path;
      _local = _read('imports');
      if (_local.any((p) => p.digest.isEmpty)) unawaited(_indexLegacyPhotos());
      final saved = await vault.read(key: 'bridge');
      if (saved != null) {
        final old = jsonDecode(saved);
        if ((old['drive'] as String?)?.isNotEmpty == true) {
          bridge = Bridge.from(old);
          if (old.containsKey('family')) {
            await vault.write(key: 'bridge', value: jsonEncode(bridge));
          }
        } else {
          await vault.delete(key: 'bridge');
          await prefs.remove('managed');
        }
      }
      var key = await vault.read(key: credential);
      if (prefs.getBool('managed') == true && bridge != null) {
        _bridgeToken = key;
      }
      scheduleTrim();
      final previous = prefs.getString('baidu_access_token');
      if (key == null && previous != null && previous.isNotEmpty) {
        await vault.write(key: credential, value: previous);
        key = previous;
      }
      for (final old in [
        'baidu_access_token',
        'baidu_refresh_token',
        'baidu_expire_time',
      ]) {
        if (prefs.containsKey(old)) await prefs.remove(old);
      }
      busy = false;
      if (key != null && key.isNotEmpty) {
        _drive = _createDrive(key);
        _cloud = _read('index');
        _merge();
        await refresh();
      } else {
        _merge();
      }
    } catch (_) {
      busy = false;
      issue = '本机相册或授权读取失败，请检查设置';
      _merge();
    }
  }

  Future<void> _indexLegacyPhotos() async {
    final digests = <String, String>{};
    for (final p in [..._local]) {
      if (p.digest.isNotEmpty) continue;
      try {
        final file = File('$_root/${p.id}');
        digests[p.id] = (await md5.bind(file.openRead()).first).toString();
      } on FileSystemException {
        continue;
      }
    }
    if (digests.isEmpty || busy) return;
    _local = [
      for (final p in _local)
        if (digests.containsKey(p.id))
          Photo.fromJson({...p.toJson(), 'digest': digests[p.id]})
        else
          p,
    ];
    await _save('imports', _local);
    _merge();
  }

  List<Photo> _read(String name) => (prefs.getStringList(name) ?? [])
      .map((item) => Photo.fromJson(jsonDecode(item)))
      .toList();
  Future<bool> _save(String name, List<Photo> list) =>
      prefs.setStringList(name, list.map((p) => jsonEncode(p)).toList());

  void toggle(Photo photo) {
    final k = 'favorite:${photo.id}';
    record(k, records[k] == '1' ? null : '1');
  }

  void playback(int duration, bool random) {
    seconds = duration;
    shuffle = random;
    prefs.setInt('interval', seconds);
    prefs.setBool('shuffle', shuffle);
    notifyListeners();
  }

  void setBirthday(DateTime? date) {
    birthday = date;
    record('birthday', date?.toIso8601String());
  }

  Future<void> configure(
    String folder,
    String? token, {
    bool disconnect = false,
    bool viaBridge = false,
    int? expires,
    List<Photo>? initial,
  }) async {
    if (busy || familyMode) return;
    busy = true;
    notifyListeners();
    try {
      if (token != null || disconnect || folder != directory) {
        _generation++;
        await prefs.remove('index');
        await prefs.remove('revisions');
        _cloud = [];
      }
      if (disconnect || token != null) {
        if (disconnect) {
          await vault.delete(key: credential);
        } else {
          await vault.write(key: credential, value: token);
        }
        if (!viaBridge) {
          await prefs.remove('expires');
          if (expires != null) await prefs.setInt('expires', expires);
          if (bridge != null) {
            await vault.delete(key: 'bridge');
            bridge = null;
          }
        }
        _bridgeToken = viaBridge ? token : null;
        await prefs.setBool('managed', viaBridge);
        _drive?.close();
        _drive = disconnect ? null : _createDrive(token!);
        if (initial != null && !disconnect) _cloud = initial;
      }
      directory = folder;
      await prefs.setString('directory', folder);
      issue = null;
    } catch (_) {
      issue = '保存失败，请检查本机安全存储';
      return;
    } finally {
      busy = false;
      progress = 0;
      _merge();
    }
    if (initial != null) {
      unawaited(refresh(full: true));
    } else {
      await refresh();
    }
  }

  Future<void> refresh({bool full = false}) async {
    if (busy || _drive == null || familyMode) return;
    busy = true;
    issue = null;
    notifyListeners();
    try {
      if (managed &&
          DateTime.now().millisecondsSinceEpoch >= option('expires') - 300000) {
        await renew();
      }
      if (!managed &&
          option('expires') > 0 &&
          DateTime.now().millisecondsSinceEpoch >= option('expires')) {
        throw const DriveError('百度网盘授权已过期，请到设置重新扫码');
      }
      final next = <Photo>[];
      final previous = full || _cloud.isEmpty
          ? <String, int>{}
          : Map<String, int>.from(
              jsonDecode(prefs.getString('revisions') ?? '{}'),
            );
      final revisions = <String, int>{};
      progress = 0;
      final fresh = _cloud.isEmpty || !prefs.containsKey('index');
      var published = fresh ? _cloud.length : 0;
      await for (final page in _drive!.pages(
        directory,
        previous: previous,
        revisions: revisions,
        known: _cloud,
      )) {
        next.addAll(page);
        progress = next.length;
        if (fresh && (published == 0 || next.length - published >= 500)) {
          _cloud = List.of(next);
          published = next.length;
          _merge();
        } else if (progress % 500 == 0) {
          notifyListeners();
        }
      }
      await _save('index', next);
      await prefs.setString('revisions', jsonEncode(revisions));
      _cloud = next;
      if (next.isEmpty) issue = '这个网盘目录没有照片，请更换目录';
    } on DriveError catch (e) {
      issue = e.message;
    } catch (_) {
      issue = '同步中断，请检查网络后重试';
    } finally {
      busy = false;
      progress = 0;
      _merge();
    }
  }

  Future<void> importFiles(
    List<XFile> files,
    String album, {
    String? motion,
  }) async {
    if (files.isEmpty || busy) return;
    busy = true;
    issue = null;
    notifyListeners();
    var count = 0;
    try {
      _root ??= (await getApplicationSupportDirectory()).path;
      final ids = _local.map((p) => p.id).toSet();
      final newer = [..._local];
      for (final f in files) {
        final ext = path.extension(f.name).toLowerCase().replaceFirst('.', '');
        if (!allowed.contains(ext)) throw const FormatException();
        final id = 'local-${await sha256.bind(f.openRead()).first}';
        if (!ids.add(id)) {
          if (motion != null) {
            final i = newer.indexWhere((item) => item.id == id);
            final old = newer[i];
            if (!old.live) {
              await File(motion).copy('$_root/$id.mov');
              newer[i] = Photo.fromJson({...old.toJson(), 'livePair': true});
              count++;
            }
          }
          continue;
        }
        final dest = File('$_root/$id');
        await f.saveTo(dest.path);
        if (motion != null) await File(motion).copy('${dest.path}.mov');
        final video = videoTypes.contains(ext);
        final digest = (await md5.bind(dest.openRead()).first).toString();
        newer.add(
          Photo(
            id,
            album,
            video || ext == 'livp'
                ? filenameDate(f.name)
                : await photoDate(dest, f.name),
            ext: ext,
            digest: digest,
            livePair: motion != null,
          ),
        );
        count++;
      }
      if (!await _save('imports', newer)) throw const FileSystemException();
      _local = newer;
      if (count == 0) issue = '这些照片已在手账中';
    } catch (_) {
      issue = '照片导入失败，请检查存储空间和相册权限';
    } finally {
      busy = false;
      progress = 0;
      _merge();
    }
  }

  final _transfers =
      StreamController<({String id, int bytes, int? total})>.broadcast();
  Stream<({String id, int bytes, int? total})> transfersFor(Photo photo) =>
      _transfers.stream.where((progress) => progress.id == photo.id);
  final _pending = <String, Future<File>>{};
  Future<File> file(Photo p, bool hd) {
    if (!p.remote) return Future.value(File('$_root/${p.id}'));
    final key = '${p.fileName}-$hd';
    return _pending.putIfAbsent(
      key,
      () => _download(p, hd).whenComplete(() {
        _pending.remove(key);
      }),
    );
  }

  Future<File> _download(Photo p, bool hd) async {
    final generation = _generation;
    final file = File('$_cache/${p.fileName}${hd ? "-hd" : ""}');
    if (await file.exists()) return file;
    final drive = _drive!;
    if (managed &&
        DateTime.now().millisecondsSinceEpoch >= option('expires') - 300000) {
      await renew();
    }
    if (!hd &&
        p.thumb.isEmpty &&
        await File('${file.path}-hd').exists() &&
        !p.live &&
        !p.video) {
      return File('${file.path}-hd');
    }
    final thumb = hd
        ? ''
        : p.thumb.isEmpty
        ? await drive.thumbnail(p)
        : p.thumb;
    if (!hd && thumb.isEmpty && p.video) throw const DriveError('暂无视频封面');
    if (!hd && thumb.isEmpty) return this.file(p, true);
    final uri = hd ? await drive.original(p) : Uri.parse(thumb);
    if (uri.scheme != 'https') throw const DriveError('无效的地址');
    final request = http.Request('GET', uri)
      ..headers['User-Agent'] = 'pan.baidu.com';
    final response = await drive.client
        .send(request)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200 ||
        RegExp('json|text/').hasMatch(response.headers['content-type'] ?? '')) {
      await response.stream.drain<void>();
      throw const DriveError('下载失败');
    }
    final temp = File('${file.path}.$generation.part');
    try {
      final download = response.stream.timeout(const Duration(seconds: 45));
      if (hd && (p.video || p.live)) {
        var bytes = 0;
        final clock = Stopwatch()..start();
        await download
            .map((chunk) {
              final first = bytes == 0;
              bytes += chunk.length;
              if (!_transfers.isClosed &&
                  generation == _generation &&
                  (first ||
                      clock.elapsedMilliseconds >= 300 ||
                      bytes == response.contentLength)) {
                _transfers.add((
                  id: p.id,
                  bytes: bytes,
                  total: response.contentLength,
                ));
                clock.reset();
              }
              return chunk;
            })
            .pipe(temp.openWrite());
      } else {
        await download.pipe(temp.openWrite());
      }
      if (generation != _generation || await temp.length() == 0) {
        throw const DriveError('下载已取消');
      }
      final saved = await temp.rename(file.path);
      scheduleTrim();
      return saved;
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }

  @override
  void dispose() {
    _generation++;
    _transfers.close();
    _cacheSweep?.cancel();
    _widgetRefresh?.cancel();
    _drive?.close();
    super.dispose();
  }
}
