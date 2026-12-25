import 'dart:io';

import 'package:exif/exif.dart';

String day(DateTime date) =>
    date.toIso8601String().substring(0, 10).replaceAll('-', '.');

/// A stable ID survives sorting, renaming and expiring Baidu download URLs.
class Photo {
  const Photo(
    this.id,
    this.folder,
    this.date, {
    this.sample,
    this.thumb = '',
    this.revision = 0,
    this.ext = 'jpg',
    this.digest = '',
    this.livePair = false,
  });
  final String id, folder, thumb;
  final DateTime? date;
  final int? sample;
  final int revision;
  final String ext, digest;
  final bool livePair;
  bool get video =>
      const {'mp4', 'mov', 'm4v', 'webm', '3gp', 'mkv'}.contains(ext);
  bool get live => ext == 'livp' || livePair;
  String get kind => live
      ? '实况'
      : video
      ? '视频'
      : '照片';
  bool get remote => id.startsWith('drive-');
  String get album => folder.split('/').last;
  String get label => date == null ? '日期未知' : day(date!);
  String get month => date == null ? label : '${date!.year}年${date!.month}月';
  String get fileName => remote ? '$id-$revision' : id;

  // Never persist a signed URL.
  Map<String, dynamic> toJson() => {
    'id': id,
    'folder': folder,
    'date': date?.toIso8601String(),
    'revision': revision,
    'ext': ext,
    'digest': digest,
    'livePair': livePair,
  };
  factory Photo.fromJson(Map<String, dynamic> m) => Photo(
    m['id'],
    m['folder'],
    DateTime.tryParse(m['date'] ?? ''),
    revision: m['revision'] ?? 0,
    ext: m['ext'] ?? 'jpg',
    digest: m['digest'] ?? '',
    livePair: m['livePair'] == true,
  );
}

final samples = [
  Photo('sample-main', '公园散步', DateTime(2026, 11, 2), sample: -1),
  Photo('sample-birthday', '生日快乐', DateTime(2026, 10, 2), sample: 0),
  Photo('sample-beach', '去看海', DateTime(2025, 8, 19), sample: 1),
  Photo('sample-home', '周末在家', DateTime(2025, 6, 13), sample: 2),
  Photo('sample-three', '公园散步', DateTime(2026, 10, 4), sample: 5),
  Photo('sample-one', '生日快乐', DateTime(2024, 10, 2), sample: 4),
  Photo('sample-baby', '周末在家', DateTime(2023, 11, 2), sample: 3),
];

DateTime? filenameDate(String name) {
  final match = RegExp(
    r'(?:^|[^0-9])((?:19|20)\d\d)[-:.\/_]?(\d\d)[-:.\/_]?(\d\d)',
  ).firstMatch(name);
  if (match == null) return null;
  final date = DateTime.parse('${match[1]}-${match[2]}-${match[3]}');
  return date.month == int.parse(match[2]!) && date.day == int.parse(match[3]!)
      ? date
      : null;
}

Future<DateTime?> photoDate(File file, String name) async {
  try {
    final tags = await readExifFromFile(file, details: false);
    final captured = filenameDate(
      tags['EXIF DateTimeOriginal']?.printable ?? '',
    );
    if (captured != null) return captured;
  } catch (_) {
    // Non-JPEG images or files without EXIF can still be imported.
  }
  return filenameDate(name);
}

int newest(Photo a, Photo b) => (b.date?.millisecondsSinceEpoch ?? -1)
    .compareTo(a.date?.millisecondsSinceEpoch ?? -1);

Map<String, List<Photo>> groupBy(
  List<Photo> items,
  String Function(Photo) key,
) {
  final result = <String, List<Photo>>{};
  for (final p in items) {
    (result[key(p)] ??= []).add(p);
  }
  return result;
}

// Show only milestones with evidence, never infer a birthday from import time.
Map<String, List<Photo>> milestones(List<Photo> photos, DateTime? birthday) {
  final sorted = photos.where((p) => p.date != null).toList()
    ..sort((a, b) => newest(b, a));
  if (birthday == null) return groupBy(sorted, (p) => '${p.date!.year}年');
  return groupBy(sorted.where((p) => !p.date!.isBefore(birthday)).toList(), (
    p,
  ) {
    final d = p.date!;
    var months = (d.year - birthday.year) * 12 + d.month - birthday.month;
    if (d.day < birthday.day) months--;
    if (months == 0) return '出生';
    if (months == 1) return '满月';
    if (months < 12) return '$months个月';
    return '${months ~/ 12}岁';
  });
}
