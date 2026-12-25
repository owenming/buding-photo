part of 'journal.dart';

const native = MethodChannel('buding/native');
const videoTypes = {'mp4', 'mov', 'm4v', 'webm', '3gp', 'mkv'};
const allowed = {
  'jpg',
  'jpeg',
  'png',
  'gif',
  'webp',
  'heic',
  'heif',
  'livp',
  ...videoTypes,
};

class _BoundedOutput extends OutputMemoryStream {
  _BoundedOutput(this.limit);
  final int limit;
  void check(int extra) {
    if (extra < 0 || length + extra > limit) throw const FormatException();
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    check(length ?? bytes.length);
    super.writeBytes(bytes, length: length);
  }

  @override
  void writeByte(int value) {
    check(1);
    super.writeByte(value);
  }

  @override
  void writeStream(InputStream stream) {
    check(stream.length);
    super.writeStream(stream);
  }
}

Future<List<String>> _unpack(List<String> args) async {
  final src = File(args.first);
  if (await src.length() > 128 * 1024 * 1024) throw const FormatException();
  final entries = ZipDecoder().decodeBytes(await src.readAsBytes()).files;
  final result = <String>[];
  for (final video in [false, true]) {
    final f = entries.firstWhere((e) {
      final ext = path.extension(e.name).toLowerCase();
      return e.isFile &&
          e.size > 0 &&
          e.size <= 128 * 1024 * 1024 &&
          (e.compression == CompressionType.none ||
              e.compression == CompressionType.deflate) &&
          (video
                  ? ['.mov', '.mp4']
                  : ['.jpg', '.jpeg', '.heic', '.heif', '.png'])
              .contains(ext);
    });
    final out = File('${args.last}${path.extension(f.name).toLowerCase()}');
    final data = _BoundedOutput(f.size);
    f.writeContent(data);
    if (data.length != f.size) throw const FormatException();
    await out.writeAsBytes(data.getBytes());
    result.add(out.path);
  }
  return result;
}

extension Library on Journal {
  Future<File> _component(Photo p, bool video) async {
    final base = '$_cache/bd4-${p.fileName}';
    for (final type
        in video ? ['mov', 'mp4'] : ['jpg', 'jpeg', 'png', 'heic', 'heif']) {
      final cached = File('$base.$type');
      if (await cached.exists()) return cached;
    }
    final key = '$base-pair';
    final pending = _pending[key];
    if (pending != null) {
      await pending;
      return _component(p, video);
    }
    final task = file(p, true)
        .then((src) => compute(_unpack, [src.path, base]))
        .then((files) => File(files.first));
    _pending[key] = task;
    try {
      await task;
    } finally {
      _pending.remove(key);
      scheduleTrim();
    }
    return _component(p, video);
  }

  Future<File> movie(Photo p) async {
    if (p.ext == 'livp') return _component(p, true);
    final input = await file(p, true);
    if (p.livePair) return File('${input.path}.mov');
    if (!Platform.isIOS) return input;
    final out = File('$_cache/bd4-${p.fileName}.${p.ext}');
    if (!await out.exists()) {
      await input.copy(out.path);
      scheduleTrim();
    }
    return out;
  }

  Future<File> preview(Photo p, bool hd) async {
    if (p.remote && !hd && (p.live || p.video)) {
      try {
        final thumb = await file(p, false);
        if (!thumb.path.endsWith('-hd')) return thumb;
      } catch (_) {
        if (p.video && !await File('$_cache/${p.fileName}-hd').exists()) {
          rethrow;
        }
      }
    }
    if (p.ext == 'livp') return _component(p, false);
    if (!p.video) return file(p, hd);
    final out = File('$_cache/bd4-${p.fileName}-frame.jpg');
    if (await out.exists()) return out;
    return _pending.putIfAbsent(out.path, () async {
      try {
        await native.invokeMethod('poster', {
          'path': (await movie(p)).path,
          'out': out.path,
        });
        if (!await out.exists()) throw const FileSystemException();
        return out;
      } finally {
        _pending.remove(out.path);
        scheduleTrim();
      }
    });
  }

  Future<int> cacheUsage({int? limit}) async {
    if (_cache == null) return 0;
    final items = <File, FileStat>{};
    var bytes = 0;
    await for (final f in Directory(_cache!).list(followLinks: false)) {
      if (f is! File ||
          !RegExp(r'^(drive-|bd4-)').hasMatch(path.basename(f.path)) ||
          f.path.endsWith('.part')) {
        continue;
      }
      final stat = await f.stat();
      if (stat.type != FileSystemEntityType.file) continue;
      items[f] = stat;
      bytes += stat.size;
    }
    if (limit != null && bytes > limit) {
      final sorted = items.keys.toList()
        ..sort((a, b) => items[a]!.modified.compareTo(items[b]!.modified));
      for (final file in sorted) {
        if (bytes <= limit) break;
        if (limit > 0 &&
            DateTime.now().difference(items[file]!.modified).inMinutes < 5) {
          continue;
        }
        try {
          await file.delete();
          bytes -= items[file]!.size;
        } on FileSystemException {
          continue;
        }
      }
    }
    return bytes;
  }

  void scheduleTrim() {
    _cacheSweep?.cancel();
    _cacheSweep = Timer(const Duration(seconds: 4), () async {
      try {
        await cacheUsage(limit: option('cacheMB', 512) * 1048576);
      } on FileSystemException {
        return;
      }
    });
  }

  List<List<Photo>> get duplicates => groupBy(
    photos.where((p) => p.digest.isNotEmpty).toList(),
    (p) => p.digest.toLowerCase(),
  ).values.where((e) => e.length > 1).toList();
}
