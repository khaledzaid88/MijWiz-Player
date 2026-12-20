import 'dart:math';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../audio/audio_handler.dart';
import '../../catalog/catalog_store.dart';
import '../../catalog/taxonomy.dart';
import '../../data/arabic_search.dart';
import '../../data/catalog_api.dart';
import '../../data/download_store.dart';
import '../../data/library_store.dart';
import '../../data/models.dart';
import '../../discover/clip_player.dart';
import '../../theme/themes.dart';
import '../widgets/artwork.dart';
import '../widgets/common.dart';
import '../widgets/mini_player.dart';

/// «احزر الأغنية»: a few seconds of a song, four names, pick the right one.
/// Ten rounds from a theme: your favourites, the classics, a mood or an era.
class QuizScreen extends StatefulWidget {
  const QuizScreen({super.key});

  @override
  State<QuizScreen> createState() => _QuizScreenState();
}

class _Round {
  _Round(this.answer, this.options);
  final Song answer;
  final List<Song> options;
}

class _QuizScreenState extends State<QuizScreen> with HidesMiniPlayer {
  static const _rounds = 10;
  late final ClipPlayer _clip;
  final _rnd = Random();
  String? _theme; // null: choosing
  List<_Round> _game = const [];
  int _at = 0;
  int _score = 0;
  String? _picked;
  bool _loading = false;
  bool _failed = false;

  static const _themes = <(String, String, IconData)>[
    ('liked', 'من مفضلتك', Icons.favorite),
    ('c:top', 'الأكثر استماعاً', Icons.leaderboard),
    ('e:golden', 'الزمن الجميل', Icons.radio),
    ('s:tarab', 'طرب أصيل', Icons.music_note),
    ('e:90s', 'التسعينات', Icons.history),
    ('m:wedding', 'أعراس وأفراح', Icons.celebration),
    ('r:lev', 'شامي', Icons.location_on),
    ('r:eg', 'مصري', Icons.location_on),
  ];

  @override
  void initState() {
    super.initState();
    _clip = ClipPlayer(context.read<CatalogApi>(), context.read<DownloadStore>());
    final handler = context.read<MijwizAudioHandler>();
    if (handler.playbackState.value.playing) handler.pause();
  }

  @override
  void dispose() {
    _clip.dispose();
    super.dispose();
  }

  /// The songs to ask about: a theme, one singer ("singer:<id>") or the
  /// albums of one year ("year:<y>").
  Future<List<Song>> _pool(String theme) async {
    final catalog = context.read<CatalogStore>();
    final library = context.read<LibraryStore>();
    List<Song> list;
    if (theme == 'liked') {
      list = List.of(library.liked);
    } else if (theme.startsWith('singer:')) {
      final id = theme.substring(7);
      list = [
        for (final sid in catalog.songIdsOfSinger(id))
          if (catalog.songById(sid) case final s?) s
      ]..sort((a, b) => (b.listens ?? 0).compareTo(a.listens ?? 0));
      list = list.take(300).toList();
    } else if (theme.startsWith('year:')) {
      list = await _yearSongs(int.parse(theme.substring(5)));
    } else if (theme.startsWith('c:')) {
      list = catalog.songsFor(theme).take(300).toList();
    } else {
      list = catalog.songsInTag(theme)..sort((a, b) => (b.listens ?? 0).compareTo(a.listens ?? 0));
      list = list.take(300).toList(); // well-known songs make a fair game
    }
    final seen = <String>{};
    return [for (final s in list) if (seen.add(s.title.trim())) s];
  }

  /// Songs from a dozen albums released in [year] (album pages, a few at a time).
  Future<List<Song>> _yearSongs(int year) async {
    final api = context.read<CatalogApi>();
    final albums = (await api.albumsOfYear(year))..shuffle(_rnd);
    final out = <Song>[];
    final pick = albums.take(12).toList();
    for (var i = 0; i < pick.length; i += 4) {
      final batch = await Future.wait([
        for (final a in pick.skip(i).take(4))
          api.album(a.id).then((d) => d.songs).catchError((_) => const <Song>[]),
      ]);
      for (final songs in batch) {
        out.addAll(songs);
      }
      if (out.length >= 60) break;
    }
    return out;
  }

