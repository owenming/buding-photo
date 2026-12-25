import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:gal/gal.dart';
import 'journal.dart';
import 'paper.dart';
import 'photo.dart';
import 'records.dart';
import 'viewer.dart';

Future<List<Photo>?> choose(
  BuildContext context,
  Journal j,
  List<Photo> source, {
  int? max,
  List<Photo> initial = const [],
}) {
  final selected = [...initial];
  return Navigator.push(
    context,
    MaterialPageRoute(
      builder: (context) => StatefulBuilder(
        builder: (context, update) => Scaffold(
          appBar: AppBar(
            title: Text(max == 2 ? '选择两张照片' : '选取照片'),
            actions: [
              if (max != 1)
                TextButton(
                  onPressed: max != null && selected.length != max
                      ? null
                      : () => Navigator.pop(context, selected),
                  child: Text('完成 (${selected.length})'),
                ),
            ],
          ),
          body: GridView.builder(
            padding: const EdgeInsets.all(10),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 155,
              mainAxisSpacing: 4,
              crossAxisSpacing: 4,
            ),
            itemCount: source.length,
            itemBuilder: (context, i) {
              final p = source[i];
              final pos = selected.indexOf(p);
              return InkWell(
                onTap: () {
                  if (max == 1) {
                    Navigator.pop(context, [p]);
                    return;
                  }
                  update(() {
                    if (pos >= 0) {
                      selected.remove(p);
                    } else if (max == null || selected.length < max) {
                      selected.add(p);
                    }
                  });
                },
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    JournalImage(j, p),
                    if (pos >= 0)
                      ColoredBox(
                        color: Colors.black38,
                        child: Center(
                          child: CircleAvatar(
                            backgroundColor: sun,
                            child: Text(
                              '${pos + 1}',
                              style: pen(17, color: ink),
                            ),
                          ),
                        ),
                      ),
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: ColoredBox(
                        color: Colors.black54,
                        child: Text(
                          p.label,
                          style: pen(13, color: Colors.white),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    ),
  );
}

class Growth extends StatefulWidget {
  const Growth(this.j, {super.key});
  final Journal j;
  @override
  State<Growth> createState() => _GrowthState();
}

class _GrowthState extends State<Growth> {
  Journal get j => widget.j;
  int tab = 0;
  late DateTime month =
      j.photos
          .map((p) => p.date)
          .nonNulls
          .fold<DateTime?>(
            null,
            (d, t) => d == null || d.isBefore(t) ? t : d,
          ) ??
      DateTime.now();
  DateTime get now => DateTime.now();
  @override
  Widget build(BuildContext context) {
    final past = memories(j.photos, now);
    final events = j.records.events;
    final exact =
        past.isNotEmpty &&
        past.first.date!.month == now.month &&
        past.first.date!.day == now.day;
    return Column(
      children: [
        const SizedBox(height: 24),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            pudding(52),
            const SizedBox(width: 8),
            Text('成长手账', style: pen(32)),
          ],
        ),
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              for (final (i, title) in ['日历', '那年今天', '大事件', '对比'].indexed)
                Expanded(
                  child: InkWell(
                    onTap: () => setState(() => tab = i),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: marked(
                        title,
                        selected: tab == i,
                        size: 18,
                        width: 82,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(17, 0, 17, 24),
            key: ValueKey(tab),
            children: [
              if (tab == 0) ...calendar(),
              if (tab == 1) ...[
                Text(
                  exact
                      ? '今天的旧照片'
                      : past.isEmpty
                      ? '前后七天还没有往年照片'
                      : '往年这几天',
                  style: pen(22),
                ),
                const SizedBox(height: 14),
                for (final p in past)
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () =>
                          view(context, j, past, index: past.indexOf(p)),
                      child: Column(
                        children: [
                          AspectRatio(
                            aspectRatio: 1.28,
                            child: JournalImage(j, p, full: true),
                          ),
                          ListTile(
                            title: Text(p.album),
                            subtitle: Text(p.label),
                            trailing: Heart(j, p),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (past.isEmpty) ...[
                  pudding(100),
                  const Center(child: Text('先翻翻其他月份的成长足迹吧')),
                  TextButton(
                    onPressed: () => setState(() => tab = 0),
                    child: const Text('查看成长日历'),
                  ),
                ],
                if (past.isNotEmpty)
                  FilledButton.icon(
                    onPressed: () => view(context, j, past, play: true),
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('播放那年今天'),
                  ),
              ],
              if (tab == 2) ...[
                FilledButton.icon(
                  onPressed: () => edit(),
                  icon: const Icon(Icons.add),
                  label: const Text('记录大事件'),
                ),
                if (events.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(26),
                    child: Text(
                      '第一次翻身、第一次叫妈妈……\n把值得记住的日子和照片留在这里。',
                      textAlign: TextAlign.center,
                    ),
                  ),
                for (final m in events) eventCard(m),
              ],
              if (tab == 3) ...[
                Text('小时候和现在', style: pen(24)),
                const SizedBox(height: 10),
                const Text('选两张不同时间的照片，可以并排看，也可以拖动分隔线对比。'),
                const SizedBox(height: 20),
                if (j.photos.length >= 2)
                  Compare(j, key: ObjectKey(j.photos))
                else
                  const Text('请先导入至少两张照片'),
              ],
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> calendar() {
    final start = DateTime(month.year, month.month);
    final end = DateTime(month.year, month.month + 1, 0).day;
    final groups = groupBy(
      j.photos
          .where(
            (p) => p.date?.year == month.year && p.date?.month == month.month,
          )
          .toList(),
      (p) => p.label,
    );
    final marks = j.records.events.map((m) => day(m.date)).toSet();
    final months =
        j.photos
            .map((p) => p.date)
            .nonNulls
            .map((d) => DateTime(d.year, d.month))
            .toSet()
          ..add(DateTime(now.year, now.month));
    return [
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            tooltip: '上个月',
            onPressed: () =>
                setState(() => month = DateTime(month.year, month.month - 1)),
            icon: const Icon(Icons.chevron_left),
          ),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: TextButton(
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: start,
                    firstDate: DateTime(1800),
                    lastDate: DateTime(2200),
                  );
                  if (picked != null && mounted) setState(() => month = picked);
                },
                child: Text('${month.year} 年 ${month.month} 月', style: pen(21)),
              ),
            ),
          ),
          IconButton(
            tooltip: '下个月',
            onPressed: () =>
                setState(() => month = DateTime(month.year, month.month + 1)),
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
      Row(
        children: [
          for (final c in '一二三四五六日'.split(''))
            Expanded(child: Center(child: Text(c))),
        ],
      ),
      GridView.count(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: 7,
        mainAxisSpacing: 5,
        crossAxisSpacing: 4,
        padding: const EdgeInsets.symmetric(vertical: 12),
        children: [
          for (int i = 1; i < start.weekday; i++) const SizedBox(),
          for (int i = 1; i <= end; i++)
            cell(DateTime(month.year, month.month, i), groups, marks),
        ],
      ),
      Text('${groups.length} 天有照片 · 点击缩略图查看当天', style: pen(16)),
      const SizedBox(height: 10),
      Wrap(
        spacing: 6,
        children: [
          for (final d
              in (months.toList()..sort((a, b) => b.compareTo(a))).take(12))
            ChoiceChip(
              label: Text(
                DateUtils.isSameMonth(d, now) ? '本月' : '${d.year}.${d.month}',
              ),
              selected: DateUtils.isSameMonth(month, d),
              onSelected: (_) => setState(() => month = d),
            ),
        ],
      ),
    ];
  }

  Widget cell(DateTime d, Map<String, List<Photo>> groups, Set<String> marks) {
    final items = groups[day(d)];
    final special = marks.contains(day(d));
    return InkWell(
      onTap: items != null
          ? () => view(context, j, items)
          : special
          ? () => setState(() => tab = 2)
          : null,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(9),
          color: DateUtils.isSameDay(now, d)
              ? sun
              : Theme.of(context).colorScheme.surfaceContainer,
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (items != null) ...[
              JournalImage(j, items.first),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Colors.black54],
                  ),
                ),
              ),
            ],
            Align(
              alignment: items == null
                  ? Alignment.center
                  : Alignment.bottomCenter,
              child: Text(
                '${d.day}',
                style: pen(
                  15,
                  color: items != null
                      ? Colors.white
                      : DateUtils.isSameDay(now, d)
                      ? ink
                      : null,
                ),
              ),
            ),
            if (special)
              const Align(
                alignment: Alignment.topRight,
                child: Icon(Icons.star, color: sun, size: 14),
              ),
          ],
        ),
      ),
    );
  }

  List<Photo> resolve(Moment m) {
    final byId = {for (final p in j.photos) p.id: p};
    return m.photos.map((id) => byId[id]).nonNulls.toList();
  }

  Widget eventCard(Moment m) {
    final items = resolve(m);
    return Card(
      margin: const EdgeInsets.only(top: 16),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.star, color: sun),
                Text(day(m.date)),
                const Spacer(),
                IconButton(
                  onPressed: () => edit(m),
                  tooltip: '编辑大事件',
                  icon: const Icon(Icons.edit_outlined),
                ),
              ],
            ),
            Text(m.title, style: pen(22)),
            if (m.text.isNotEmpty) Text(m.text),
            if (items.length < m.photos.length) const Text('部分照片还未导入本机'),
            if (items.isNotEmpty)
              SizedBox(
                height: 110,
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  itemCount: items.length,
                  itemBuilder: (context, i) => Padding(
                    padding: const EdgeInsets.only(top: 8, right: 6),
                    child: InkWell(
                      onTap: () => view(context, j, items, index: i),
                      child: SizedBox(
                        width: 102,
                        child: JournalImage(j, items[i]),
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

  Future<void> edit([Moment? m]) async {
    var title = m?.title ?? '', note = m?.text ?? '';
    var date = m?.date ?? DateTime.now();
    var photos = m == null ? <Photo>[] : resolve(m);
    final missing =
        m?.photos.where((id) => !j.photos.any((p) => p.id == id)).toList() ??
        [];
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: Text(m == null ? '记录大事件' : '编辑大事件'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                initialValue: title,
                maxLength: 36,
                decoration: const InputDecoration(labelText: '事件名称'),
                onChanged: (v) => update(() => title = v.trim()),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(day(date)),
                trailing: const Icon(Icons.calendar_month),
                onTap: () async {
                  final d = await showDatePicker(
                    context: ctx,
                    initialDate: date,
                    firstDate: DateTime(1800),
                    lastDate: DateTime(2200),
                  );
                  if (d != null && ctx.mounted) update(() => date = d);
                },
              ),
              TextFormField(
                initialValue: note,
                maxLines: 3,
                maxLength: 800,
                decoration: const InputDecoration(labelText: '当时的故事'),
                onChanged: (v) => note = v,
              ),
              TextButton.icon(
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: Text('关联照片 · ${photos.length} 张'),
                onPressed: () async {
                  final result = await choose(
                    ctx,
                    j,
                    j.photos,
                    initial: photos,
                  );
                  if (result != null && ctx.mounted) {
                    update(() => photos = result);
                  }
                },
              ),
            ],
          ),
          actions: [
            if (m != null)
              TextButton(
                onPressed: () async {
                  final confirmed = await showDialog<bool>(
                    context: ctx,
                    builder: (c) => AlertDialog(
                      title: const Text('删除这条记录？'),
                      content: const Text('关联照片会保留。'),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(c),
                          child: const Text('取消'),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(c, true),
                          child: const Text('确认删除'),
                        ),
                      ],
                    ),
                  );
                  if (confirmed == true && ctx.mounted) {
                    Navigator.pop(ctx, false);
                  }
                },
                child: const Text('删除'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: title.isEmpty ? null : () => Navigator.pop(ctx, true),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    if (result == null) return;
    final id = m?.id ?? DateTime.now().microsecondsSinceEpoch.toString();
    j.record(
      'event:$id',
      result
          ? jsonEncode(
              Moment(id, title, date, note, [
                ...photos.map((p) => p.id),
                ...missing,
              ]),
            )
          : null,
    );
  }
}

class Compare extends StatefulWidget {
  const Compare(this.j, {super.key});
  final Journal j;
  @override
  State<Compare> createState() => _CompareState();
}

class _CompareState extends State<Compare> {
  late List<Photo> pair = [widget.j.photos.last, widget.j.photos.first];
  bool split = false, saving = false;
  double pos = .5;
  final capture = GlobalKey();
  final loaded = <String>{};
  Future<void> save() async {
    setState(() => saving = true);
    var message = '已将对比图保存到手机相册';
    try {
      final boundary =
          capture.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(
        pixelRatio: 1800 / boundary.size.width,
      );
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      await Gal.putImageBytes(
        png!.buffer.asUint8List(),
        name: 'Buding-${DateTime.now().millisecondsSinceEpoch}',
      );
    } catch (_) {
      message = '未能保存，请检查照片权限';
    }
    if (mounted) {
      setState(() => saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final photos = pair
        .map(
          (p) => JournalImage(
            widget.j,
            p,
            key: ValueKey(p.id),
            full: true,
            hd: true,
            onFrame: () {
              if (mounted && loaded.add(p.id)) setState(() {});
            },
          ),
        )
        .toList();
    return Column(
      children: [
        RepaintBoundary(
          key: capture,
          child: Container(
            color: Colors.white,
            padding: const EdgeInsets.all(9),
            child: Column(
              children: [
                AspectRatio(
                  aspectRatio: split ? 1 : 1.22,
                  child: !split
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: photos.first),
                            const SizedBox(width: 5),
                            Expanded(child: photos.last),
                          ],
                        )
                      : LayoutBuilder(
                          builder: (context, c) => GestureDetector(
                            onHorizontalDragUpdate: (d) => setState(
                              () => pos = (d.localPosition.dx / c.maxWidth)
                                  .clamp(.04, .96),
                            ),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                photos.last,
                                ClipRect(
                                  clipper: _Slice(pos),
                                  child: photos.first,
                                ),
                                Positioned(
                                  left: c.maxWidth * pos - 1,
                                  top: 0,
                                  bottom: 0,
                                  width: 2,
                                  child: const ColoredBox(color: Colors.white),
                                ),
                                Positioned(
                                  left: c.maxWidth * pos - 14,
                                  top: c.maxHeight * .5 - 14,
                                  child: const CircleAvatar(
                                    backgroundColor: Colors.white,
                                    radius: 14,
                                    child: Icon(
                                      Icons.swap_horiz_rounded,
                                      color: ink,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    for (final p in pair)
                      Text(p.label, style: pen(16, color: ink)),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('并排')),
            ButtonSegment(value: true, label: Text('滑动对比')),
          ],
          selected: {split},
          onSelectionChanged: (v) => setState(() => split = v.first),
        ),
        Wrap(
          spacing: 12,
          children: [
            TextButton(
              onPressed: () async {
                final result = await choose(
                  context,
                  widget.j,
                  widget.j.photos,
                  max: 2,
                );
                if (result != null && mounted) {
                  setState(() {
                    loaded.retainAll(result.map((p) => p.id));
                    pair = result;
                  });
                }
              },
              child: const Text('重选照片'),
            ),
            if (!kIsWeb)
              FilledButton(
                onPressed:
                    saving ||
                        !pair.every(
                          (p) => p.sample != null || loaded.contains(p.id),
                        )
                    ? null
                    : save,
                child: const Text('保存对比图'),
              ),
          ],
        ),
      ],
    );
  }
}

class _Slice extends CustomClipper<Rect> {
  _Slice(this.pos);
  final double pos;
  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * pos, size.height);
  @override
  bool shouldReclip(_Slice old) => old.pos != pos;
}
