import 'family_page.dart';
import 'timeline.dart';
export 'timeline.dart';
import 'style.dart';
import 'drive_setup.dart';
import 'growth.dart';
import 'albums.dart';
import 'records.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'journal.dart';
import 'paper.dart';
import 'photo.dart';
import 'settings.dart';
import 'viewer.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final journal = Journal(await SharedPreferences.getInstance());
  runApp(KidPhotoPlayerApp(journal));
  journal.init();
}

class KidPhotoPlayerApp extends StatelessWidget {
  const KidPhotoPlayerApp(this.journal, {super.key});
  final Journal journal;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: journal,
    builder: (context, _) => MaterialApp(
      title: '无敌布丁',
      debugShowCheckedModeBanner: false,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: journalTheme(currentStyle(journal)),
      builder: (context, child) => Gate(journal, child!),
      home: Book(journal),
    ),
  );
}

class Book extends StatefulWidget {
  const Book(this.journal, {super.key});
  final Journal journal;
  @override
  State<Book> createState() => _BookState();
}

class _BookState extends State<Book> {
  int tab = 0;
  Journal get j => widget.journal;
  void settings() =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => Settings(j)));
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: j,
    builder: (context, _) => Scaffold(
      body: Paper(
        grid: tab == 1,
        SafeArea(
          bottom: false,
          child: Column(
            children: [
              if (j.busy) ...[
                const LinearProgressIndicator(minHeight: 3),
                if (j.progress > 0) Text('正在整理 · 已找到 ${j.progress} 项'),
              ],
              if (j.issue != null)
                Material(
                  color: const Color(0xffffedc3),
                  child: ListTile(
                    dense: true,
                    title: Text(j.issue!),
                    onTap: settings,
                    trailing: IconButton(
                      tooltip: '关闭提示',
                      onPressed: () => setState(() => j.issue = null),
                      icon: const Icon(Icons.close),
                    ),
                  ),
                ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: j.refresh,
                  child: IndexedStack(
                    index: tab,
                    children: [
                      Cover(j, settings),
                      Albums(j),
                      Growth(j, key: ObjectKey(j.photos)),
                      Favorites(j, () => setState(() => tab = 1)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          border: Border(top: BorderSide(color: Color(0xffe1d6c4))),
        ),
        child: SafeArea(
          top: false,
          child: Row(
            children: [
              for (int i = 0; i < 4; i++)
                Expanded(
                  child: Semantics(
                    selected: tab == i,
                    button: true,
                    child: InkWell(
                      onTap: () => setState(() => tab = i),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Stack(
                              alignment: Alignment.center,
                              children: [
                                if (tab == i)
                                  Icon(
                                    [
                                      Icons.home_rounded,
                                      Icons.photo_library_rounded,
                                      Icons.auto_stories_rounded,
                                      Icons.favorite_rounded,
                                    ][i],
                                    size: 31,
                                    color: sun,
                                  ),
                                Icon(
                                  [
                                    Icons.home_outlined,
                                    Icons.photo_library_outlined,
                                    Icons.auto_stories_outlined,
                                    Icons.favorite_border_rounded,
                                  ][i],
                                  size: 31,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurface,
                                ),
                              ],
                            ),
                            Text(
                              ['首页', '相册', '成长', '收藏'][i],
                              style: pen(
                                17,
                                color: Theme.of(context).colorScheme.onSurface,
                                weight: tab == i
                                    ? FontWeight.w900
                                    : FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class Cover extends StatefulWidget {
  const Cover(this.j, this.settings, {super.key});
  final Journal j;
  final VoidCallback settings;
  @override
  State<Cover> createState() => _CoverState();
}

class _CoverState extends State<Cover> {
  Journal get j => widget.j;
  VoidCallback get settings => widget.settings;
  final pages = PageController();
  @override
  void dispose() {
    pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final photos = j.photos;
    final now = DateTime.now();
    final start = j.demo || photos.isEmpty
        ? 0
        : (civil(now).millisecondsSinceEpoch ~/ 86400000 * 7919) %
              photos.length;
    final b = j.born;
    final saved = j.prefs.getStringList('playlist');
    final ids = saved == null ? null : {for (final p in photos) p.id: p};
    final playlist = saved == null
        ? photos
        : saved.map((id) => ids![id]).nonNulls.toList();
    final resume = playlist.indexWhere(
      (p) => p.id == j.prefs.getString('resume'),
    );
    final style = currentStyle(j);
    final tracks = j.tracks.entries.toList();
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth.clamp(0.0, 470.0);
        final compact = c.maxHeight < 745;
        final side = (c.maxHeight - (compact ? 455 : 478)).clamp(
          w * .57,
          w * .69,
        );
        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Center(
            child: SizedBox(
              width: w,
              child: Column(
                children: [
                  SizedBox(height: w * (compact ? .039 : .089)),
                  Stack(
                    alignment: Alignment.center,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 51),
                        child: FittedBox(
                          child: Row(
                            children: [
                              const Mascot(),
                              const SizedBox(width: 9),
                              Stack(
                                alignment: Alignment.bottomCenter,
                                children: [
                                  sticker(1, 152, height: 9),
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 5),
                                    child: Text(
                                      '无敌布丁',
                                      style: pen(43, weight: FontWeight.w900),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 12),
                          child: IconButton(
                            tooltip: '设置',
                            onPressed: settings,
                            icon: const Icon(Icons.settings_outlined, size: 30),
                          ),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(greeting(now, b), style: pen(20)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Icon(
                        Icons.favorite_border_rounded,
                        color: cherry,
                        size: 18,
                      ),
                      if (b != null)
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              ' ${age(b, now)} · ${daysFrom(b, now) + 1} 天',
                              style: pen(16),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (photos.isEmpty) ...[
                    if (j.busy) ...[
                      const SizedBox(height: 62),
                      pudding(100),
                      Text(
                        j.connected ? '正在读取网盘照片和视频…' : '正在打开相册…',
                        style: pen(19),
                      ),
                    ] else if (!j.connected) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 42, 24, 0),
                        child: Column(
                          children: [
                            Stack(
                              alignment: Alignment.topCenter,
                              children: [
                                Container(
                                  width: 280,
                                  margin: const EdgeInsets.only(top: 10),
                                  padding: const EdgeInsets.fromLTRB(
                                    18,
                                    32,
                                    18,
                                    24,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.surface,
                                    boxShadow: lift,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Column(
                                    children: [
                                      const Icon(
                                        Icons.cloud_outlined,
                                        size: 54,
                                      ),
                                      const SizedBox(height: 14),
                                      Text(
                                        '这台手机还没连接网盘',
                                        style: pen(20),
                                        textAlign: TextAlign.center,
                                      ),
                                      const SizedBox(height: 12),
                                      const Text(
                                        '在 Mac 上打开「网盘扫码」，点击「显示网盘授权码」。用下方按钮扫码后，照片和视频会自动载入。',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(height: 1.65),
                                      ),
                                    ],
                                  ),
                                ),
                                tape(108),
                              ],
                            ),
                            const SizedBox(height: 26),
                            FilledButton.icon(
                              onPressed: () async {
                                final ok = await Navigator.push<bool>(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        DriveSetup(j, startScan: true),
                                  ),
                                );
                                if (ok == true &&
                                    context.mounted &&
                                    j.driveCount > 0) {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => DriveGallery(j),
                                    ),
                                  );
                                }
                              },
                              icon: const Icon(Icons.qr_code_scanner),
                              label: Text('扫码连接百度网盘', style: pen(18)),
                            ),
                            if (!kIsWeb)
                              TextButton.icon(
                                onPressed: () => openFamily(context, j),
                                icon: const Icon(Icons.family_restroom),
                                label: const Text('打开家庭相册'),
                              ),
                            TextButton(
                              onPressed: settings,
                              child: const Text('更换目录或导入本机照片'),
                            ),
                          ],
                        ),
                      ),
                    ] else ...[
                      const SizedBox(height: 48),
                      const Icon(Icons.folder_open_outlined, size: 48),
                      Text('没有读到照片或视频', style: pen(20)),
                      TextButton(
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => DriveSetup(j)),
                        ),
                        child: const Text('检查授权和目录'),
                      ),
                    ],
                  ] else ...[
                    SizedBox(
                      width: w,
                      height: side + (compact ? 79 : 89),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          if (style >= 2)
                            Positioned.fill(
                              child: Confetti(style, key: ValueKey(style)),
                            ),
                          PageView.builder(
                            controller: pages,
                            itemCount: photos.length,
                            itemBuilder: (context, i) {
                              final index = (start + i) % photos.length;
                              final p = photos[index];
                              return AnimatedBuilder(
                                animation: pages,
                                builder: (context, child) {
                                  final delta =
                                      (pages.hasClients &&
                                              pages
                                                  .position
                                                  .hasContentDimensions
                                          ? pages.page ?? 0
                                          : 0) -
                                      i;
                                  return Transform(
                                    alignment: Alignment.center,
                                    transform: Matrix4.identity()
                                      ..setEntry(3, 2, .001)
                                      ..rotateY(delta * 1.25),
                                    child: child,
                                  );
                                },
                                child: Center(
                                  child: Transform.rotate(
                                    angle: -.065,
                                    child: Material(
                                      color: Colors.white,
                                      elevation: 1,
                                      shadowColor: Colors.brown.shade200,
                                      borderRadius: BorderRadius.circular(5),
                                      child: InkWell(
                                        onTap: () => view(
                                          context,
                                          j,
                                          photos,
                                          index: index,
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.fromLTRB(
                                            12,
                                            12,
                                            12,
                                            0,
                                          ),
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              SizedBox.square(
                                                dimension: side - 14,
                                                child: JournalImage(
                                                  j,
                                                  p,
                                                  full: true,
                                                ),
                                              ),
                                              SizedBox(
                                                width: side - 14,
                                                height: 46,
                                                child: Row(
                                                  mainAxisAlignment:
                                                      MainAxisAlignment.center,
                                                  children: [
                                                    Flexible(
                                                      child: Text(
                                                        p.album,
                                                        style: pen(
                                                          24,
                                                          color: ink,
                                                        ),
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                      ),
                                                    ),
                                                    Heart(j, p),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                          Positioned(
                            top: 10,
                            child: tape(side * .4, angle: -.105),
                          ),
                          Positioned(
                            left: -16,
                            bottom: side * .2,
                            child: sticker(0, w * .3),
                          ),
                          Positioned(
                            right: w * .052,
                            bottom: 9,
                            child: Transform.rotate(
                              angle: .1,
                              child: pudding(w * .19),
                            ),
                          ),
                          Positioned(
                            right: 11,
                            top: 35,
                            child: Transform.flip(
                              flipX: true,
                              child: sticker(2, 25, height: 36),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        sticker(2, 28, height: 38),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(194, 49),
                            backgroundColor: Theme.of(
                              context,
                            ).colorScheme.primary,
                          ),
                          onPressed: () => view(context, j, photos, play: true),
                          icon: const Icon(Icons.play_arrow_rounded, size: 28),
                          label: Text(
                            '播放回忆',
                            style: pen(
                              20,
                              color: Theme.of(context).colorScheme.onPrimary,
                            ),
                          ),
                        ),
                        Transform.flip(
                          flipX: true,
                          child: sticker(2, 28, height: 38),
                        ),
                      ],
                    ),
                    SizedBox(height: compact ? 6 : 14),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: marked('成长足迹', size: 22),
                            ),
                          ),
                          if (resume >= 0)
                            IconButton(
                              tooltip: '继续上次播放',
                              onPressed: () => view(
                                context,
                                j,
                                playlist,
                                play: true,
                                resume: true,
                                index: resume,
                              ),
                              icon: const Icon(Icons.history),
                            ),
                          if (!kIsWeb)
                            Flexible(
                              flex: 2,
                              child: TextButton.icon(
                                icon: const Icon(
                                  Icons.cloud_outlined,
                                  size: 18,
                                ),
                                label: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    j.connected
                                        ? '百度网盘 · ${j.driveCount} 项 ›'
                                        : '连接百度网盘',
                                    style: pen(15),
                                  ),
                                ),
                                onPressed: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => j.driveCount == 0
                                        ? DriveSetup(j)
                                        : DriveGallery(j),
                                  ),
                                ),
                              ),
                            )
                          else if (j.demo)
                            TextButton(
                              onPressed: settings,
                              child: const Text('示例相册'),
                            ),
                        ],
                      ),
                    ),
                    if (tracks.isEmpty)
                      TextButton(
                        onPressed: settings,
                        child: const Text('尚无拍摄日期，去设置查看说明'),
                      )
                    else
                      SizedBox(
                        height: w * .22 + 54,
                        child: ListView.builder(
                          scrollDirection: Axis.horizontal,
                          itemCount: tracks.length,
                          itemBuilder: (context, i) {
                            final entry = tracks[i];
                            return SizedBox(
                              width: w / 3,
                              child: Stack(
                                alignment: Alignment.topCenter,
                                children: [
                                  if (i > 0)
                                    Positioned(
                                      left: -3,
                                      top: w * .1,
                                      child: const Icon(
                                        Icons.more_horiz,
                                        color: leaf,
                                      ),
                                    ),
                                  InkWell(
                                    onTap: () => view(context, j, entry.value),
                                    child: Column(
                                      children: [
                                        Container(
                                          width: w * (compact ? .195 : .21),
                                          height: w * (compact ? .195 : .21),
                                          padding: const EdgeInsets.all(5),
                                          decoration: const BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: Colors.white,
                                            boxShadow: lift,
                                          ),
                                          child: ClipOval(
                                            child: JournalImage(
                                              j,
                                              entry.value.first,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(entry.key, style: pen(18)),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class Albums extends StatefulWidget {
  const Albums(this.j, {super.key});
  final Journal j;
  @override
  State<Albums> createState() => _AlbumsState();
}

class _AlbumsState extends State<Albums> {
  bool time = false, search = false;
  String query = '';
  @override
  Widget build(BuildContext context) {
    final j = widget.j;
    final items = j.photos
        .where(
          (p) =>
              p.folder.toLowerCase().contains(query) ||
              p.label.contains(query) ||
              (j.records['note:${p.id}'] ?? '').toLowerCase().contains(query),
        )
        .toList();
    final groups = groupBy(items, (p) => p.folder);
    final albums = j.folders(groups.keys);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 36, 14, 18),
          child: Row(
            children: [
              if (!search) ...[
                IconButton(
                  tooltip: '多相册混播',
                  onPressed: () => manageAlbums(context, j),
                  icon: const Icon(Icons.playlist_play_rounded, size: 32),
                ),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '我的相册',
                      style: pen(39, weight: FontWeight.w900),
                    ),
                  ),
                ),
              ] else
                Expanded(
                  child: TextField(
                    autofocus: true,
                    decoration: const InputDecoration(hintText: '搜索相册名或日期'),
                    onChanged: (s) =>
                        setState(() => query = s.trim().toLowerCase()),
                  ),
                ),
              if (!kIsWeb && !search)
                IconButton(
                  tooltip: '家庭相册',
                  icon: const Icon(Icons.family_restroom, size: 30),
                  onPressed: () => openFamily(context, j),
                ),
              IconButton(
                tooltip: search ? '关闭搜索' : '搜索',
                onPressed: () => setState(() {
                  search = !search;
                  query = '';
                }),
                icon: Icon(
                  search ? Icons.close : Icons.search_rounded,
                  size: 32,
                ),
              ),
            ],
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Transform.rotate(angle: -.12, child: pudding(56)),
            const SizedBox(width: 6),
            Flexible(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 222),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: BorderRadius.circular(32),
                  border: Border.all(color: const Color(0xffc5bca7)),
                ),
                child: Row(
                  children: [
                    for (final t in [false, true])
                      Expanded(
                        child: Semantics(
                          button: true,
                          selected: time == t,
                          child: InkWell(
                            onTap: () => setState(() => time = t),
                            child: SizedBox(
                              height: 46,
                              child: Center(
                                child: marked(
                                  t ? '时间' : '相册',
                                  selected: time == t,
                                  width: 108,
                                  size: 20,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 22),
            IconButton(
              tooltip: '调整相册顺序',
              onPressed: () => manageAlbums(context, j, sort: true),
              icon: const Icon(Icons.swap_vert_rounded),
            ),
          ],
        ),
        const SizedBox(height: 29),
        Expanded(
          child: items.isEmpty
              ? ListView(
                  children: [
                    Center(
                      child: Text(
                        search ? '没有找到匹配的照片' : '这里还没有照片',
                        style: pen(18),
                      ),
                    ),
                  ],
                )
              : time
              ? Timeline(j, items)
              : GridView.builder(
                  key: const PageStorageKey('albums'),
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(15, 8, 15, 28),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 246,
                    crossAxisSpacing: 18,
                    mainAxisSpacing: 24,
                    childAspectRatio: .74,
                  ),
                  itemCount: albums.length,
                  itemBuilder: (context, i) {
                    final group = groups[albums[i]]!;
                    return InkWell(
                      onLongPress: () => albumActions(context, j, group),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => Scaffold(
                            appBar: AppBar(title: Text(group.first.album)),
                            body: Paper(SafeArea(child: Timeline(j, group))),
                          ),
                        ),
                      ),
                      child: AlbumPrint(j, albumCover(j, group), i, group),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class AlbumPrint extends StatelessWidget {
  const AlbumPrint(this.j, this.p, this.i, this.group, {super.key});
  final List<Photo> group;
  final Journal j;
  final Photo p;
  final int i;
  @override
  Widget build(BuildContext context) {
    final category = RegExp('生[日辰]|周岁').hasMatch(p.album)
        ? 1
        : RegExp('海|游|旅').hasMatch(p.album)
        ? 2
        : RegExp('家|室内').hasMatch(p.album)
        ? 3
        : 0;
    final shade = [0, 1, 2, 1][category];
    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.expand,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Transform.rotate(
            angle: i.isEven ? .072 : -.06,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: [
                  sun,
                  const Color(0xffffc5c0),
                  const Color(0xffa8c788),
                ][shade],
                borderRadius: BorderRadius.circular(5),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Transform.rotate(
            angle: i.isEven ? -.018 : .02,
            child: Container(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(6),
                boxShadow: lift,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: JournalImage(j, p),
                    ),
                  ),
                  SizedBox(
                    height: 38,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: Text(
                            p.album,
                            style: pen(19, color: ink),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          [
                            Icons.eco_outlined,
                            Icons.cake_outlined,
                            Icons.waves,
                            Icons.home_outlined,
                          ][category],
                          color: [
                            leaf,
                            cherry,
                            Colors.teal,
                            Colors.orange,
                          ][category],
                          size: 20,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          top: 13,
          right: 6,
          child: Material(
            color: Colors.black54,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              onTap: () => albumActions(context, j, group),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
                child: Row(
                  children: [
                    if (j.records["pin:${p.folder}"] == "1")
                      const Icon(Icons.push_pin, color: sun, size: 15),
                    Text(
                      '${group.length} 项',
                      style: pen(13, color: Colors.white),
                    ),
                    const Icon(Icons.more_vert, size: 16, color: Colors.white),
                  ],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 12,
          top: 3,
          child: tape(63, shade: [1, 2, 0, 2][category], angle: -.29),
        ),
      ],
    );
  }
}

class Favorites extends StatelessWidget {
  const Favorites(this.j, this.browse, {super.key});
  final Journal j;
  final VoidCallback browse;
  @override
  Widget build(BuildContext context) {
    final likes = j.liked;
    return Column(
      children: [
        const SizedBox(height: 28),
        Text('我的收藏', style: pen(37)),
        const SizedBox(height: 18),
        Expanded(
          child: likes.isEmpty
              ? ListView(
                  children: [
                    const SizedBox(height: 45),
                    Center(child: pudding(105)),
                    const SizedBox(height: 20),
                    Center(child: Text('轻点照片旁的爱心，收藏喜欢的瞬间', style: pen(16))),
                    Center(
                      child: TextButton(
                        onPressed: browse,
                        child: const Text('去看相册'),
                      ),
                    ),
                  ],
                )
              : Column(
                  children: [
                    FilledButton.icon(
                      onPressed: () => view(context, j, likes, play: true),
                      icon: const Icon(Icons.play_arrow),
                      label: Text('播放收藏 · ${likes.length} 张'),
                    ),
                    Expanded(child: Timeline(j, likes)),
                  ],
                ),
        ),
      ],
    );
  }
}

class DriveGallery extends StatefulWidget {
  const DriveGallery(this.j, {super.key});
  final Journal j;
  @override
  State<DriveGallery> createState() => _DriveGalleryState();
}

class _DriveGalleryState extends State<DriveGallery> {
  String selected = '全部';
  Journal get j => widget.j;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: j,
    builder: (context, _) {
      final remote = j.photos.where((p) => p.remote).toList();
      final byKind = groupBy(remote, (p) => p.kind);
      final items = selected == '全部' ? remote : byKind[selected] ?? <Photo>[];
      return Scaffold(
        appBar: AppBar(
          title: Text('百度网盘 · ${j.driveCount} 项', style: pen(21)),
          actions: [
            IconButton(
              tooltip: '网盘目录与授权',
              icon: const Icon(Icons.folder_open_outlined),
              onPressed: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => DriveSetup(j)),
                );
                if (context.mounted && !j.connected) Navigator.pop(context);
              },
            ),
          ],
        ),
        body: Paper(
          SafeArea(
            child: Column(
              children: [
                if (j.busy) const LinearProgressIndicator(),
                if (j.issue != null) Text(j.issue!),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 5, 16, 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      j.busy ? '正在读取 · 已找到 ${j.progress} 项' : j.directory,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 5,
                    children: [
                      for (final kind in ['全部', '照片', '视频', '实况'])
                        ChoiceChip(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          labelPadding: const EdgeInsets.symmetric(
                            horizontal: 5,
                          ),
                          label: Text(
                            kind == '全部'
                                ? kind
                                : '$kind ${byKind[kind]?.length ?? 0}',
                          ),
                          showCheckmark: false,
                          selected: selected == kind,
                          onSelected: (_) => setState(() => selected = kind),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: j.refresh,
                    child: items.isNotEmpty
                        ? Timeline(j, items, key: ValueKey(selected))
                        : ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.all(32),
                            children: [
                              Icon(
                                selected == '视频'
                                    ? Icons.video_library_outlined
                                    : Icons.photo_library_outlined,
                                size: 40,
                              ),
                              const SizedBox(height: 14),
                              Text(
                                j.busy
                                    ? '正在查找$selected…'
                                    : selected == '视频'
                                    ? '此目录下没有独立视频'
                                    : selected == '全部'
                                    ? '此目录下没有照片或视频'
                                    : '此目录下没有$selected',
                                textAlign: TextAlign.center,
                                style: pen(19),
                              ),
                              if (selected == '视频' && byKind.containsKey('实况'))
                                TextButton(
                                  onPressed: () =>
                                      setState(() => selected = '实况'),
                                  child: Text(
                                    '查看 ${byKind['实况']!.length} 张实况照片',
                                  ),
                                ),
                              if (!j.busy)
                                const Text(
                                  '可点右上角的文件夹更换网盘目录。',
                                  textAlign: TextAlign.center,
                                ),
                            ],
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
