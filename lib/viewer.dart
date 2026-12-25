import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as path;
import 'motion.dart';
import 'records.dart';
import 'preferences.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'journal.dart';
import 'photo.dart';
import 'paper.dart';

void view(
  BuildContext context,
  Journal j,
  List<Photo> photos, {
  int index = 0,
  bool play = false,
  bool resume = false,
}) {
  final list = [...photos];
  if (list.isEmpty) return;
  if (play && j.shuffle && !resume) {
    final requested = list[index];
    list.shuffle();
    if (index > 0) index = list.indexOf(requested);
  }
  Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => Viewer(j, list, index, play)),
  ).then((_) {
    if (context.mounted) j.changed();
  });
}

class Heart extends StatelessWidget {
  const Heart(this.j, this.p, {super.key});
  final Journal j;
  final Photo p;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: j,
    builder: (context, _) {
      final on = j.records['favorite:${p.id}'] == '1';
      return IconButton(
        tooltip: on ? '取消收藏' : '收藏照片',
        onPressed: () => j.toggle(p),
        icon: Icon(
          on ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          color: cherry,
          size: 29,
        ),
      );
    },
  );
}

class Viewer extends StatefulWidget {
  const Viewer(this.j, this.photos, this.start, this.auto, {super.key});
  final Journal j;
  final List<Photo> photos;
  final int start;
  final bool auto;
  @override
  State<Viewer> createState() => _ViewerState();
}

class _ViewerState extends State<Viewer> with WidgetsBindingObserver {
  final pagesKey = GlobalKey();
  late int index = widget.start;
  late final pager = PageController(initialPage: index);
  late bool playing = widget.auto;
  bool hd = false, zoomed = false, immersive = false;
  Timer? timer, sleep;
  Journal get j => widget.j;
  final strip = ScrollController();
  int get mode => j.option('mode');
  Photo get photo => widget.photos[index];
  bool locked = false, live = false, startedVideo = false;
  bool savedPlaylist = false;
  Offset? pointer;
  void tune() {
    sleep?.cancel();
    final minutes = j.option('sleep') * 30;
    if (minutes > 0) {
      sleep = Timer(Duration(minutes: minutes), () {
        if (mounted) {
          setState(() {
            locked = false;
            immersive = false;
            setPlayback(false);
          });
        }
      });
    }
  }

