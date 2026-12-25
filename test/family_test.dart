import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kid_photo_player/baidu_netdisk_client.dart';
import 'package:kid_photo_player/family_access.dart';
import 'package:kid_photo_player/family_code.dart';
import 'package:kid_photo_player/family_page.dart';
import 'package:kid_photo_player/family_upload.dart';
import 'package:kid_photo_player/journal.dart';
import 'package:kid_photo_player/photo.dart';
import 'package:kid_photo_player/records.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response response(Map data) =>
    http.Response.bytes(utf8.encode(jsonEncode(data)), 200);
const token = 'fakeBaiduAccountTokenForFamilyTest';
DriveGrant grant() => DriveGrant.from({
  'type': 'buding-drive-v1',
  'access_token': token,
  'expires_at': DateTime.now()
      .add(const Duration(days: 1))
      .millisecondsSinceEpoch,
});

class _Phone extends Journal {
  _Phone(super.prefs);

  @override
  BaiduNetdiskClient familyClient(FamilyAccess access) {
    return BaiduNetdiskClient.family(
      access.grant!.token,
      access,
      client: MockClient((req) async {
        expect(req.url.queryParameters['dir'], access.root);
        return response({'list': []});
      }),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'only the requesting device can open the family reply; family grants cannot invite',
    () async {
      final owner = FamilyAccess('布丁', '爸爸');
      final a = await FamilyPair.start();
      final b = await FamilyPair.start();
      final answer = await FamilyPair.reply(a.request, owner, grant());
      expect(answer, isNot(contains(token)));
      expect(jsonEncode(owner), isNot(contains(token)));
      await expectLater(b.accept(answer, '奶奶'), throwsA(anything));
      final member = await a.accept(answer, '妈妈');
      expect(member.grant!.token, token);
      expect(member.library, owner.library);
      expect(member.owner, false);
      expect(
        FamilyAccess.read(jsonEncode(member)).folder,
        '/apps/布丁/布丁家庭相册/妈妈上传',
      );
      await expectLater(
        FamilyPair.reply(b.request, member, grant()),
        throwsFormatException,
      );
      await expectLater(
        a.accept(jsonEncode(member), '爸爸'),
        throwsFormatException,
      );
      final saved = jsonDecode(jsonEncode(member));
      saved['grant']['expires_at'] = 0;
      expect(() => FamilyAccess.read(jsonEncode(saved)), throwsFormatException);
      for (final name in ['../a', '..', '/私人', '家\\人', '%2F', '']) {
        expect(() => FamilyAccess('布丁', name), throwsFormatException);
        expect(() => FamilyAccess(name, '妈妈'), throwsFormatException);
      }
    },
  );

  test(
    'fixed scope rejects alternate roots, sibling folders, unlisted IDs and moved originals',
    () async {
      final config = FamilyAccess('布丁', '妈妈', grant: grant());
      final root = config.root;
      final calls = <String>[];
      var moved = false;
      final client = BaiduNetdiskClient.family(
        token,
        config,
        client: MockClient((r) async {
          final query = r.url.queryParameters;
          if (query['method'] == 'filemetas') {
            expect(query['fsids'], '[42]');
            return response({
              'list': [
                {
                  'fs_id': 42,
                  'path': moved ? '/private/a.jpg' : '${config.folder}/a.jpg',
                  'dlink': 'https://d.pcs.baidu.com/download',
                },
              ],
            });
          }
          final dir = query['dir']!;
          calls.add(dir);
          return response({
            'list': dir == root
                ? [
                    {
                      'path': config.folder,
                      'server_filename': '妈妈上传',
                      'isdir': 1,
                    },
                    {'path': '$root/私人', 'server_filename': '私人', 'isdir': 1},
                    {
                      'path': '$root二/爸爸上传',
                      'server_filename': '爸爸上传',
                      'isdir': 1,
                    },
                    {
                      'path': '$root/../爸爸上传',
                      'server_filename': '../爸爸上传',
                      'isdir': 1,
                    },
                    {
                      'path': '/private/a.jpg',
                      'server_filename': 'a.jpg',
                      'fs_id': 10,
                    },
                    {
                      'path': '$root/foo.zip',
                      'server_filename': 'foo.zip',
                      'fs_id': 23,
                    },
                  ]
                : [
                    {
                      'path': '$dir/a.jpg',
                      'server_filename': 'a.jpg',
                      'fs_id': 42,
                    },
                    {
                      'path': '$dir/奶奶上传',
                      'server_filename': '奶奶上传',
                      'isdir': 1,
                    },
                  ],
          });
        }),
      );
      addTearDown(client.close);
      await expectLater(client.pages('/').toList(), throwsA(isA<DriveError>()));
      expect(calls, isEmpty);
      final photo = (await client.pages(root).expand((p) => p).toList()).single;
      expect(calls, [root, config.folder]);
      expect(photo.album, '妈妈上传');
      expect((await client.original(photo)).host, 'd.pcs.baidu.com');
      await expectLater(
        client.original(Photo('${config.prefix}19', root, null)),
        throwsA(isA<DriveError>()),
      );
      moved = true;
      await expectLater(client.original(photo), throwsA(isA<DriveError>()));
      await expectLater(client.thumbnail(photo), throwsA(isA<DriveError>()));
    },
  );

  test(
    'multipart sharing only writes under the member directory and skips confirmed duplicates',
    () async {
      final folder = await Directory.systemTemp.createTemp('buding-share');
      addTearDown(() => folder.delete(recursive: true));
      final config = FamilyAccess('布丁', '爸爸');
      final bytes = Uint8List(4194307)..last = 3;
      final file = await File('${folder.path}/media').writeAsBytes(bytes);
      final blocks = [
        md5.convert(bytes.sublist(0, 4194304)).toString(),
        md5.convert(bytes.sublist(4194304)).toString(),
      ];
      final steps = <String>[];
      var duplicate = false;
      String? target;
      final client = BaiduNetdiskClient.family(
        token,
        config,
        client: MockClient((req) async {
          final args = req.url.queryParameters;
          final method = args['method']!;
          steps.add(method);
          expect(args['access_token'], token);
          if (method == 'upload') {
            expect(args['path'], target);
            expect(req.url.host, 'd.pcs.baidu.com');
            expect(
              req.headers['content-type'],
              startsWith('multipart/form-data'),
            );
            return response({'md5': blocks[int.parse(args['partseq']!)]});
          }
          final fields = req.bodyFields;
          expect(fields['rtype'], '0');
          if (fields['isdir'] == '1') {
            expect(fields['path'], isIn([config.root, config.folder]));
            return response({'errno': -8});
          }
          target ??= fields['path'];
          expect(fields['path'], target);
          expect(target, startsWith('${config.folder}/2024.03.17_'));
          expect(target, endsWith('.mp4'));
          expect(jsonDecode(fields['block_list']!), blocks);
          if (duplicate) return response({'errno': -8});
          if (method == 'precreate') {
            return response({
              'uploadid': 'id',
              'block_list': [0, 1],
            });
          }
          return response({'fs_id': 42, 'path': target});
        }),
      );
      addTearDown(client.close);
      await client.createFamily();
      await client.prepareFolder();
      final progress = <double>[];
      expect(
        await client.shareFile(file, '../20240317.MP4', progress.add),
        true,
      );
      expect(progress.last, 1);
      expect(steps, [
        'create',
        'create',
        'precreate',
        'upload',
        'upload',
        'create',
      ]);
      duplicate = true;
      expect(
        await client.shareFile(file, '../20240317.MP4', progress.add),
        false,
      );
      expect(steps.last, 'precreate');
      await expectLater(
        client.shareFile(file, 'data.txt', progress.add),
        throwsA(isA<DriveError>()),
      );
    },
  );

  testWidgets(
    'joining without a personal drive shows a scannable request and leaves personal options untouched',
    (t) async {
      t.view.physicalSize = const Size(320, 568);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      SharedPreferences.setMockInitialValues({'directory': '/private'});
      FlutterSecureStorage.setMockInitialValues({});
      final journal = Journal(await SharedPreferences.getInstance());
      await t.pumpWidget(MaterialApp(home: FamilyPage(journal)));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, '奶奶');
      await t.tap(find.text('加入家庭'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.byType(FamilyCode), findsOneWidget);
      expect(find.text('出示加入码'), findsOneWidget);
      await t.tap(find.text('取消'));
      await t.pumpAndSettle();
      expect(journal.directory, '/private');
      expect(journal.connected, false);
      expect(await Journal.vault.read(key: Journal.credential), isNull);
    },
  );

  test(
    'a dedicated owner can use an empty account without connecting a personal drive',
    () async {
      SharedPreferences.setMockInitialValues({});
      final phone = Journal(await SharedPreferences.getInstance());
      final config = FamilyAccess('布丁', '爸爸', direct: true, grant: grant());
      final saved = FamilyAccess.read(jsonEncode(config));
      expect(saved.owner, isTrue);
      final client = phone.familyClient(saved);
      addTearDown(client.close);
      expect(client.token, token);
      expect(phone.connected, isFalse);
      expect(
        () => phone.familyClient(FamilyAccess('布丁', '爸爸')),
        throwsA(isA<DriveError>()),
      );
      final request = await FamilyPair.start();
      final reply = await FamilyPair.reply(
        request.request,
        saved,
        saved.grant!,
      );
      expect((await request.accept(reply, '妈妈')).owner, isFalse);
    },
  );

  testWidgets(
    'family members have no path selector or invite button, and leaving preserves personal access',
    (t) async {
      final access = FamilyAccess('布丁', '奶奶', grant: grant());
      SharedPreferences.setMockInitialValues({'directory': '/my-photos'});
      FlutterSecureStorage.setMockInitialValues({
        FamilyAccess.storageKey: jsonEncode(access),
        Journal.credential: 'personal',
      });
      final phone = _Phone(await SharedPreferences.getInstance());
      await t.pumpWidget(MaterialApp(home: FamilyPage(phone)));
      await t.pumpAndSettle();
      expect(find.text('分享照片和视频'), findsOneWidget);
      expect(find.text('邀请家人'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('/my-photos'), findsNothing);
      await t.tap(find.byType(PopupMenuButton<int>));
      await t.pumpAndSettle();
      await t.tap(find.text('退出家庭相册'));
      await t.pumpAndSettle();
      await t.tap(find.text('退出'));
      await t.pumpAndSettle();
      expect(await Journal.vault.read(key: FamilyAccess.storageKey), isNull);
      expect(await Journal.vault.read(key: Journal.credential), 'personal');
      expect(phone.directory, '/my-photos');
    },
  );
}
