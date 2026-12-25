import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kid_photo_player/baidu_netdisk_client.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:kid_photo_player/journal.dart';
import 'package:kid_photo_player/photo.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'drive thumbnails finish, share requests, retry failures and reuse cache',
    () async {
      final root = await Directory.systemTemp.createTemp('buding-drive-test');
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => root.path);
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      var downloads = 0;
      final client = MockClient((request) async {
        if (request.url.queryParameters['method'] == 'filemetas') {
          return http.Response(
            '{"errno":0,"list":[{"dlink":"https://d.pcs.baidu.com/file"}]}',
            200,
          );
        }
        if (request.url.host == 'd.pcs.baidu.com') {
          return http.Response.bytes(
            [1, 2, 3, 4],
            200,
            headers: {'content-type': 'video/mp4'},
          );
        }
        if (request.url.host == 'pan.baidu.com') {
          return http.Response(
            '{"errno":0,"list":[{"fs_id":42,"path":"/test/a.jpg","thumbs":{"url3":"https://example.org/thumb"}}]}',
            200,
          );
        }
        downloads++;
        if (downloads == 1) return http.Response('', 503);
        return http.Response.bytes(
          [255, 216, 255],
          200,
          headers: {'content-type': 'image/jpeg'},
        );
      });
      final journal = Journal(
        await SharedPreferences.getInstance(),
        driveFactory: (key) => BaiduNetdiskClient(key, client: client),
      );
      addTearDown(() async {
        journal.dispose();
        messenger.setMockMethodCallHandler(channel, null);
        await root.delete(recursive: true);
      });
      await journal.init();
      await journal.configure('/test', 'test-token');
      expect(journal.driveCount, 1);
      final photo = journal.photos.single;
      const limit = Duration(seconds: 3);
      await expectLater(
        journal.file(photo, false).timeout(limit),
        throwsA(isA<DriveError>()),
      );
      final first = journal.file(photo, false);
      expect(identical(first, journal.file(photo, false)), isTrue);
      final file = await first.timeout(limit);
      expect(await file.readAsBytes(), [255, 216, 255]);
      expect(
        (await journal.preview(photo, false).timeout(limit)).path,
        file.path,
      );
      expect(downloads, 2);
      const video = Photo('drive-81', '/test', null, ext: 'mp4');
      final transfer = journal.transfersFor(video).first.timeout(limit);
      final movie = await journal.movie(video).timeout(limit);
      expect((await transfer).bytes, await movie.length());
      await journal.configure('/test', null, disconnect: true);
      expect(journal.connected, isFalse);
      expect(journal.photos, isEmpty);
      expect(journal.demo, isFalse);
    },
  );

  test(
    'import files once, keep the original and restore local photos, settings and favorites',
    () async {
      final root = await Directory.systemTemp.createTemp('buding-test');
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => root.path);
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        await root.delete(recursive: true);
      });
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final book = Journal(prefs);
      await book.init();
      expect(book.demo, isFalse);
      expect(book.photos, isEmpty);
      final source = await File(
        'assets/journal/pudding.png',
      ).copy('${root.path}/20250318.png');
      await book.importFiles([XFile(source.path), XFile(source.path)], '生日快乐');
      expect(book.issue, isNull);
      expect(book.demo, isFalse);
      expect(book.photos.single.label, '2025.03.18');
      expect(await source.exists(), isTrue);
      book.toggle(book.photos.single);
      book.setBirthday(DateTime(2024, 3, 18));
      book.playback(30, true);
      final next = Journal(prefs);
      await next.init();
      expect(next.issue, isNull);
      expect(next.liked.single.album, '生日快乐');
      expect(next.tracks.keys, ['1岁']);
      expect(next.seconds, 30);
      expect(next.shuffle, isTrue);
      expect(
        (await next.file(next.photos.first, false)).path,
        isNot(source.path),
      );
      expect(
        await (await next.file(next.photos.first, true)).length(),
        await source.length(),
      );
    },
  );
}
