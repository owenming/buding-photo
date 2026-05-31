import 'dart:async';

import 'package:flutter/material.dart';

import 'baidu_netdisk_client.dart';

void main() {
  runApp(const KidPhotoPlayerApp());
}

class KidPhotoPlayerApp extends StatelessWidget {
  const KidPhotoPlayerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: '宝宝相册',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0F766E)),
      ),
      home: const StartupScreen(),
    );
  }
}

class StartupScreen extends StatefulWidget {
  const StartupScreen({super.key});

  @override
  State<StartupScreen> createState() => _StartupScreenState();
}

class _StartupScreenState extends State<StartupScreen> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 1800), () {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        PageRouteBuilder<void>(
          pageBuilder: (context, animation, secondaryAnimation) {
            return const PhotoPlayerScreen();
          },
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            return FadeTransition(opacity: animation, child: child);
          },
          transitionDuration: const Duration(milliseconds: 520),
        ),
      );
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset('assets/images/startup.jpg', fit: BoxFit.cover),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x33000000),
                  Color(0x00000000),
                  Color(0x99000000),
                ],
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 34),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Spacer(),
                  Text(
                    '宝宝相册',
                    style: Theme.of(context).textTheme.displaySmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    '记录每一次长大',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 18),
                  const SizedBox(
                    width: 34,
                    height: 34,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.6,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ChildPhoto {
  const ChildPhoto({
    required this.title,
    required this.date,
    required this.previewUrl,
    required this.originalUrl,
    required this.note,
  });

  final String title;
  final String date;
  final String previewUrl;
  final String originalUrl;
  final String note;

  String displayUrl({required bool highQuality}) {
    if (highQuality && originalUrl.isNotEmpty) return originalUrl;
    return previewUrl.isNotEmpty ? previewUrl : originalUrl;
  }
}

class PhotoPlayerScreen extends StatefulWidget {
  const PhotoPlayerScreen({super.key});

  @override
  State<PhotoPlayerScreen> createState() => _PhotoPlayerScreenState();
}

class _PhotoPlayerScreenState extends State<PhotoPlayerScreen> {
  static const _photoDirectory = '/我的资源/宝宝照片';

  final _baiduClient = const BaiduNetdiskClient();

  final List<ChildPhoto> _placeholderPhotos = const [
    ChildPhoto(
      title: '正在读取照片',
      date: '宝宝相册',
      previewUrl:
          'https://images.unsplash.com/photo-1503454537195-1dcabb73ffb9?auto=format&fit=crop&w=1400&q=85',
      originalUrl: '',
      note: '正在加载家庭相册',
    ),
  ];

  late List<ChildPhoto> _photos = List.of(_placeholderPhotos);
  Timer? _slideTimer;
  Timer? _chromeTimer;
  int _index = 0;
  bool _playing = true;
  bool _loading = true;
  bool _highQuality = false;
  bool _showChrome = false;
  double _interval = 4;
  String? _lastError;

  @override
  void initState() {
    super.initState();
    _restartTimer();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadPhotos());
  }

  @override
  void dispose() {
    _slideTimer?.cancel();
    _chromeTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadPhotos() async {
    setState(() {
      _loading = true;
      _lastError = null;
    });

    try {
      final baiduPhotos = await _baiduClient.listPhotosRecursively(
        directory: _photoDirectory,
      );
      if (!mounted) return;
      if (baiduPhotos.isEmpty) {
        setState(() => _lastError = '没有读取到照片，请确认目录里有图片文件');
        return;
      }

      setState(() {
        _photos = baiduPhotos
            .map(
              (photo) => ChildPhoto(
                title: photo.title,
                date: photo.date,
                previewUrl: photo.previewUrl,
                originalUrl: photo.originalUrl,
                note: photo.note,
              ),
            )
            .toList();
        _index = 0;
      });
      _restartTimer();
    } catch (error) {
      if (!mounted) return;
      setState(() => _lastError = error.toString());
      _showControlsTemporarily();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _restartTimer() {
    _slideTimer?.cancel();
    if (!_playing || _photos.length < 2) return;
    _slideTimer = Timer.periodic(
      Duration(milliseconds: (_interval * 1000).round()),
      (_) => _goTo((_index + 1) % _photos.length),
    );
  }

  void _goTo(int nextIndex) {
    if (!mounted || _photos.isEmpty) return;
    setState(() => _index = nextIndex.clamp(0, _photos.length - 1));
  }

  void _togglePlay() {
    setState(() => _playing = !_playing);
    _restartTimer();
    _showControlsTemporarily();
  }

  void _showControlsTemporarily() {
    _chromeTimer?.cancel();
    setState(() => _showChrome = true);
    _chromeTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _lastError == null) setState(() => _showChrome = false);
    });
  }

  void _toggleChrome() {
    if (_showChrome) {
      _chromeTimer?.cancel();
      setState(() => _showChrome = false);
    } else {
      _showControlsTemporarily();
    }
  }

  @override
  Widget build(BuildContext context) {
    final photo = _photos[_index];
    final shouldShowChrome = _showChrome || _loading || _lastError != null;

    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _toggleChrome,
        onLongPress: _togglePlay,
        child: Stack(
          fit: StackFit.expand,
          children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 850),
              switchInCurve: Curves.easeOut,
              switchOutCurve: Curves.easeIn,
              child: _PhotoImage(
                key: ValueKey('${_index}_$_highQuality'),
                photo: photo,
                highQuality: _highQuality,
              ),
            ),
            AnimatedOpacity(
              opacity: shouldShowChrome ? 1 : 0,
              duration: const Duration(milliseconds: 240),
              child: IgnorePointer(
                ignoring: !shouldShowChrome,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x99000000),
                        Color(0x00000000),
                        Color(0xB3000000),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
                child: AnimatedOpacity(
                  opacity: shouldShowChrome ? 1 : 0,
                  duration: const Duration(milliseconds: 240),
                  child: IgnorePointer(
                    ignoring: !shouldShowChrome,
                    child: Column(
                      children: [
                        _TopBar(
                          countText: '${_index + 1}/${_photos.length}',
                          loading: _loading,
                          highQuality: _highQuality,
                          onToggleQuality: () {
                            setState(() => _highQuality = !_highQuality);
                            _showControlsTemporarily();
                          },
                          onRefresh: () {
                            _loadPhotos();
                            _showControlsTemporarily();
                          },
                        ),
                        const Spacer(),
                        _FrameControls(
                          playing: _playing,
                          interval: _interval,
                          error: _lastError,
                          onPrevious: () {
                            _goTo(
                              (_index - 1 + _photos.length) % _photos.length,
                            );
                            _showControlsTemporarily();
                          },
                          onNext: () {
                            _goTo((_index + 1) % _photos.length);
                            _showControlsTemporarily();
                          },
                          onToggle: _togglePlay,
                          onIntervalChanged: (value) {
                            setState(() => _interval = value);
                            _restartTimer();
                            _showControlsTemporarily();
                          },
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
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.countText,
    required this.loading,
    required this.highQuality,
    required this.onToggleQuality,
    required this.onRefresh,
  });

  final String countText;
  final bool loading;
  final bool highQuality;
  final VoidCallback onToggleQuality;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Expanded(child: SizedBox()),
        Text(
          countText,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(width: 8),
        IconButton(
          tooltip: highQuality ? '高清模式' : '流畅模式',
          onPressed: onToggleQuality,
          icon: Icon(
            highQuality ? Icons.hd_rounded : Icons.speed_rounded,
            color: Colors.white,
          ),
        ),
        IconButton(
          tooltip: '刷新',
          onPressed: loading ? null : onRefresh,
          icon: loading
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.refresh_rounded, color: Colors.white),
        ),
      ],
    );
  }
}

class _PhotoImage extends StatelessWidget {
  const _PhotoImage({
    super.key,
    required this.photo,
    required this.highQuality,
  });

  final ChildPhoto photo;
  final bool highQuality;

  @override
  Widget build(BuildContext context) {
    final primaryUrl = photo.displayUrl(highQuality: highQuality);
    return Image.network(
      primaryUrl,
      fit: BoxFit.cover,
      headers: highQuality ? const {'User-Agent': 'pan.baidu.com'} : null,
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return const Center(child: CircularProgressIndicator());
      },
      errorBuilder: (context, error, stackTrace) {
        if (highQuality && photo.previewUrl.isNotEmpty) {
          return Image.network(
            photo.previewUrl,
            fit: BoxFit.cover,
            loadingBuilder: (context, child, progress) {
              if (progress == null) return child;
              return const Center(child: CircularProgressIndicator());
            },
            errorBuilder: (context, error, stackTrace) => const _ImageFailure(),
          );
        }
        return const _ImageFailure();
      },
    );
  }
}

