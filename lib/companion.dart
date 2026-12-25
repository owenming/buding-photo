part of 'journal.dart';

extension Companion on Journal {
  Future<void> pair(Bridge? newBridge) async {
    if (busy) throw const FormatException('同步中，请稍后再试');
    if (managed &&
        (bridge?.url != newBridge?.url || bridge?.drive != newBridge?.drive)) {
      await configure(directory, null, disconnect: true);
    }
    if (newBridge == null) {
      await Journal.vault.delete(key: 'bridge');
    } else {
      await Journal.vault.write(key: 'bridge', value: jsonEncode(newBridge));
    }

    bridge = newBridge;

    changed();
  }

  Future<String> access() async {
    final response = await bridge!.access();
    final token = response['access_token'] as String;
    if (token.isEmpty) throw const FormatException();
    await prefs.setInt('expires', response['expires_at'] as int);
    return token;
  }

  Future<void> renew() =>
      _renewing ??= _refreshToken().whenComplete(() => _renewing = null);
  Future<void> _refreshToken() async {
    final generation = _generation;
    try {
      final key = await access();
      if (generation != _generation || !managed) return;
      await Journal.vault.write(key: Journal.credential, value: key);
      _bridgeToken = key;
      _drive!.token = key;
    } catch (_) {
      if (DateTime.now().millisecondsSinceEpoch >= option('expires')) {
        throw const DriveError('请检查服务地址或重新登录百度网盘');
      }
    }
  }

  void queueWidget() {
    if (familyMode || option('widget') == 0 || option('lock') == 1 || kIsWeb) {
      return;
    }
    _widgetRefresh?.cancel();
    _widgetRefresh = Timer(const Duration(seconds: 1), () async {
      try {
        await publishWidget();
      } catch (_) {
        return;
      }
    });
  }

  Future<Uint8List> _widgetPhoto(Photo p) async {
    final sample = p.sample;
    final bytes = sample == null
        ? await (await preview(p, false)).readAsBytes()
        : (await rootBundle.load(
            sample == -1
                ? 'assets/images/startup.jpg'
                : 'assets/journal/samples.png',
          )).buffer.asUint8List();
    final atlas = sample != null && sample >= 0;
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: atlas ? 1080 : 360,
    );
    final image = (await codec.getNextFrame()).image;
    codec.dispose();
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final w = image.width / (atlas ? 3 : 1), h = image.height / (atlas ? 2 : 1);
    final side = w < h ? w : h;
    canvas.drawImageRect(
      image,
      ui.Rect.fromLTWH(
        (atlas ? sample % 3 : 0) * w + (w - side) / 2,
        (atlas ? sample ~/ 3 : 0) * h + (h - side) / 2,
        side,
        side,
      ),
      const ui.Rect.fromLTWH(0, 0, 360, 360),
      ui.Paint(),
    );
    final picture = recorder.endRecording();
    final result = await picture.toImage(360, 360);
    picture.dispose();
    image.dispose();
    final png = await result.toByteData(format: ui.ImageByteFormat.png);
    result.dispose();
    return png!.buffer.asUint8List();
  }

  Future<void> publishWidget() async {
    final run = ++_widgetGeneration;
    final mode = option('widget');
    final now = DateTime.now();
    final rows = <Map<String, dynamic>>[];
    if (mode != 0 && option('lock') == 0) {
      for (int i = 0; i < 8; i++) {
        final d = DateTime(now.year, now.month, now.day + i);
        final b = born;
        final past = mode == 2 ? memories(photos, d) : <Photo>[];
        final pool = past.isEmpty ? photos : past;
        final picture = pool.isEmpty
            ? null
            : pool[(civil(d).millisecondsSinceEpoch ~/ 86400000 * 7919) %
                  pool.length];
        final label = switch (mode) {
          2 => past.isNotEmpty ? '那年今天 · ${picture!.label}' : '今日回忆',
          3 => b == null ? '请先设置生日' : age(b, d),
          4 =>
            b == null
                ? '请先设置生日'
                : countdown(b, d) == 0
                ? '生日快乐！'
                : '距生日 ${countdown(b, d)} 天',
          _ => greeting(d, b),
        };
        final row = <String, dynamic>{'day': day(d), 'label': label};
        if (picture != null && mode <= 2) {
          try {
            row['bytes'] = await _widgetPhoto(picture);
          } catch (_) {
            /* Keep the caption offline. */
          }
        }
        rows.add(row);
        if (run != _widgetGeneration) return;
      }
    }
    if (run == _widgetGeneration) await native.invokeMethod('widget', rows);
  }
}
