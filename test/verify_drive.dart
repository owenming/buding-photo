import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:kid_photo_player/journal.dart';
import 'package:kid_photo_player/records.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  test('Baidu live media download', () async {
    final root = await Directory.systemTemp.createTemp('bd-drive-');
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => root.path);
    addTearDown(() async {
      await root.delete(recursive: true);
    });
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final j = Journal(await SharedPreferences.getInstance());
    await j.init();
    final key = File('backend/.env')
        .readAsLinesSync()
        .firstWhere((s) => s.startsWith('DRIVE_KEY='))
        .substring('DRIVE_KEY='.length)
        .trim();
    final client = HttpClient();
    final req = await client.postUrl(
      Uri.parse('http://127.0.0.1:8787/v4/access'),
    );
    req.followRedirects = false;
    req.headers.set('authorization', 'Bearer $key');
    final result = await req.close();
    expect(result.statusCode, 200);
    final data = jsonDecode(await result.transform(utf8.decoder).join());
    client.close();
    final grant = DriveGrant.from({'type': 'buding-drive-v1', ...data as Map});
    await j.configure(j.directory, grant.token, expires: grant.expires);
    stdout.writeln(
      'BD_REPORT items=${j.photos.length} demo=${j.demo} issue=${j.issue != null} groups=${j.photos.map((p) => p.folder).toSet().length} dated=${j.photos.where((p) => p.date != null).length}',
    );
    expect(j.issue, isNull);
    expect(j.demo, false);
    expect(j.photos.every((p) => p.remote), isTrue);
    expect(j.photos.isNotEmpty, true);
    for (final ext in j.photos.map((p) => p.ext).toSet().take(8)) {
      final group = j.photos.where((p) => p.ext == ext);
      final p = group.first;
      stdout.writeln(
        'BD_REPORT type=$ext count=${group.length} thumbnail=${p.thumb.isNotEmpty}',
      );
      if (p.video && p.thumb.isEmpty) continue;
      try {
        final f = await j.preview(p, false);
        final codec = await ui.instantiateImageCodec(await f.readAsBytes());
        try {
          final image = (await codec.getNextFrame()).image;
          expect(image.width, greaterThan(0));
          expect(image.height, greaterThan(0));
          image.dispose();
        } finally {
          codec.dispose();
        }
        stdout.writeln('BD_REPORT thumbnail=$ext bytes=${await f.length()}');
      } catch (e) {
        fail('Thumbnail failed for $ext (${e.runtimeType})');
      }
    }
    if (j.photos.any((p) => p.live)) {
      try {
        final movie = await j.movie(j.photos.firstWhere((p) => p.live));
        final header = await movie.openRead(4, 8).first;
        expect(ascii.decode(header), 'ftyp');
        stdout.writeln('BD_REPORT live movie readable');
      } catch (e) {
        fail('Live movie failed (${e.runtimeType})');
      }
    }
    j.dispose();
  }, timeout: const Timeout(Duration(minutes: 4)));
}
