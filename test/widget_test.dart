import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kid_photo_player/baidu_netdisk_client.dart';
import 'package:kid_photo_player/main.dart';
import 'package:kid_photo_player/journal.dart';
import 'package:kid_photo_player/photo.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ConnectedJournal extends Journal {
  _ConnectedJournal(super.prefs);
  @override
  bool get connected => true;
  @override
  int get driveCount => photos.where((p) => p.remote).length;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const screenshots = String.fromEnvironment('SHOTS');
  setUpAll(() async {
    for (final font in ['Journal', 'MaterialIcons']) {
      final path = font == 'Journal'
          ? 'assets/fonts/Journal.ttf'
          : 'fonts/MaterialIcons-Regular.otf';
      await (FontLoader(font)..addFont(rootBundle.load(path))).load();
    }
  });

  test('dates do not treat invalid calendar days as real milestones', () {
    expect(filenameDate('wx_20230229_002.jpg'), isNull);
    expect(filenameDate('IMG_20240229_1451.JPG'), DateTime(2024, 2, 29));
    expect(milestones(samples, DateTime(2023, 10, 2)).keys, ['满月', '1岁', '3岁']);
  });

  test(
    'nested batches exceed 500, deduplicate, and fetch originals only on demand',
    () async {
      final calls = <Uri>[];
      final client = BaiduNetdiskClient(
        'test',
        client: MockClient((req) async {
          calls.add(req.url);
          final args = req.url.queryParameters;
          if (args['method'] == 'filemetas') {
            return http.Response(
              jsonEncode({
                'list': [
                  {'dlink': 'https://pan.baidu.com/test'},
                ],
              }),
              200,
            );
          }
          final offset = int.parse(args['start']!);
          final items = args['dir'] == '/root'
              ? [
                  {'isdir': 1, 'path': '/root/park'},
                ]
              : List.generate(
                  offset == 500 ? 5 : 500,
                  (i) => {
                    'path': '/root/park/${offset + i}.jpg',
                    'fs_id': offset + i + 1,
                    'server_mtime': 1234,
                  },
                );
          return http.Response(jsonEncode({'errno': 0, 'list': items}), 200);
        }),
      );
      final all = await client.pages('/root').expand((p) => p).toList();
      expect(all.length, 505);
      expect(all.last.album, 'park');
      expect(all.last.date, isNull);
      expect(calls.length, 3);
      await client.original(all.last);
      expect(calls.last.queryParameters['fsids'], '[505]');
    },
  );

  testWidgets('a fresh Android install shows the drive connection, no demo', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 568);
    t.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    SharedPreferences.setMockInitialValues({});
    final j = Journal(await SharedPreferences.getInstance());
    await t.pumpWidget(KidPhotoPlayerApp(j));
    await t.pumpAndSettle();
    expect(find.text('扫码连接百度网盘'), findsOneWidget);
    expect(find.text('公园散步'), findsNothing);
    expect(find.text('播放回忆'), findsNothing);
  });

  testWidgets('drive filters distinguish a video from a live photo', (t) async {
    SharedPreferences.setMockInitialValues({});
    final j = _ConnectedJournal(await SharedPreferences.getInstance());
    j.photos = const [
      Photo('drive-1', '/a', null, sample: 0),
      Photo('drive-2', '/a', null, ext: 'livp', sample: 1),
      Photo('drive-3', '/a', null, ext: 'mov', sample: 2),
      Photo('local', 'local', null, ext: 'mov', sample: 3),
    ];
    await t.pumpWidget(MaterialApp(home: DriveGallery(j)));
    for (final kind in ['视频', '实况', '照片']) {
      await t.tap(find.text('$kind 1'));
      await t.pumpAndSettle();
      expect(
        t.widget<Timeline>(find.byType(Timeline)).photos.single.kind,
        kind,
      );
    }
  });

  testWidgets(
    'home drive link shows only remote items, including undated photos',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 568);
      t.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      SharedPreferences.setMockInitialValues({});
      final j = _ConnectedJournal(await SharedPreferences.getInstance());
      j.photos = [
        Photo('drive-42', '/Cloud', DateTime(2025, 1, 1), sample: 0),
        const Photo('drive-43', '/Cloud', null, sample: 1),
        const Photo('local', 'Local', null, sample: 2),
      ];
      await t.pumpWidget(KidPhotoPlayerApp(j));
      final link = find.text('百度网盘 · 2 项 ›');
      await t.ensureVisible(link);
      await t.pumpAndSettle();
      await t.tap(link);
      await t.pumpAndSettle();
      expect(find.byType(DriveGallery), findsOneWidget);
      final timeline = t.widget<Timeline>(find.byType(Timeline));
      expect(timeline.photos.map((p) => p.id), ['drive-42', 'drive-43']);
      expect(find.text('日期未知 · 1 张'), findsOneWidget);
    },
  );

  for (final size in [
    const Size(390, 832),
    const Size(402, 874),
    const Size(320, 568),
    const Size(844, 390),
  ]) {
    testWidgets('journal flow at $size', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      if (size.width == 402) {
        t.view.padding = const FakeViewPadding(top: 62, bottom: 34);
      }
      if (size.width == 320) {
        t.platformDispatcher.textScaleFactorTestValue = 1.4;
      }
      SharedPreferences.setMockInitialValues({});
      final j = Journal(await SharedPreferences.getInstance())
        ..photos = samples;
      final key = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(key: key, child: KidPhotoPlayerApp(j)),
      );
      Future<void> shot(String name) async {
        await t.pumpAndSettle();
        if (screenshots.isEmpty) return;
        await t.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 220));
        });
        await t.pumpAndSettle();
        final render =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await t.runAsync(() async {
          final im = await render.toImage(pixelRatio: 1.27);
          final data = await im.toByteData(format: ui.ImageByteFormat.png);
          File(
            '$screenshots/${size.width.toInt()}-$name.png',
          ).writeAsBytesSync(data!.buffer.asUint8List());
          im.dispose();
        });
      }

      Future<void> tap(Finder f) async {
        await Scrollable.ensureVisible(t.element(f), alignment: .5);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await shot('home');
      if (size.width == 402) {
        expect(
          t.getBottomLeft(find.text('3岁')).dy,
          lessThan(t.getTopLeft(find.text('首页')).dy - 30),
        );
      }
      await tap(find.byTooltip('收藏照片'));
      expect(j.liked.length, 1);
      await tap(find.text('收藏'));
      await shot('likes');
      expect(find.text('播放收藏 · 1 张'), findsOneWidget);
      await tap(find.text('相册'));
      await shot('albums');
      await tap(find.text('公园散步'));
      expect(find.text('2026年11月 · 1 张'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await tap(find.text('时间'));
      await shot('timeline');
      await tap(find.text('首页'));
      await tap(find.byTooltip('取消收藏'));
      await tap(find.text('公园散步'));
      await shot('detail');
      expect(find.text('1 / 7'), findsOneWidget);
      await t.drag(find.byType(PageView), Offset(-size.width * .78, 0));
      await t.pumpAndSettle();
      expect(find.text('2 / 7'), findsOneWidget);
      final canvas = find.byType(PageView);
      Future<void> twice() async {
        await t.tap(canvas);
        await t.pump(const Duration(milliseconds: 75));
        await t.tap(canvas);
        await t.pumpAndSettle();
      }

      await twice();
      expect(
        t.widget<PageView>(canvas).physics,
        isA<NeverScrollableScrollPhysics>(),
      );
      await twice();
      expect(t.widget<PageView>(canvas).physics, isNull);
      await t.tap(canvas);
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(find.byTooltip('查看高清'), findsNothing);
      expect(t.widget<PageView>(canvas).controller!.page, 1);
      await t.tap(canvas);
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(t.widget<PageView>(canvas).controller!.page, 1);
      await tap(find.byTooltip('查看高清'));
      await tap(find.byTooltip('下一张'));
      expect(find.text('3 / 7'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await tap(find.text('播放回忆'));
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      expect(find.text('2 / 7'), findsOneWidget);
      await tap(find.byTooltip('暂停'));
      await tap(find.byTooltip('播放'));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pumpAndSettle();
      expect(find.byTooltip('播放'), findsOneWidget);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await tap(find.byTooltip('设置'));
      if (find.text('10 秒').evaluate().isEmpty) {
        await t.drag(find.byType(ListView), const Offset(0, -260));
        await t.pumpAndSettle();
      }
      await tap(find.text('10 秒'));
      expect(j.seconds, 10);
      await shot('settings');
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await tap(find.text('成长'));
      await shot('calendar');
      await tap(find.text('那年今天'));
      await tap(find.text('大事件'));
      await tap(find.text('对比'));
      await shot('compare');
      await tap(find.text('滑动对比'));
      await shot('slider');
      await tap(find.text('首页'));
      for (final i in [1, 2, 3, 4]) {
        j.change('theme', i);
        await t.pumpAndSettle();
        if (size.width == 390) await shot('theme-$i');
      }
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}
