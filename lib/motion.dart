import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'journal.dart';
import 'photo.dart';
import 'paper.dart';

class Motion extends StatefulWidget {
  const Motion(
    this.j,
    this.p, {
    required this.play,
    required this.ended,
    required this.still,
    super.key,
  });
  final Journal j;
  final Photo p;
  final bool play;
  final VoidCallback ended;
  final Widget still;
  @override
  State<Motion> createState() => _MotionState();
}

class _MotionState extends State<Motion> {
  VideoPlayerController? controller;
  late final transfers = widget.j.transfersFor(widget.p);
  bool failed = false, done = false, ready = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final file = await widget.j.movie(widget.p);
      if (!mounted) return;
      final c = controller = VideoPlayerController.file(file);
      await c.initialize();
      if (!mounted) return;
      c.addListener(tick);
      if (widget.play) await c.play();
      if (mounted) setState(() => ready = true);
    } catch (_) {
      fail();
    }
  }

  void fail() {
    if (!mounted || failed) return;
    setState(() => failed = true);
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted && widget.play) widget.ended();
    });
  }

  void tick() {
    final value = controller!.value;
    if (value.hasError) {
      fail();
      return;
    }
    if (!done && value.isCompleted) {
      done = true;
      widget.ended();
    }
  }

  @override
  void didUpdateWidget(Motion old) {
    super.didUpdateWidget(old);
    if (old.play == widget.play || !ready) return;
    if (widget.play) {
      done = false;
      controller!.play();
    } else {
      controller!.pause();
    }
  }

  @override
  void dispose() {
    controller?.removeListener(tick);
    controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (failed) {
      return const Center(
        child: ColoredBox(
          color: Colors.black54,
          child: Text('无法播放，请检查网络或视频格式', style: TextStyle(color: Colors.white)),
        ),
      );
    }
    if (!ready) {
      return Stack(
        fit: StackFit.expand,
        children: [
          widget.still,
          Center(
            child: StreamBuilder(
              stream: transfers,
              builder: (context, snapshot) {
                final value = snapshot.data;
                final total = value?.total ?? 0;
                final progress = total > 0
                    ? (value!.bytes / total).clamp(0.0, 1.0)
                    : null;
                final kind = widget.p.live ? '实况' : '视频';
                final text = value == null
                    ? '正在载入$kind…'
                    : progress == 1
                    ? '正在准备播放…'
                    : progress != null
                    ? '下载$kind · ${(progress * 100).floor()}%'
                    : '下载$kind · ${(value.bytes / 1048576).toStringAsFixed(1)} MB';
                return Container(
                  width: 190,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: .72),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding: const EdgeInsets.symmetric(
                    vertical: 15,
                    horizontal: 18,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        text,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 10),
                      LinearProgressIndicator(
                        value: progress == 1 ? null : progress,
                        color: sun,
                        backgroundColor: Colors.white24,
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      );
    }
    return Center(
      child: AspectRatio(
        aspectRatio: controller!.value.aspectRatio,
        child: Stack(
          fit: StackFit.expand,
          children: [
            VideoPlayer(controller!),
            if (!widget.p.live)
              Align(
                alignment: Alignment.bottomCenter,
                child: VideoProgressIndicator(
                  controller!,
                  allowScrubbing: true,
                  colors: const VideoProgressColors(playedColor: sun),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