  bool _preparing = false;
  String _themeLabel = '';

  Future<void> _start(String theme, [String? label]) async {
    if (_preparing) return;
    setState(() => _preparing = true);
    List<Song> pool;
    try {
      pool = (await _pool(theme))..shuffle(_rnd);
    } catch (_) {
      pool = const [];
    }
    if (!mounted) return;
    setState(() => _preparing = false);
    if (pool.length < 8) {
      showMessage(context, 'ما في أغاني كفاية بهالموضوع');
      return;
    }
    final game = <_Round>[];
    for (var i = 0; i < _rounds && i < pool.length; i++) {
      final answer = pool[i];
      final others = pool.where((s) => s.id != answer.id && s.title.trim() != answer.title.trim()).toList()..shuffle(_rnd);
      final options = [answer, ...others.take(3)]..shuffle(_rnd);
      game.add(_Round(answer, options));
    }
    setState(() {
      _theme = theme;
      if (label != null) _themeLabel = label;
      _game = game;
      _at = 0;
      _score = 0;
      _picked = null;
    });
    _playRound();
  }

  /// Choose a singer (with enough songs for a game).
  Future<void> _chooseSinger() async {
    final catalog = context.read<CatalogStore>();
    final picked = await showModalBottomSheet<(String, String)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => _SingerPicker(catalog: catalog),
    );
    if (picked != null) await _start('singer:${picked.$1}', picked.$2);
  }

  /// Choose a year (songs from that year's albums).
  Future<void> _chooseYear() async {
    final years = await context.read<CatalogApi>().albumYears();
    if (!mounted) return;
    final y = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('أغاني من ألبومات سنة…', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            Flexible(
              child: SingleChildScrollView(
                child: Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final y in years) ActionChip(label: Text('$y'), onPressed: () => Navigator.pop(ctx, y)),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
    if (y != null) await _start('year:$y', 'سنة $y');
  }

  Future<void> _playRound() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    final ok = await _clip.play(_game[_at].answer,
        at: 0.25 + _rnd.nextDouble() * 0.3, length: const Duration(seconds: 10), loop: true);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _failed = !ok;
    });
  }

  void _pick(Song s) {
    if (_picked != null) return;
    setState(() {
      _picked = s.id;
      if (s.id == _game[_at].answer.id) _score++;
    });
  }

  void _next() {
    if (_at + 1 >= _game.length) {
      _clip.stop();
      setState(() => _at = _game.length);
      return;
    }
    setState(() {
      _at++;
      _picked = null;
    });
    _playRound();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    if (_theme == null) {
      final hasLiked = context.read<LibraryStore>().liked.length >= 8;
      return PageScaffold(
        title: 'احزر الأغنية',
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Text('بنشغّل كم ثانية من أغنية، وإنت بتختار اسمها من 4. عشر جولات.',
              style: TextStyle(color: t.muted)),
          const SizedBox(height: 16),
          if (_preparing)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Row(children: [
                SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                SizedBox(width: 10),
                Text('عم نجهّز الأغاني…'),
              ]),
            ),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                icon: const Icon(Icons.mic_external_on),
                label: const Text('مطرب معيّن'),
                onPressed: _preparing ? null : _chooseSinger,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                icon: const Icon(Icons.calendar_month),
                label: const Text('سنة معيّنة'),
                onPressed: _preparing ? null : _chooseYear,
              ),
            ),
          ]),
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 2.6,
            children: [
              for (final th in _themes)
                if (th.$1 != 'liked' || hasLiked)
                  Material(
                    color: categoryByTag(th.$1)?.color ?? t.accent,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: _preparing ? null : () => _start(th.$1, th.$2),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Row(children: [
                          Icon(th.$3, color: Colors.white),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(th.$2,
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                          ),
                        ]),
                      ),
                    ),
                  ),
            ],
          ),
        ]),
      );
    }
    if (_at >= _game.length) {
      return PageScaffold(
        title: 'احزر الأغنية',
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.emoji_events_outlined, size: 72, color: t.accent),
              const SizedBox(height: 12),
              Text('$_score من ${_game.length}', style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800)),
              if (_themeLabel.isNotEmpty) Text(_themeLabel, style: TextStyle(color: t.muted)),
              const SizedBox(height: 6),
              Text(
                  _score >= 8
                      ? 'سمّيع من الدرجة الأولى!'
                      : _score >= 5
                          ? 'مش بطّال أبداً'
                          : 'بدها كم سهرة كمان',
                  style: TextStyle(color: t.muted, fontSize: 16)),
              const SizedBox(height: 24),
              FilledButton(onPressed: () => _start(_theme!), child: const Text('العب مرة ثانية')),
              TextButton(onPressed: () => setState(() => _theme = null), child: const Text('موضوع ثاني')),
            ]),
          ),
        ),
      );
    }
    final r = _game[_at];
    final catalog = context.read<CatalogStore>();
    return PageScaffold(
      title: '${_themeLabel.isEmpty ? '' : '$_themeLabel · '}${_at + 1}/${_game.length} · $_score نقطة',
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Center(
          child: _picked == null
              ? Container(
                  width: 180,
                  height: 180,
                  decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(20)),
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : Icon(_failed ? Icons.wifi_off : Icons.graphic_eq, size: 80, color: t.accent),
                )
              : Artwork(url: catalog.imageForSong(r.answer), size: 180, radius: 20),
        ),
        const SizedBox(height: 10),
        Center(
          child: Text(
              _failed ? 'ما قدرنا نشغلها' : (_picked == null ? 'شو اسم هالأغنية؟' : r.answer.singer),
              style: TextStyle(color: t.muted)),
        ),
        const SizedBox(height: 16),
        for (final o in r.options)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: _picked == null
                  ? t.surface
                  : o.id == r.answer.id
                      ? Colors.green.shade600
                      : o.id == _picked
                          ? Colors.red.shade600
                          : t.surface,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: _failed ? null : () => _pick(o),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  child: Text(o.title,
                      style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: _picked != null && (o.id == r.answer.id || o.id == _picked) ? Colors.white : t.text)),
                ),
              ),
            ),
          ),
        const SizedBox(height: 8),
        if (_picked != null || _failed)
          FilledButton(
            onPressed: _next,
            child: Text(_at + 1 >= _game.length ? 'النتيجة' : 'التالي'),
          ),
      ]),
    );
  }
}

