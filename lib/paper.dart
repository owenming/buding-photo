import 'dart:io';
import 'package:flutter/material.dart';
import 'journal.dart';
import 'photo.dart';

const ink = Color(0xff203e1c),
    leaf = Color(0xff426e32),
    cherry = Color(0xffdc4934),
    cream = Color(0xfffffaf2),
    sun = Color(0xfff8ca4d);
const art = 'assets/journal/';
const lift = [
  BoxShadow(color: Color(0x302d1806), blurRadius: 6, offset: Offset(0, 3)),
];
TextStyle pen(
  double size, {
  Color? color,
  FontWeight weight = FontWeight.w700,
}) => TextStyle(
  fontFamily: 'Journal',
  fontSize: size,
  height: 1.25,
  color: color,
  fontWeight: weight,
);

class Paper extends StatelessWidget {
  const Paper(this.child, {super.key, this.grid = false});
  final Widget child;
  final bool grid;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      image: DecorationImage(
        opacity: Theme.of(context).colorScheme.surface == cream
            ? 1
            : Theme.of(context).brightness == Brightness.dark
            ? 0.055
            : .21,
        image: AssetImage('$art${grid ? "grid" : "paper"}.png'),
        fit: BoxFit.none,
        scale: 2,
        repeat: ImageRepeat.repeat,
      ),
    ),
    child: Material(type: MaterialType.transparency, child: child),
  );
}

/// Draw one cell of a photographic or stationery atlas, excluding border pixels.
class Sprite extends StatelessWidget {
  const Sprite(this.asset, this.rect, {super.key, this.fit = BoxFit.contain});
  final String asset;
  final Rect rect;
  final BoxFit fit;
  @override
  Widget build(BuildContext context) => ClipRect(
    child: FittedBox(
      fit: fit,
      child: SizedBox(
        width: rect.width * 1000,
        height: rect.height * 1000,
        child: Stack(
          children: [
            Positioned(
              left: -rect.left * 1000,
              top: -rect.top * 1000,
              width: 1000,
              height: 1000,
              child: Image.asset(
                '$art$asset.png',
                fit: BoxFit.fill,
                excludeFromSemantics: true,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

const _stickers = [
  Rect.fromLTRB(.05, .05, .45, .46),
  Rect.fromLTRB(.51, .18, .98, .35),
  Rect.fromLTRB(.174, .58, .37, .88),
  Rect.fromLTRB(.56, .55, .92, .92),
];
Widget sticker(int id, double width, {double? height}) => IgnorePointer(
  child: SizedBox(
    width: width,
    height: height ?? width,
    child: Sprite('stickers', _stickers[id], fit: BoxFit.fill),
  ),
);
Widget pudding(double width) =>
    Image.asset('${art}pudding.png', width: width, excludeFromSemantics: true);
Widget tape(double width, {int shade = 0, double angle = -.14}) =>
    Transform.rotate(
      angle: angle,
      child: Image.asset(
        '${art}tape.png',
        width: width,
        color: shade == 0
            ? null
            : [sun, const Color(0xffed796f), const Color(0xff8db369)][shade],
        colorBlendMode: BlendMode.color,
        excludeFromSemantics: true,
      ),
    );

Widget marked(
  String title, {
  bool selected = true,
  double width = 126,
  double size = 23,
}) => Stack(
  alignment: Alignment.center,
  children: [
    if (selected) sticker(1, width, height: 38),
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Text(title, style: pen(size, color: selected ? ink : null)),
    ),
  ],
);

class JournalImage extends StatefulWidget {
  const JournalImage(
    this.journal,
    this.photo, {
    super.key,
    this.fit = BoxFit.cover,
    this.hd = false,
    this.full = false,
    this.onFrame,
  });
  final Journal journal;
  final Photo photo;
  final BoxFit fit;
  final bool hd, full;
  final VoidCallback? onFrame;
  @override
  State<JournalImage> createState() => _JournalImageState();
}

class _JournalImageState extends State<JournalImage> {
  Future<File>? file;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didUpdateWidget(JournalImage old) {
    super.didUpdateWidget(old);
    if (old.photo != widget.photo || old.hd != widget.hd) load();
  }

  void load() {
    file = widget.photo.sample == null
        ? widget.journal.preview(widget.photo, widget.hd)
        : null;
  }

  Widget frame(BuildContext context, Widget child, int? index, bool sync) {
    if (index == 0 && widget.onFrame != null) {
      final callback = widget.onFrame!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) callback();
      });
    }
    return child;
  }

  Widget retry() => Center(
    child: IconButton(
      tooltip: '重新加载',
      icon: const Icon(Icons.refresh_rounded),
      onPressed: () => setState(load),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final sample = widget.photo.sample;
    final width = widget.hd
        ? null
        : widget.full
        ? 1240
        : 640;
    if (sample == -1) {
      return Image.asset(
        'assets/images/startup.jpg',
        fit: widget.fit,
        alignment: const Alignment(0, .81),
        cacheWidth: width,
        excludeFromSemantics: true,
      );
    }
    if (sample != null) {
      return Sprite(
        'samples',
        Rect.fromLTWH(
          (sample % 3) / 3 + .002,
          (sample ~/ 3) / 2 + .002,
          1 / 3 - .004,
          .496,
        ),
        fit: widget.fit,
      );
    }
    return FutureBuilder<File>(
      future: file,
      builder: (context, s) {
        if (s.hasError && !widget.hd && widget.photo.video) {
          return const ColoredBox(
            color: Color(0xff304039),
            child: Center(
              child: Icon(Icons.movie_outlined, color: Colors.white54),
            ),
          );
        }
        if (s.hasError) {
          if (widget.hd) {
            return Stack(
              fit: StackFit.expand,
              children: [
                JournalImage(
                  widget.journal,
                  widget.photo,
                  fit: widget.fit,
                  full: true,
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: TextButton(
                    style: TextButton.styleFrom(backgroundColor: cream),
                    onPressed: () => setState(load),
                    child: const Text('原图加载失败，重试'),
                  ),
                ),
              ],
            );
          }
          return retry();
        }
        if (!s.hasData) {
          return const Center(child: CircularProgressIndicator.adaptive());
        }
        return Image.file(
          s.data!,
          frameBuilder: frame,
          fit: widget.fit,
          cacheWidth: width,
          gaplessPlayback: true,
          errorBuilder: (context, error, trace) => retry(),
        );
      },
    );
  }
}
