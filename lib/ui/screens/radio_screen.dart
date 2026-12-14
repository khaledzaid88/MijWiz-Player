import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../audio/audio_handler.dart';
import '../../data/arabic_search.dart';
import '../../radio/radio_store.dart';
import '../../theme/themes.dart';
import '../widgets/artwork.dart';
import '../widgets/common.dart';

/// Plays [station] with the stations in [list] next and previous (car buttons too).
void playStation(BuildContext context, RadioStation station, List<RadioStation> list) {
  final handler = context.read<MijwizAudioHandler>();
  final songs = [for (final s in list) s.toSong()];
  final i = list.indexWhere((s) => s.id == station.id);
  handler.playSongs(songs, startIndex: i < 0 ? 0 : i);
}

const List<String> _cityOrder = [
  'القدس', 'رام الله', 'بيت لحم', 'الخليل', 'نابلس', 'جنين', 'قلقيلية', 'غزة', 'الإذاعة الرسمية',
];

/// Palestinian radio: pinned stations on top in your order, then every station by city.
class RadioScreen extends StatefulWidget {
  const RadioScreen({super.key});

  @override
  State<RadioScreen> createState() => _RadioScreenState();
}

class _RadioScreenState extends State<RadioScreen> {
  String _filter = '';

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final radio = context.watch<RadioStore>();
    final handler = context.read<MijwizAudioHandler>();
    final pinned = radio.pinned;
    var rest = radio.unpinned;
    if (_filter.trim().isNotEmpty) {
      rest = [
        for (final s in radio.stations)
          if (matchScore(_filter, '${s.name} ${s.city} ${s.genre}') > 0) s,
      ];
    }
    final groups = <String, List<RadioStation>>{};
    for (final s in rest) {
      groups.putIfAbsent(s.city.isEmpty ? 'محطات أخرى' : s.city, () => []).add(s);
    }
    final cities = groups.keys.toList()
      ..sort((a, b) {
        int rank(String c) {
          final i = _cityOrder.indexOf(c);
          return i < 0 ? (c == 'محطات أخرى' ? 999 : 500) : i;
        }

        return rank(a).compareTo(rank(b));
      });

    return Scaffold(
      appBar: AppBar(title: const Text('راديو فلسطين')),
      body: StreamBuilder<MediaItem?>(
        stream: handler.mediaItem,
        builder: (context, snap) {
          final playingId = snap.data?.id;
          Widget tile(RadioStation s, {Widget? handle}) => _StationTile(
                station: s,
                playing: playingId == 'radio:${s.id}',
                pinned: radio.isPinned(s.id),
                onTap: () => playStation(context, s, radio.ordered),
                onPin: () => radio.togglePin(s.id),
                handle: handle,
              );

          return ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: TextField(
                  onChanged: (v) => setState(() => _filter = v),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search_rounded),
                    hintText: 'ابحث عن محطة أو مدينة',
                    filled: true,
                    fillColor: t.surface,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
              ),
              if (_filter.trim().isEmpty) ...[
                const SectionHeader('المثبّتة'),
                if (pinned.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Text(
                      'اضغط على الدبوس بجانب أي محطة لتثبيتها هنا في الأعلى، واسحبها لترتيبها.',
                      style: TextStyle(color: t.muted, height: 1.5),
                    ),
                  )
                else
                  ReorderableListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    buildDefaultDragHandles: false,
                    itemCount: pinned.length,
                    onReorder: radio.movePin,
                    itemBuilder: (context, i) => KeyedSubtree(
                      key: ValueKey('pin-${pinned[i].id}'),
                      child: tile(
                        pinned[i],
                        handle: ReorderableDragStartListener(
                          index: i,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Icon(Icons.drag_indicator_rounded, color: t.muted),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
              if (radio.stations.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(child: Text('نحمّل قائمة المحطات…', style: TextStyle(color: t.muted))),
                ),
              for (final c in cities) ...[
                SectionHeader(c),
                for (final s in groups[c]!) tile(s),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _StationTile extends StatelessWidget {
  const _StationTile({
    required this.station,
    required this.playing,
    required this.pinned,
    required this.onTap,
    required this.onPin,
    this.handle,
  });

  final RadioStation station;
  final bool playing;
  final bool pinned;
  final VoidCallback onTap;
  final VoidCallback onPin;
  final Widget? handle;

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    return ListTile(
      onTap: onTap,
      leading: Stack(
        children: [
          Artwork(url: station.logo, size: 48, label: station.name, external: true),
          if (playing)
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(8)),
                child: Icon(Icons.graphic_eq_rounded, color: t.accent),
              ),
            ),
        ],
      ),
      title: Text(
        station.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontWeight: FontWeight.w600, color: playing ? t.accent : null),
      ),
      subtitle: Text(
        [station.subtitle, if (station.genre.isNotEmpty) station.genre].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: t.muted, fontSize: 12.5),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: pinned ? 'إلغاء التثبيت' : 'تثبيت في الأعلى',
            icon: Icon(pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined, color: pinned ? t.accent : t.muted),
            onPressed: onPin,
          ),
          if (handle != null) handle!,
        ],
      ),
    );
  }
}

/// The home screen's radio row: pinned stations first.
class RadioRow extends StatelessWidget {
  const RadioRow({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final radio = context.watch<RadioStore>();
    final list = radio.ordered;
    if (list.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          'راديو فلسطين',
          actionLabel: 'الكل',
          onAction: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const RadioScreen())),
        ),
        SizedBox(
          height: 128,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: list.length > 14 ? 14 : list.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, i) {
              final s = list[i];
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => playStation(context, s, list),
                onLongPress: () {
                  radio.togglePin(s.id);
                  showMessage(context, radio.isPinned(s.id) ? 'ثُبّتت ${s.name} في الأعلى' : 'أُلغي تثبيت ${s.name}');
                },
                child: SizedBox(
                  width: 88,
                  child: Column(
                    children: [
                      Stack(
                        children: [
                          Artwork(url: s.logo, size: 84, radius: 14, label: s.name, external: true),
                          if (radio.isPinned(s.id))
                            PositionedDirectional(
                              top: 4,
                              end: 4,
                              child: Icon(Icons.push_pin_rounded, size: 16, color: t.accent),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(s.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 12.5)),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
