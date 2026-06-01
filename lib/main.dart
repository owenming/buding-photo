import 'dart:math';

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
      title: '无敌布丁',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF6467F2)),
        scaffoldBackgroundColor: Colors.white,
      ),
      home: const HomeScreen(),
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

  String get albumName {
    final parts = note
        .split('/')
        .where((part) => part.trim().isNotEmpty)
        .toList(growable: false);
    if (parts.length >= 2) return parts[parts.length - 2];
    return '默认相册';
  }

  String displayUrl({required bool highQuality}) {
    if (highQuality && originalUrl.isNotEmpty) return originalUrl;
    return previewUrl.isNotEmpty ? previewUrl : originalUrl;
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const _photoDirectory = '/我的资源/宝宝照片';

  final _baiduClient = const BaiduNetdiskClient();
  var _loading = true;
  String? _error;
  List<ChildPhoto> _photos = const [];
  List<ChildPhoto> _previewPhotos = const [];

  @override
  void initState() {
    super.initState();
    _loadPhotos();
  }

  Future<void> _loadPhotos() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final photos = await _baiduClient.listPhotosRecursively(
        directory: _photoDirectory,
      );
      if (!mounted) return;
      final loadedPhotos = photos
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
      setState(() {
        _photos = loadedPhotos;
        _previewPhotos = _randomPreviewPhotos(loadedPhotos);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _openGallery() {
    if (_loading) return;
    if (_photos.isEmpty) {
      _loadPhotos();
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => PhotoGridScreenWithSorting(photos: _photos),
      ),
    );
  }

  List<ChildPhoto> _randomPreviewPhotos(List<ChildPhoto> photos) {
    final shuffled = [...photos]..shuffle(Random());
    return shuffled.take(6).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 12, 28, 0),
              child: Row(
                children: [
                  const Spacer(),
                  TextButton(
                    onPressed: _openGallery,
                    child: const Text(
                      '完成',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: 24),
                child: Center(
                  child: GestureDetector(
                    onTap: _openGallery,
                    child: Container(
                      width: MediaQuery.sizeOf(context).width * 0.84,
                      constraints: const BoxConstraints(maxWidth: 390),
                      margin: const EdgeInsets.only(bottom: 24),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(34),
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color(0xFFF8FAFF),
                            Color(0xFFEAF1FF),
                            Color(0xFFF7F3FF),
                          ],
                        ),
                        border: Border.all(color: const Color(0xFFE7E9F7)),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x1A6467F2),
                            blurRadius: 30,
                            offset: Offset(0, 18),
                          ),
                        ],
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(28, 34, 28, 28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const _SparkleHeader(),
                            const SizedBox(height: 14),
                            Text(
                              '宝宝照片',
                              style: Theme.of(context).textTheme.displaySmall
                                  ?.copyWith(
                                    color: Colors.black,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0,
                                  ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _loading
                                  ? '正在整理相册，稍等一下'
                                  : _photos.isEmpty
                                  ? '没有读取到照片，点这里重试'
                                  : '轻点进入，先看全部小图',
                              style: const TextStyle(
                                fontSize: 18,
                                color: Color(0xFF1F2937),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 26),
                            _PhonePreview(
                              loading: _loading,
                              error: _error,
                              photos: _previewPhotos,
                            ),
                            const SizedBox(height: 20),
                            Row(
                              children: [
                                Icon(
                                  _loading
                                      ? Icons.sync_rounded
                                      : _photos.isEmpty
                                      ? Icons.refresh_rounded
                                      : Icons.touch_app_rounded,
                                  color: const Color(0xFF6467F2),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _loading
                                        ? '读取中'
                                        : _error != null
                                        ? '读取失败，点击重试'
                                        : '${_photos.length} 张照片已准备好',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Color(0xFF6467F2),
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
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

class _SparkleHeader extends StatelessWidget {
  const _SparkleHeader();

  @override
  Widget build(BuildContext context) {
    return const Row(
      children: [
        Icon(Icons.auto_awesome_rounded, size: 28, color: Colors.black),
        Spacer(),
        Icon(Icons.star_rounded, size: 18, color: Colors.black),
        SizedBox(width: 18),
        Icon(Icons.auto_awesome_rounded, size: 26, color: Colors.black),
      ],
    );
  }
}

class _PhonePreview extends StatelessWidget {
  const _PhonePreview({
    required this.loading,
    required this.error,
    required this.photos,
  });

  final bool loading;
  final String? error;
  final List<ChildPhoto> photos;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 0.64,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.82),
          borderRadius: BorderRadius.circular(34),
          boxShadow: const [
            BoxShadow(
              color: Color(0x1A000000),
              blurRadius: 22,
              offset: Offset(0, 14),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: Container(
            color: const Color(0xFFF4F7FF),
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : error != null
                ? const Center(child: Icon(Icons.refresh_rounded, size: 42))
                : GridView.builder(
                    padding: const EdgeInsets.all(12),
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 10,
                          childAspectRatio: 0.78,
                        ),
                    itemCount: photos.isEmpty ? 4 : photos.length,
                    itemBuilder: (context, index) {
                      if (photos.isEmpty) {
                        return const DecoratedBox(
                          decoration: BoxDecoration(
                            color: Color(0xFFE5EAF7),
                            borderRadius: BorderRadius.all(Radius.circular(14)),
                          ),
                        );
                      }
                      return ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Image.network(
                          photos[index].previewUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) {
                            return const ColoredBox(color: Color(0xFFE5EAF7));
                          },
                        ),
                      );
                    },
                  ),
          ),
        ),
      ),
    );
  }
}

class PhotoGridScreen extends StatelessWidget {
  const PhotoGridScreen({super.key, required this.photos});

  final List<ChildPhoto> photos;

  void _openPhoto(BuildContext context, int index) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) =>
            PhotoGalleryScreen(photos: photos, initialIndex: index),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF7F8FC),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 16, 10),
              child: Row(
                children: [
                  IconButton(
                    tooltip: '返回',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.arrow_back_ios_new_rounded),
                  ),
                  const SizedBox(width: 4),
                  const Text(
                    '全部照片',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
                  ),
                  const Spacer(),
                  Text(
                    '${photos.length} 张',
                    style: const TextStyle(
                      color: Color(0xFF64748B),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                  childAspectRatio: 0.78,
                ),
                itemCount: photos.length,
                itemBuilder: (context, index) {
                  return GestureDetector(
                    onTap: () => _openPhoto(context, index),
                    child: Hero(
                      tag: 'photo-$index',
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.network(
                          photos[index].previewUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) {
                            return const ColoredBox(
                              color: Color(0xFFE5EAF7),
                              child: Icon(Icons.image_not_supported_outlined),
                            );
                          },
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _PhotoGridSortMode { album, time }

class PhotoGridScreenWithSorting extends StatefulWidget {
  const PhotoGridScreenWithSorting({super.key, required this.photos});

  final List<ChildPhoto> photos;

  @override
  State<PhotoGridScreenWithSorting> createState() =>
      _PhotoGridScreenWithSortingState();
}

class _PhotoGridScreenWithSortingState
    extends State<PhotoGridScreenWithSorting> {
  var _sortMode = _PhotoGridSortMode.album;

  List<ChildPhoto> get _sortedPhotos {
    final sorted = [...widget.photos];
    if (_sortMode == _PhotoGridSortMode.album) {
      sorted.sort((a, b) {
        final album = a.albumName.compareTo(b.albumName);
        if (album != 0) return album;
        final date = b.date.compareTo(a.date);
        if (date != 0) return date;
        return a.title.compareTo(b.title);
      });
    } else {
      sorted.sort((a, b) {
        final date = b.date.compareTo(a.date);
        if (date != 0) return date;
        return a.title.compareTo(b.title);
      });
    }
    return sorted;
  }

  void _openPhoto(BuildContext context, int index) {
    final photos = _sortedPhotos;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) =>
            PhotoGalleryScreen(photos: photos, initialIndex: index),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final photos = _sortedPhotos;
    return Scaffold(
      backgroundColor: const Color(0xFFF7F8FC),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 16, 10),
              child: Row(
                children: [
                  IconButton(
                    tooltip: '返回',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.arrow_back_ios_new_rounded),
                  ),
                  const SizedBox(width: 4),
                  const Text(
                    '全部照片',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
                  ),
                  const Spacer(),
                  Text(
                    '${widget.photos.length} 张',
                    style: const TextStyle(
                      color: Color(0xFF64748B),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: SegmentedButton<_PhotoGridSortMode>(
                segments: const [
                  ButtonSegment<_PhotoGridSortMode>(
                    value: _PhotoGridSortMode.album,
                    icon: Icon(Icons.photo_album_rounded),
                    label: Text('按相册'),
                  ),
                  ButtonSegment<_PhotoGridSortMode>(
                    value: _PhotoGridSortMode.time,
                    icon: Icon(Icons.schedule_rounded),
                    label: Text('按时间'),
                  ),
                ],
                selected: {_sortMode},
                onSelectionChanged: (selection) {
                  setState(() => _sortMode = selection.first);
                },
                style: ButtonStyle(
                  minimumSize: WidgetStateProperty.all(
                    const Size.fromHeight(44),
                  ),
                  textStyle: WidgetStateProperty.all(
                    const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ),
            Expanded(
              child: _PhotoGridView(
                photos: photos,
                groupLabel: _sortMode == _PhotoGridSortMode.album
                    ? (photo) => photo.albumName
                    : (photo) => photo.date,
                onOpenPhoto: (index) => _openPhoto(context, index),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PhotoGridView extends StatelessWidget {
  const _PhotoGridView({
    required this.photos,
    required this.groupLabel,
    required this.onOpenPhoto,
  });

  final List<ChildPhoto> photos;
  final String Function(ChildPhoto photo) groupLabel;
  final ValueChanged<int> onOpenPhoto;

  @override
  Widget build(BuildContext context) {
    final groupStarts = <int>[];
    var previousGroup = '';
    for (var index = 0; index < photos.length; index++) {
      final group = groupLabel(photos[index]);
      if (index == 0 || group != previousGroup) groupStarts.add(index);
      previousGroup = group;
    }

    return CustomScrollView(
      slivers: [
        for (var groupIndex = 0; groupIndex < groupStarts.length; groupIndex++)
          ..._buildGroupSlivers(groupStarts, groupIndex),
        const SliverPadding(padding: EdgeInsets.only(bottom: 18)),
      ],
    );
  }

  List<Widget> _buildGroupSlivers(List<int> groupStarts, int groupIndex) {
    final start = groupStarts[groupIndex];
    final end = groupIndex + 1 < groupStarts.length
        ? groupStarts[groupIndex + 1]
        : photos.length;
    final groupPhotos = photos.sublist(start, end);
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, groupIndex == 0 ? 0 : 18, 16, 8),
          child: Text(
            '${groupLabel(photos[start])} · ${groupPhotos.length} 张',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xFF475569),
              fontSize: 16,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverGrid.builder(
          gridDelegate: _gridDelegate,
          itemCount: groupPhotos.length,
          itemBuilder: (context, index) {
            final photoIndex = start + index;
            return _PhotoGridTile(
              photo: photos[photoIndex],
              index: photoIndex,
              onTap: () => onOpenPhoto(photoIndex),
            );
          },
        ),
      ),
    ];
  }

  static const _gridDelegate = SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: 3,
    crossAxisSpacing: 8,
    mainAxisSpacing: 8,
    childAspectRatio: 0.78,
  );
}

class _PhotoGridTile extends StatelessWidget {
  const _PhotoGridTile({
    required this.photo,
    required this.index,
    required this.onTap,
  });

  final ChildPhoto photo;
  final int index;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Hero(
        tag: 'photo-$index',
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.network(
            photo.previewUrl,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) {
              return const ColoredBox(
                color: Color(0xFFE5EAF7),
                child: Icon(Icons.image_not_supported_outlined),
              );
            },
          ),
        ),
      ),
    );
  }
}

class PhotoGalleryScreen extends StatefulWidget {
  const PhotoGalleryScreen({
    super.key,
    required this.photos,
    required this.initialIndex,
  });

  final List<ChildPhoto> photos;
  final int initialIndex;

  @override
  State<PhotoGalleryScreen> createState() => _PhotoGalleryScreenState();
}

class _PhotoGalleryScreenState extends State<PhotoGalleryScreen> {
  late final PageController _pageController;
  late int _index;
  var _highQuality = false;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex.clamp(0, widget.photos.length - 1);
    _pageController = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final photo = widget.photos[_index];
    return Scaffold(
      backgroundColor: const Color(0xFFECE7DD),
      body: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  const Color(0xFFF7F3EA),
                  const Color(0xFFECE7DD),
                  Colors.black.withValues(alpha: 0.18),
                ],
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 118),
              child: Column(
                children: [
                  _GalleryTopBar(
                    indexText: '${_index + 1}/${widget.photos.length}',
                    highQuality: _highQuality,
                    onBack: () => Navigator.of(context).pop(),
                    onToggleQuality: () {
                      setState(() => _highQuality = !_highQuality);
                    },
                  ),
                  const SizedBox(height: 18),
                  Expanded(
                    child: Center(
                      child: _PhotoFrame(
                        child: PageView.builder(
                          controller: _pageController,
                          itemCount: widget.photos.length,
                          onPageChanged: (value) =>
                              setState(() => _index = value),
                          itemBuilder: (context, index) {
                            return AnimatedBuilder(
                              animation: _pageController,
                              builder: (context, child) {
                                var page = _index.toDouble();
                                if (_pageController.hasClients &&
                                    _pageController.position.haveDimensions) {
                                  page = _pageController.page ?? page;
                                }
                                final distance = (page - index).abs().clamp(
                                  0.0,
                                  1.0,
                                );
                                final scale = 1 - distance * 0.08;
                                final opacity = 1 - distance * 0.28;
                                final turn =
                                    (page - index).clamp(-1.0, 1.0) * 0.035;

                                return Opacity(
                                  opacity: opacity,
                                  child: Transform.rotate(
                                    angle: turn,
                                    child: Transform.scale(
                                      scale: scale,
                                      child: child,
                                    ),
                                  ),
                                );
                              },
                              child: Hero(
                                tag: 'photo-$index',
                                child: _PhotoImage(
                                  photo: widget.photos[index],
                                  highQuality: _highQuality,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (DateTime.now().microsecondsSinceEpoch < 0)
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: '返回',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                    const Spacer(),
                    Text(
                      '${_index + 1}/${widget.photos.length}',
                      style: const TextStyle(
                        color: Color(0xFF1F2937),
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    IconButton(
                      tooltip: _highQuality ? '高清模式' : '流畅模式',
                      onPressed: () {
                        setState(() => _highQuality = !_highQuality);
                      },
                      icon: Icon(
                        _highQuality ? Icons.hd_rounded : Icons.speed_rounded,
                        color: const Color(0xFF1F2937),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.82),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0xFFE2D8C8)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: Row(
                      children: [
                        const Icon(Icons.photo_album_rounded, size: 22),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                photo.albumName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w900,
                                  color: Color(0xFF1F2937),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                photo.date,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFF64748B),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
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
        ],
      ),
    );
  }
}

class _GalleryTopBar extends StatelessWidget {
  const _GalleryTopBar({
    required this.indexText,
    required this.highQuality,
    required this.onBack,
    required this.onToggleQuality,
  });

  final String indexText;
  final bool highQuality;
  final VoidCallback onBack;
  final VoidCallback onToggleQuality;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        child: SizedBox(
          height: 52,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: _GalleryTopButton(
                  tooltip: '返回',
                  icon: Icons.arrow_back_ios_new_rounded,
                  onPressed: onBack,
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: const Color(0xFFE2D8C8)),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  child: Text(
                    indexText,
                    style: const TextStyle(
                      color: Color(0xFF1F2937),
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: _GalleryTopButton(
                  tooltip: highQuality ? '高清模式' : '流畅模式',
                  icon: highQuality ? Icons.hd_rounded : Icons.speed_rounded,
                  onPressed: onToggleQuality,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GalleryTopButton extends StatelessWidget {
  const _GalleryTopButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.78),
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xFFE2D8C8)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 12,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon, color: const Color(0xFF1F2937)),
      ),
    );
  }
}

class _PhotoFrame extends StatelessWidget {
  const _PhotoFrame({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 0.78,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFFFFFCF6),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFD6C6AF), width: 2),
          boxShadow: const [
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 30,
              offset: Offset(0, 18),
            ),
          ],
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.black,
            borderRadius: BorderRadius.circular(4),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _PhotoImage extends StatelessWidget {
  const _PhotoImage({required this.photo, required this.highQuality});

  final ChildPhoto photo;
  final bool highQuality;

  @override
  Widget build(BuildContext context) {
    return Image.network(
      photo.displayUrl(highQuality: highQuality),
      fit: BoxFit.contain,
      headers: highQuality ? const {'User-Agent': 'pan.baidu.com'} : null,
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return const Center(child: CircularProgressIndicator());
      },
      errorBuilder: (context, error, stackTrace) {
        if (highQuality && photo.previewUrl.isNotEmpty) {
          return Image.network(photo.previewUrl, fit: BoxFit.contain);
        }
        return const ColoredBox(
          color: Color(0xFF111827),
          child: Center(
            child: Text('照片加载失败', style: TextStyle(color: Colors.white)),
          ),
        );
      },
    );
  }
}