/// Search a singer for the quiz; only singers with enough songs are offered.
class _SingerPicker extends StatefulWidget {
  const _SingerPicker({required this.catalog});

  final CatalogStore catalog;

  @override
  State<_SingerPicker> createState() => _SingerPickerState();
}

class _SingerPickerState extends State<_SingerPicker> {
  String _q = '';
  late final List<(String, String, int)> _all = [
    for (final s in widget.catalog.singers.values)
      if (widget.catalog.songIdsOfSinger(s.id).length >= 12) (s.id, s.name, widget.catalog.songIdsOfSinger(s.id).length)
  ]..sort((a, b) => b.$3.compareTo(a.$3));

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final list = _q.trim().isEmpty
        ? _all.take(40).toList()
        : (_all.where((e) => matchScore(_q, e.$2) > 0).toList()
          ..sort((a, b) => matchScore(_q, b.$2).compareTo(matchScore(_q, a.$2))));
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .75,
        child: Column(children: [
          Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8 + MediaQuery.viewInsetsOf(context).bottom * 0),
            child: TextField(
              autofocus: true,
              onChanged: (v) => setState(() => _q = v),
              decoration: InputDecoration(
                hintText: 'اسم المطرب',
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: t.surface,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              ),
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? Center(child: Text('ما لقينا مطرب بهالاسم إله أغاني كفاية', style: TextStyle(color: t.muted)))
                : ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final e = list[i];
                      return ListTile(
                        leading: Artwork(url: widget.catalog.singers[e.$1]?.image, size: 44, radius: 22, label: e.$2),
                        title: Text(e.$2),
                        subtitle: Text('${e.$3} أغنية', style: TextStyle(color: t.muted, fontSize: 12)),
                        onTap: () => Navigator.pop(context, (e.$1, e.$2)),
                      );
                    },
                  ),
          ),
        ]),
      ),
    );
  }
}
