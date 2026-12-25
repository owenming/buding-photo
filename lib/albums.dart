import 'dart:convert';
import 'package:flutter/material.dart';
import 'journal.dart';
import 'photo.dart';
import 'paper.dart';
import 'growth.dart';
import 'viewer.dart';

Photo albumCover(Journal j, List<Photo> group) =>
    group.where((p) => p.id == j.records['cover:${p.folder}']).firstOrNull ??
    group.first;

Future<void> albumActions(
  BuildContext context,
  Journal j,
  List<Photo> group,
) async {
  final folder = group.first.folder;
  final pinned = j.records['pin:$folder'] == '1';
  final action = await showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(group.first.album, style: pen(21)),
          for (final (i, label) in [
            pinned ? '取消置顶' : '置顶相册',
            '选择封面',
            '恢复默认封面',
            '调整相册顺序',
            '播放这本相册',
          ].indexed)
            ListTile(
              title: Text(label),
              leading: Icon(
                [
                  Icons.push_pin_outlined,
                  Icons.photo,
                  Icons.refresh,
                  Icons.reorder,
                  Icons.play_circle,
                ][i],
              ),
              onTap: () => Navigator.pop(c, i),
            ),
        ],
      ),
    ),
  );
  if (!context.mounted) return;
  switch (action) {
    case 0:
      j.record('pin:$folder', pinned ? null : '1');
    case 1:
      final result = await choose(context, j, group, max: 1);
      if (result != null) j.record('cover:$folder', result.first.id);
    case 2:
      j.record('cover:$folder', null);
    case 3:
      manageAlbums(context, j, sort: true);
    case 4:
      view(context, j, group, play: true);
  }
}

Future<void> manageAlbums(
  BuildContext context,
  Journal j, {
  bool sort = false,
}) async {
  final groups = groupBy(j.photos, (p) => p.folder);
  var order = j.folders(groups.keys);
  final selected = <String>{};
  final ok = await Navigator.push<bool>(
    context,
    MaterialPageRoute(
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          Widget tile(int index) {
            final k = order[index], group = groups[k]!;
            return ListTile(
              key: ValueKey(k),
              leading: SizedBox.square(
                dimension: 50,
                child: JournalImage(j, albumCover(j, group)),
              ),
              title: Text(group.first.album),
              subtitle: Text(
                '${group.length} 项${j.records["pin:$k"] == "1" ? " · 已置顶" : ""}',
              ),
              trailing: sort
                  ? ReorderableDragStartListener(
                      index: index,
                      child: const Icon(Icons.drag_handle),
                    )
                  : Checkbox(
                      value: selected.contains(k),
                      onChanged: (_) => update(() {
                        if (!selected.remove(k)) selected.add(k);
                      }),
                    ),
              onTap: sort
                  ? null
                  : () => update(() {
                      if (!selected.remove(k)) selected.add(k);
                    }),
            );
          }

          return Scaffold(
            appBar: AppBar(
              title: Text(sort ? '长按拖动排序' : '多相册混播'),
              actions: [
                TextButton(
                  onPressed: sort || selected.isNotEmpty
                      ? () => Navigator.pop(ctx, true)
                      : null,
                  child: Text(sort ? '保存' : '播放 (${selected.length})'),
                ),
              ],
            ),
            body: Column(
              children: [
                if (sort) const Text('置顶相册始终排在前面'),
                Expanded(
                  child: sort
                      ? ReorderableListView.builder(
                          buildDefaultDragHandles: false,
                          itemCount: order.length,
                          itemBuilder: (_, i) =>
                              ReorderableDelayedDragStartListener(
                                key: ValueKey(order[i]),
                                index: i,
                                child: tile(i),
                              ),
                          onReorderItem: (a, b) => update(() {
                            order.insert(b, order.removeAt(a));
                            order = [
                              for (final pin in [true, false])
                                for (final k in order)
                                  if ((j.records["pin:$k"] == "1") == pin) k,
                            ];
                          }),
                        )
                      : ListView.builder(
                          itemCount: order.length,
                          itemBuilder: (_, i) => tile(i),
                        ),
                ),
              ],
            ),
          );
        },
      ),
    ),
  );
  if (ok != true || !context.mounted) return;
  if (sort) {
    j.record('order', jsonEncode(order));
  } else {
    view(context, j, [
      for (final k in order)
        if (selected.contains(k)) ...groups[k]!,
    ], play: true);
  }
}