class _ImageFailure extends StatelessWidget {
  const _ImageFailure();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: Color(0xFF111827),
      child: Center(
        child: Text('照片加载失败', style: TextStyle(color: Colors.white)),
      ),
    );
  }
}

class _FrameControls extends StatelessWidget {
  const _FrameControls({
    required this.playing,
    required this.interval,
    required this.error,
    required this.onPrevious,
    required this.onNext,
    required this.onToggle,
    required this.onIntervalChanged,
  });

  final bool playing;
  final double interval;
  final String? error;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onToggle;
  final ValueChanged<double> onIntervalChanged;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (error != null) ...[
              Text(
                error!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFFFFC6C2), fontSize: 13),
              ),
              const SizedBox(height: 10),
            ],
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton.filledTonal(
                  tooltip: '上一张',
                  onPressed: onPrevious,
                  icon: const Icon(Icons.skip_previous_rounded),
                ),
                const SizedBox(width: 18),
                SizedBox.square(
                  dimension: 58,
                  child: IconButton.filled(
                    tooltip: playing ? '暂停' : '播放',
                    onPressed: onToggle,
                    iconSize: 34,
                    icon: Icon(
                      playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    ),
                  ),
                ),
                const SizedBox(width: 18),
                IconButton.filledTonal(
                  tooltip: '下一张',
                  onPressed: onNext,
                  icon: const Icon(Icons.skip_next_rounded),
                ),
              ],
            ),
            Row(
              children: [
                const Icon(
                  Icons.timer_outlined,
                  color: Colors.white70,
                  size: 19,
                ),
                Expanded(
                  child: Slider(
                    min: 2,
                    max: 10,
                    divisions: 8,
                    value: interval,
                    label: '${interval.round()}秒',
                    onChanged: onIntervalChanged,
                  ),
                ),
                SizedBox(
                  width: 34,
                  child: Text(
                    '${interval.round()}s',
                    textAlign: TextAlign.right,
                    style: const TextStyle(color: Colors.white70),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