  void focusPhoto() {
    if (playing && !j.familyMode) {
      if (!savedPlaylist) {
        savedPlaylist = true;
        j.prefs.setStringList(
          'playlist',
          widget.photos.map((p) => p.id).toList(),
        );
      }
      j.prefs.setString('resume', photo.id);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !strip.hasClients) return;
      final pos = strip.position;
      strip.animateTo(
        (index * 56 + 28 - pos.viewportDimension / 2).clamp(
          0,
          pos.maxScrollExtent,
        ),
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
    if (j.option('preload') == 1 && count > 1) {
      final next = widget.photos[(index + 1) % count];
      if (next.remote && !next.video && !next.live) {
        unawaited(j.file(next, true).then<void>((_) {}).catchError((_) {}));
      }
    }
  }

  Future<void> note() async {
    final key = 'note:${photo.id}';
    String text = j.records[key] ?? '';
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('照片备注'),
        content: TextFormField(
          autofocus: true,
          initialValue: text,
          maxLength: 500,
          maxLines: 4,
          onChanged: (v) => text = v,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (value != null && mounted) {
      j.record(key, value.isEmpty ? null : value);
      setState(() {});
    }
  }

  Future<void> save(Photo p) async {
    String status = '已保存到手机相册';
    Directory? temp;
    try {
      if (p.sample != null) {
        if (p.sample == -1) {
          await Gal.putImageBytes(
            (await rootBundle.load(
              'assets/images/startup.jpg',
            )).buffer.asUint8List(),
            name: 'Buding',
          );
        } else {
          final data = await rootBundle.load('assets/journal/samples.png');
          final codec = await ui.instantiateImageCodec(
            data.buffer.asUint8List(),
          );
          final image = (await codec.getNextFrame()).image;
          final w = image.width ~/ 3, h = image.height ~/ 2;
          final record = ui.PictureRecorder();
          ui.Canvas(record).drawImage(
            image,
            Offset(-1.0 * w * (p.sample! % 3), -1.0 * h * (p.sample! ~/ 3)),
            Paint(),
          );
          final pic = record.endRecording(), frame = await pic.toImage(w, h);
          final bytes = await frame.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          pic.dispose();
          frame.dispose();
          codec.dispose();
          await Gal.putImageBytes(bytes!.buffer.asUint8List(), name: 'Buding');
        }
      } else {
        temp = await (await getTemporaryDirectory()).createTemp('export-');
        final src = p.video ? await j.movie(p) : await j.preview(p, true);
        final ext = p.ext == 'livp' ? path.extension(src.path) : '.${p.ext}';
        final copied = await src.copy(
          '${temp.path}/Buding-${DateTime.now().millisecondsSinceEpoch}$ext',
        );
        if (p.video) {
          await Gal.putVideo(copied.path);
        } else {
          await Gal.putImage(copied.path);
        }
      }
    } catch (_) {
      status = '保存失败，请检查相册权限和网络';
    } finally {
      await temp?.delete(recursive: true);
    }
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(status)));
    }
  }

  Future<void> menu(int i) async {
    if (i == 2) {
      setState(() {
        locked = true;
        immersive = true;
        if (!playing) setPlayback(true);
      });
      return;
    }
    final resume = playing;
    if (playing) setState(() => setPlayback(false));
    switch (i) {
      case 0:
        await note();
      case 1:
        await save(photo);
      case 3:
        await playSettings(context, j);
    }
    if (!mounted) return;
    setState(() {
      if (i == 3) immersive = mode == 1;
      if (resume && i == 3) setPlayback(true);
    });
    focusPhoto();
  }

  void end() {
    if (!mounted) return;
    if (live) {
      setState(() => live = false);
    } else if (playing && count > 1) {
      step(1);
    } else {
      setState(() {
        startedVideo = false;
        setPlayback(false);
      });
    }
  }

  Widget media(int i) {
    final p = widget.photos[i];
    final active = index == i;
    Widget still = JournalImage(
      j,
      p,
      hd: hd || active && zoomed,
      full: true,
      fit: BoxFit.contain,
    );
    if (active && p.video && (startedVideo || playing)) {
      return Motion(j, p, play: playing || live, ended: end, still: still);
    }
    if (p.video || p.live) {
      return GestureDetector(
        onLongPressStart: p.live && active
            ? (_) => setState(() {
                if (playing) setPlayback(false);
                live = true;
              })
            : null,
        onLongPressCancel: p.live && active
            ? () => setState(() => live = false)
            : null,
        onLongPressEnd: p.live && active
            ? (_) => setState(() => live = false)
            : null,
        child: live && p.live && active
            ? Motion(j, p, play: true, ended: end, still: still)
            : Stack(
                fit: StackFit.expand,
                children: [
                  still,
                  Align(
                    alignment: p.live ? Alignment.topLeft : Alignment.center,
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: p.video
                          ? IconButton.filled(
                              tooltip: '播放视频',
                              onPressed: () =>
                                  setState(() => setPlayback(true)),
                              icon: const Icon(Icons.play_arrow),
                            )
                          : ActionChip(
                              avatar: const Icon(Icons.motion_photos_on),
                              label: const Text('播放实况'),
                              onPressed: active
                                  ? () => setState(() {
                                      if (playing) setPlayback(false);
                                      live = true;
                                    })
                                  : null,
                            ),
                    ),
                  ),
                ],
              ),
      );
    }
    if (mode == 2) {
      return ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 22, sigmaY: 22),
              child: JournalImage(j, p),
            ),
            const ColoredBox(color: Colors.black38),
            TweenAnimationBuilder<double>(
              key: ValueKey(playing && active),
              tween: Tween(begin: 1, end: playing && active ? 1.11 : 1),
              duration: Duration(seconds: j.seconds),
              builder: (context, v, child) =>
                  Transform.scale(scale: v, child: child),
              child: still,
            ),
          ],
        ),
      );
    }
    if (mode == 3 && count > 1 && !zoomed) {
      return Column(
        children: [
          Expanded(flex: 3, child: still),
          const SizedBox(height: 7),
          Expanded(
            flex: 2,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (int n = 1; n < count && n <= 2; n++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: JournalImage(j, widget.photos[(i + n) % count]),
                    ),
                  ),
              ],
            ),
          ),
        ],
      );
    }
    return still;
  }

  Widget effect(int i, Widget child) {
    final effect = j.option('effect');
    if (effect == 0 || MediaQuery.disableAnimationsOf(context)) return child;
    return AnimatedBuilder(
      animation: pager,
      child: child,
      builder: (context, child) {
        final delta =
            (pager.hasClients && pager.position.hasContentDimensions
                    ? (pager.page ?? i.toDouble()) - i
                    : 0.0)
                .clamp(-1.0, 1.0);
        if (effect == 1) {
          return Transform.translate(
            offset: Offset(delta * pager.position.viewportDimension, 0),
            child: Opacity(opacity: 1 - delta.abs(), child: child),
          );
        }
        return Transform(
          alignment: Alignment.centerLeft,
          transform: Matrix4.identity()
            ..setEntry(3, 2, .001)
            ..rotateY(-delta * 1.5),
          child: child,
        );
      },
    );
  }

  Widget protect(Widget child) => PopScope(
    canPop: !locked,
    child: Stack(
      fit: StackFit.expand,
      children: [
        Listener(
          onPointerDown: (e) => pointer = e.position,
          onPointerUp: (e) {
            final d = e.position - (pointer ?? e.position);
            if (!locked && !zoomed && d.dy > 120 && d.dx.abs() < 60) {
              Navigator.maybePop(context);
            }
          },
          child: AbsorbPointer(absorbing: locked, child: child),
        ),
        if (locked)
          SafeArea(
            child: Align(
              alignment: Alignment.topRight,
              child: GestureDetector(
                onLongPress: () => setState(() {
                  locked = false;
                  immersive = false;
                }),
                child: const Material(
                  type: MaterialType.transparency,
                  child: Chip(avatar: Icon(Icons.lock), label: Text('长按解锁')),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  int get count => widget.photos.length;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (playing) {
      immersive = mode == 1;
      setPlayback(true);
    } else {
      focusPhoto();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && (playing || live)) {
      locked = false;
      immersive = false;
      setState(() {
        live = false;
        setPlayback(false);
      });
    }
  }

  void schedule() {
    timer?.cancel();
    if (playing && count > 1 && !photo.video) {
      timer = Timer(Duration(seconds: widget.j.seconds), () => step(1));
    }
  }

  void setPlayback(bool value) {
    playing = value;
    if (value) {
      startedVideo = photo.video;
      tune();
      focusPhoto();
    } else {
      sleep?.cancel();
    }
    schedule();
    WakelockPlus.toggle(enable: value).catchError((_) {});
  }

  void step(int dir) {
    if (count == 1 || !pager.hasClients) return;
    final next = (index + dir) % count;
    if ((next - index).abs() > 1 || MediaQuery.disableAnimationsOf(context)) {
      pager.jumpToPage(next);
    } else {
      pager.animateToPage(
        next,
        duration: const Duration(milliseconds: 310),
        curve: Curves.easeInOut,
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    setPlayback(false);
    strip.dispose();
    pager.dispose();
    super.dispose();
  }

  Widget controls(bool dark) {
    final button = IconButton.filled(
      tooltip: playing ? '暂停' : '播放',
      style: IconButton.styleFrom(
        backgroundColor: leaf,
        minimumSize: Size.square(dark ? 48 : 72),
      ),
      onPressed: () => setState(() => setPlayback(!playing)),
      icon: Icon(
        playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
        color: Colors.white,
        size: dark ? 32 : 43,
      ),
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        IconButton.filledTonal(
          tooltip: '上一张',
          onPressed: count == 1 ? null : () => step(-1),
          icon: const Icon(Icons.skip_previous_rounded, size: 30),
          style: IconButton.styleFrom(
            backgroundColor: cream,
            foregroundColor: ink,
          ),
        ),
        Stack(
          clipBehavior: Clip.none,
          children: [
            button,
            if (!dark) ...[
              Positioned(left: -20, top: -5, child: sticker(2, 21, height: 30)),
              Positioned(
                right: -20,
                bottom: -5,
                child: Transform.flip(
                  flipX: true,
                  child: sticker(2, 21, height: 30),
                ),
              ),
            ],
          ],
        ),
        IconButton.filledTonal(
          tooltip: '下一张',
          onPressed: count == 1 ? null : () => step(1),
          icon: const Icon(Icons.skip_next_rounded, size: 30),
          style: IconButton.styleFrom(
            backgroundColor: cream,
            foregroundColor: ink,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final dark = landscape || immersive || mode == 2;
    final p = widget.photos[index];
    final color = dark ? Colors.white : Theme.of(context).colorScheme.onSurface;
    final top = Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        BackButton(color: color),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('${index + 1} / $count', style: pen(21, color: color)),
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (dark) Heart(widget.j, p),
            PopupMenuButton<int>(
              tooltip: '更多操作',
              iconColor: color,
              onSelected: menu,
              itemBuilder: (context) => [
                const PopupMenuItem(value: 0, child: Text('照片备注')),
                if (!kIsWeb)
                  PopupMenuItem(
                    value: 1,
                    child: Text(
                      p.video
                          ? '保存视频'
                          : p.live
                          ? '保存实况静帧'
                          : '保存原图',
                    ),
                  ),
                const PopupMenuItem(value: 2, child: Text('锁定播放')),
                const PopupMenuItem(value: 3, child: Text('播放设置')),
              ],
            ),
            IconButton(
              tooltip: hd ? '切换到流畅' : '查看高清',
              onPressed: () => setState(() => hd = !hd),
              icon: Icon(
                hd ? Icons.hd_rounded : Icons.hd_outlined,
                color: hd ? Colors.orange : color,
                size: 34,
              ),
            ),
          ],
        ),
      ],
    );
    final pages = PageView.builder(
      key: pagesKey,
      controller: pager,
      itemCount: count,
      physics: zoomed ? const NeverScrollableScrollPhysics() : null,
      onPageChanged: (i) {
        setState(() {
          index = i;
          live = false;
          startedVideo = playing && photo.video;
          zoomed = false;
        });
        schedule();
        focusPhoto();
      },
      itemBuilder: (context, i) => effect(
        i,
        _ZoomPhoto(
          key: ValueKey(widget.photos[i].id),
          onZoom: (active) {
            if (i != index || active == zoomed) return;
            setState(() {
              zoomed = active;
              if (active && playing) setPlayback(false);
            });
          },
          onTap: () => setState(() {
            immersive = !immersive;
            zoomed = false;
          }),
          child: media(i),
        ),
      ),
    );
    if (dark) {
      return protect(
        Scaffold(
          backgroundColor: Colors.black,
          body: SafeArea(
            child: Stack(
              fit: StackFit.expand,
              children: [
                pages,
                if (!immersive) ...[
                  Align(
                    alignment: Alignment.topCenter,
                    child: ColoredBox(color: Colors.black45, child: top),
                  ),
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: ColoredBox(
                      color: Colors.black45,
                      child: controls(true),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }
    return protect(
      Scaffold(
        body: Paper(
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
              child: Column(
                children: [
                  top,
                  const SizedBox(height: 4),
                  Expanded(
                    child: Stack(
                      clipBehavior: Clip.none,
                      fit: StackFit.expand,
                      children: [
                        Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(9),
                            boxShadow: lift,
                          ),
                          padding: const EdgeInsets.all(11),
                          child: pages,
                        ),
                        Positioned(
                          right: -11,
                          top: 0,
                          child: IgnorePointer(
                            child: tape(95, shade: 1, angle: .49),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        pudding(53),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                p.album,
                                style: pen(25),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              sticker(1, 106, height: 6),
                              const SizedBox(height: 4),
                              Text(
                                [
                                  p.label,
                                  if (j.born != null && p.date != null)
                                    age(j.born!, p.date!),
                                ].join(' · '),
                                style: pen(15),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        Column(children: [Heart(widget.j, p), sticker(3, 42)]),
                      ],
                    ),
                  ),
                  if (j.records['note:${p.id}'] != null)
                    InkWell(
                      onTap: note,
                      child: Text(
                        j.records['note:${p.id}']!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  SizedBox(
                    height: 52,
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      controller: strip,
                      itemExtent: 56,
                      itemCount: count,
                      itemBuilder: (context, i) => InkWell(
                        onTap: () => pager.jumpToPage(i),
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              width: 2.5,
                              color: index == i
                                  ? Theme.of(context).colorScheme.primary
                                  : Colors.transparent,
                            ),
                          ),
                          child: JournalImage(j, widget.photos[i]),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  controls(false),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ZoomPhoto extends StatefulWidget {
  const _ZoomPhoto({
    super.key,
    required this.onTap,
    required this.onZoom,
    required this.child,
  });
  final VoidCallback onTap;
  final ValueChanged<bool> onZoom;
  final Widget child;
  @override
  State<_ZoomPhoto> createState() => _ZoomPhotoState();
}

class _ZoomPhotoState extends State<_ZoomPhoto> {
  final transform = TransformationController();
  Offset point = Offset.zero;
  bool zoomed = false;
  @override
  void dispose() {
    transform.dispose();
    super.dispose();
  }

  void update() {
    final active = transform.value.getMaxScaleOnAxis() > 1.01;
    if (active != zoomed) {
      setState(() => zoomed = active);
      widget.onZoom(active);
    }
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () {
      transform.value = Matrix4.identity();
      update();
      widget.onTap();
    },
    onDoubleTapDown: (d) => point = d.localPosition,
    onDoubleTap: () {
      transform.value = zoomed
          ? Matrix4.identity()
          : (Matrix4.identity()
              ..translateByDouble(-point.dx, -point.dy, 0, 1)
              ..scaleByDouble(2, 2, 1, 1));
      update();
    },
    child: InteractiveViewer(
      transformationController: transform,
      panEnabled: zoomed,
      maxScale: 5,
      onInteractionUpdate: (_) => update(),
      onInteractionEnd: (_) => update(),
      child: widget.child,
    ),
  );
}
