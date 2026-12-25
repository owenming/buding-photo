import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:archive/archive.dart';
import 'package:image_picker/image_picker.dart';
import 'package:kid_photo_player/baidu_netdisk_client.dart';
import 'package:kid_photo_player/journal.dart';
import 'package:kid_photo_player/main.dart';
import 'package:kid_photo_player/photo.dart';
import 'package:kid_photo_player/records.dart';
import 'package:kid_photo_player/style.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Journal j;
  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'hearts': ['sample-baby'],
      'birthday': '2023-10-02',
    });
    FlutterSecureStorage.setMockInitialValues({});
    j = Journal(await SharedPreferences.getInstance())..photos = samples;
  });
  tearDown(() => j.dispose());

  test(
    'calendar age, leap birthday, nearby memories across a year boundary',
    () {
      final birthday = DateTime(2024, 2, 29);
      expect(age(birthday, DateTime(2025, 2, 28)), '1岁');
      expect(countdown(birthday, DateTime(2025, 2, 28)), 0);
      expect(daysFrom(DateTime(2024, 2, 28, 23), DateTime(2024, 3, 1)), 2);
      final near = Photo('one', '2022', DateTime(2022, 12, 31));
      expect(memories([near], DateTime(2025, 1, 1)), [near]);
      expect(memories([near], DateTime(2025, 1, 15)), isEmpty);
      final exact = Photo('two', '2021', DateTime(2021, 1, 1));
      expect(memories([near, exact], DateTime(2025, 1, 1)), [exact]);
      j.setBirthday(DateTime.now());
      expect(currentStyle(j), 4);
      j.change('birthdayTheme', 0);
      expect(currentStyle(j), 0);
    },
  );

  test(
    'v3 migration, ordering, latest changes, deleted favorite and backup restore',
    () {
      expect(j.liked.single.id, 'sample-baby');
      j.record('order', jsonEncode(['B', 'A', 'C']));
      j.record('pin:C', '1');
      expect(j.folders(['A', 'B', 'C']), ['C', 'B', 'A']);
      j.record('note:sample-main', '春游');
      j.record(
        'event:one',
        jsonEncode(
          Moment('one', '生日', DateTime(2025, 1, 1), '一岁', ['sample-main']),
        ),
      );
      final saved = jsonDecode(jsonEncode(j.records.fields));
      j.toggle(j.liked.single);
      j.restore(saved);
      expect(j.liked, isEmpty);
      j.restore(saved, backup: true);
      expect(j.liked.single.id, 'sample-baby');
      expect(j.records.events.single.title, '生日');
      expect(
        () => j.restore({
          'note:sample-main': {'value': '坏数据', 'time': 55},
          'bad': 42,
        }, backup: true),
        throwsFormatException,
      );
      expect(j.records['note:sample-main'], '春游');
      final reloaded = Journal(j.prefs);
      expect(reloaded.records.events.single.photos, ['sample-main']);
      reloaded.dispose();
      expect(
        () => Bridge('http://example.org', 'x' * 40),
        throwsFormatException,
      );
      expect(() => Bridge('https://example.org', 'bad'), throwsFormatException);
    },
  );

  test('incremental leaf reuse, changed folders and video metadata', () async {
    var calls = 0;
    final client = BaiduNetdiskClient(
      'fake',
      client: MockClient((request) async {
        calls++;
        final root = request.url.queryParameters['dir'] == '/p';
        return http.Response(
          jsonEncode({
            'list': root
                ? [
                    {'path': '/p/k', 'isdir': 1, 'server_mtime': 3},
                  ]
                : [
                    {'path': '/p/k/20240201.MOV', 'fs_id': 43, 'md5': 'digest'},
                  ],
          }),
          200,
        );
      }),
    );
    final known = [Photo('drive-33', '/p/k', null)];
    final same = await client
        .pages('/p', previous: {'/p/k': 3}, revisions: {}, known: known)
        .toList();
    expect(same.single.single.id, 'drive-33');
    expect(calls, 1);
    final changed = await client
        .pages('/p', previous: {'/p/k': 2}, revisions: {}, known: known)
        .toList();
    expect(changed.single.single.video, isTrue);
    expect(calls, 3);
    expect(changed.single.single.label, '2024.02.01');
    client.close();
  });

  test(
    'live files, safe cache eviction, original preservation and widget hiding',
    () async {
      final root = await Directory.systemTemp.createTemp('buding-motion');
      const dirs = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(dirs, (_) async => root.path);
      List? rows;
      messenger.setMockMethodCallHandler(native, (call) async {
        if (call.method == 'widget') rows = call.arguments;
        return null;
      });
      addTearDown(() async {
        messenger.setMockMethodCallHandler(dirs, null);
        messenger.setMockMethodCallHandler(native, null);
        await root.delete(recursive: true);
      });
      await j.init();
      final archive = Archive()
        ..addFile(ArchiveFile.bytes('../poster.jpg', List.filled(100, 5)))
        ..addFile(ArchiveFile.bytes('motion.mov', List.filled(200, 8)));
      final source = await File(
        '${root.path}/IMG_20250103.livp',
      ).writeAsBytes(ZipEncoder().encode(archive));
      await j.importFiles([XFile(source.path)], '实况');
      final photo = j.photos.single;
      expect(photo.live, isTrue);
      expect(await (await j.preview(photo, true)).length(), 100);
      expect(await (await j.movie(photo)).length(), 200);
      expect(await j.cacheUsage(), 300);
      expect(await j.cacheUsage(limit: 0), 0);
      expect(await (await j.file(photo, true)).exists(), true);
      j.change('widget', 3);
      await j.publishWidget();
      expect(rows!.length, 8);
      j.change('lock', 1);
      await j.publishWidget();
      expect(rows, isEmpty);
    },
  );

  testWidgets(
    'cover swipe, pin, edit event, compare, diary notes and playback lock',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      addTearDown(t.view.reset);
      await t.pumpWidget(KidPhotoPlayerApp(j));
      await t.pumpAndSettle();
      Future<void> tap(String text) async {
        final f = find.text(text).last;
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await t.drag(find.byType(PageView), const Offset(-345, 0));
      await t.pumpAndSettle();
      expect(find.text('生日快乐'), findsOneWidget);
      await tap('相册');
      await t.longPress(find.text('公园散步'));
      await t.pumpAndSettle();
      await tap('置顶相册');
      expect(j.records['pin:公园散步'], '1');
      await tap('成长');
      await tap('大事件');
      await tap('记录大事件');
      await t.enterText(find.byType(TextFormField).first, '第一次走路');
      await t.pumpAndSettle();
      await tap('保存');
      expect(j.records.events.single.title, '第一次走路');
      await tap('对比');
      await tap('滑动对比');
      await tap('并排');
      await tap('首页');
      await tap('生日快乐');
      await t.tap(find.byTooltip('更多操作'));
      await t.pumpAndSettle();
      await tap('照片备注');
      await t.enterText(find.byType(TextFormField), '许愿');
      await tap('保存');
      expect(j.records['note:sample-birthday'], '许愿');
      await t.tap(find.byTooltip('更多操作'));
      await t.pumpAndSettle();
      await tap('锁定播放');
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('长按解锁'), findsOneWidget);
      await t.longPress(find.text('长按解锁'));
      await t.pumpAndSettle();
      await t.drag(find.byType(PageView), const Offset(0, 165));
      await t.pumpAndSettle();
      expect(find.text('首页'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
  for (int mode = 1; mode <= 3; mode++) {
    testWidgets('mode $mode, timed stop, lifecycle and resume position', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      addTearDown(t.view.reset);
      j.change('mode', mode);
      j.change('effect', mode % 3);
      j.change('sleep', 1);
      await t.pumpWidget(KidPhotoPlayerApp(j));
      await t.pumpAndSettle();
      await t.tap(find.text('播放回忆'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      await t.pump(const Duration(seconds: 5));
      await t.pump(const Duration(milliseconds: 500));
      await t.pump();
      expect(j.prefs.getString('resume'), 'sample-birthday');
      await t.pump(const Duration(minutes: 30));
      await t.pumpAndSettle();
      expect(find.byTooltip('播放'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.byTooltip('继续上次播放'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}
