import 'package:flutter/material.dart';
import 'journal.dart';
import 'photo.dart';
import 'viewer.dart';
import 'paper.dart';

class Timeline extends StatelessWidget {
  const Timeline(this.j, this.photos, {super.key});
  final Journal j;
  final List<Photo> photos;
  @override
  Widget build(BuildContext context) {
    final all = [...photos]..sort(newest);
    final groups = groupBy(all, (p) => p.month);
    final offsets = {for (int i = 0; i < all.length; i++) all[i].id: i};
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        for (final g in groups.entries) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 9),
              child: Text('${g.key} · ${g.value.length} 张', style: pen(19)),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 155,
                crossAxisSpacing: 5,
                mainAxisSpacing: 5,
              ),
              itemCount: g.value.length,
              itemBuilder: (context, i) {
                final p = g.value[i];
                return Semantics(
                  label: '${p.album} ${p.label}',
                  button: true,
                  child: InkWell(
                    onTap: () => view(context, j, all, index: offsets[p.id]!),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(5),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          JournalImage(j, p),
                          if (p.live || p.video)
                            Align(
                              alignment: Alignment.bottomLeft,
                              child: ColoredBox(
                                color: Colors.black54,
                                child: Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: Icon(
                                    p.live
                                        ? Icons.motion_photos_on
                                        : Icons.play_circle_outline,
                                    color: Colors.white,
                                    size: 20,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 30)),
      ],
    );
  }
}
