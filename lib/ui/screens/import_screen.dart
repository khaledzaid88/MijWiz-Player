import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../catalog/catalog_store.dart';
import '../../data/library_store.dart';
import '../../data/models.dart';
import '../../import/import_sources.dart';
import '../../import/track_matcher.dart';
import '../../theme/themes.dart';
import '../widgets/artwork.dart';
import '../widgets/common.dart';
import 'import_reader_screen.dart';
import 'song_list_screen.dart';

enum _Stage { input, working, review }

enum _Filter { all, review, missing }

/// Brings a playlist from another app (Anghami, Spotify, YouTube, Deezer,
/// Apple Music) or a pasted list of song names into MijWiz.
class ImportScreen extends StatefulWidget {
  const ImportScreen({super.key, this.initialText});

  /// Text shared to MijWiz from another app; importing starts right away.
  final String? initialText;

  @override
  State<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends State<ImportScreen> {
  final _input = TextEditingController();
  final _name = TextEditingController();
  _Stage _stage = _Stage.input;
  String _status = '';
  String? _error;
  Uri? _errorPage;
  String _source = '';
  List<TrackMatch> _matches = [];
  _Filter _filter = _Filter.all;

  @override
  void initState() {
    super.initState();
    final text = widget.initialText;
    if (text != null && text.trim().isNotEmpty) {
      _input.text = text.trim();
      WidgetsBinding.instance.addPostFrameCallback((_) => _start());
    }
  }

  @override
  void dispose() {
    _input.dispose();
    _name.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- steps

  Future<void> _start() async {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _stage = _Stage.working;
      _error = null;
      _errorPage = null;
      _status = 'نقرأ القائمة…';
    });
    final url = PlaylistImporter.findUrl(text);
    try {
      ImportedPlaylist playlist;
      if (url != null) {
        try {
          playlist = await PlaylistImporter.fromUrl(url);
        } on ImportException catch (e) {
          // Anghami shows its songs only once the page has loaded: read it in the app.
          if (e.page != null && url.host.contains('anghami') && mounted) {
            final read = await _openReader(e.page!);
            if (read == null) {
              _fail(e.message, e.page);
              return;
            }
            playlist = read;
          } else {
            rethrow;
          }
        }
      } else {
        final tracks = PlaylistImporter.tracksFromList(text);
        if (tracks.isEmpty) {
          _fail('لم نجد رابطاً أو أسماء أغانٍ في النص.', null);
          return;
        }
        playlist = ImportedPlaylist(name: '', source: 'قائمتك', tracks: tracks);
      }
      await _match(playlist);
    } on ImportException catch (e) {
      _fail(e.message, e.page);
    } catch (_) {
      _fail('حدث خطأ أثناء قراءة القائمة.', url);
    }
  }

  Future<ImportedPlaylist?> _openReader(Uri page) async {
    final result = await Navigator.of(context)
        .push<ImportedPlaylist>(MaterialPageRoute(builder: (_) => ImportReaderScreen(url: page)));
    if (result == null || result.tracks.isEmpty) return null;
    return result;
  }

  Future<void> _readPage() async {
    final page = _errorPage;
    if (page == null) return;
    final read = await _openReader(page);
    if (read == null || !mounted) return;
    setState(() {
      _stage = _Stage.working;
      _error = null;
    });
    await _match(read);
  }

  void _fail(String message, Uri? page) {
    if (!mounted) return;
    setState(() {
      _stage = _Stage.input;
      _error = message;
      _errorPage = page;
    });
  }

  Future<void> _match(ImportedPlaylist playlist) async {
    final catalog = context.read<CatalogStore>();
    if (!catalog.ready) {
      setState(() => _status = 'ننتظر تحميل مكتبة MijWiz…');
      final done = Completer<void>();
      void listener() {
        if (catalog.ready && !done.isCompleted) done.complete();
      }

      catalog.addListener(listener);
      await done.future.timeout(const Duration(seconds: 40), onTimeout: () {});
      catalog.removeListener(listener);
      if (!catalog.ready) {
        _fail('مكتبة MijWiz غير جاهزة بعد. حاول بعد قليل.', null);
        return;
      }
    }
    final tracks = playlist.tracks;
    final matcher = TrackMatcher(catalog);
    final out = <TrackMatch>[];
    for (var i = 0; i < tracks.length; i++) {
      out.add(matcher.match(tracks[i]));
      if (i % 4 == 3) {
        if (!mounted) return;
        setState(() => _status = 'نبحث عن الأغاني في مكتبة MijWiz… ${i + 1} من ${tracks.length}');
        await Future<void>.delayed(Duration.zero);
      }
    }
    if (!mounted) return;
    _name.text = playlist.name.trim().isEmpty ? 'قائمة من ${playlist.source}' : playlist.name.trim();
    setState(() {
      _source = playlist.source;
      _matches = out;
      _filter = _Filter.all;
      _stage = _Stage.review;
    });
  }

  Future<void> _save() async {
    final library = context.read<LibraryStore>();
    final name = _name.text.trim().isEmpty ? 'قائمة مستوردة' : _name.text.trim();
    final songs = [
      for (final m in _matches)
        if (m.include && m.chosen != null) m.chosen!,
    ];
    if (songs.isEmpty) {
      showMessage(context, 'لم تختر أي أغنية بعد.');
      return;
    }
    final p = library.createPlaylist(name);
    final added = library.addAllToPlaylist(p.id, songs);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    navigator.pushReplacement(MaterialPageRoute<void>(builder: (_) => SongListScreen.playlist(playlistId: p.id)));
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('حُفظت "$name" وفيها $added أغنية')));
  }

  Future<void> _pick(TrackMatch m) async {
    final picked = await showModalBottomSheet<Song>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _SongPicker(match: m),
    );
    if (picked == null) return;
    setState(() {
      m.chosen = picked;
      m.include = true;
      m.confirmed = true;
    });
  }

  // ---------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_stage == _Stage.review ? 'مراجعة القائمة' : 'استيراد قائمة')),
      body: switch (_stage) {
        _Stage.input => _inputView(),
        _Stage.working => _workingView(),
        _Stage.review => _reviewView(),
      },
      bottomNavigationBar: _stage == _Stage.review ? _saveBar() : null,
    );
  }

  Widget _inputView() {
    final t = context.mij;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'انسخ رابط أي قائمة تشغيل أو ألبوم والصقه هنا، وسنبحث عن أغانيه في مكتبة MijWiz.',
          style: TextStyle(color: t.text, height: 1.6),
        ),
        const SizedBox(height: 6),
        Text('أنغامي • سبوتيفاي • يوتيوب • ديزر • آبل ميوزك', style: TextStyle(color: t.muted, fontSize: 13)),
        const SizedBox(height: 16),
        TextField(
          controller: _input,
          minLines: 3,
          maxLines: 8,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(
            hintText: 'https://…\nأو أسماء الأغاني، أغنية في كل سطر:\nتملي معاك - عمرو دياب',
            hintTextDirection: TextDirection.rtl,
            filled: true,
            fillColor: t.surface,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () async {
                  final data = await Clipboard.getData(Clipboard.kTextPlain);
                  final text = data?.text?.trim();
                  if (text != null && text.isNotEmpty) setState(() => _input.text = text);
                },
                icon: const Icon(Icons.content_paste_rounded),
                label: const Text('لصق'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: FilledButton.icon(
                onPressed: _start,
                icon: const Icon(Icons.download_rounded),
                label: const Text('استيراد'),
              ),
            ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(12)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Icon(Icons.info_outline_rounded, color: t.accent),
                  const SizedBox(width: 8),
                  Expanded(child: Text(_error!, style: const TextStyle(fontWeight: FontWeight.w600))),
                ]),
                if (_errorPage != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    'يمكننا فتح الصفحة داخل MijWiz وقراءة الأغاني منها كما تظهر لك.',
                    style: TextStyle(color: t.muted, height: 1.5, fontSize: 13),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.tonalIcon(
                    onPressed: _readPage,
                    icon: const Icon(Icons.open_in_browser_rounded),
                    label: const Text('افتح الصفحة واقرأها'),
                  ),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 28),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            border: Border.all(color: t.muted.withValues(alpha: 0.3)),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            'أسرع طريقة: من أنغامي أو أي تطبيق آخر افتح القائمة ← مشاركة ← اختر MijWiz. '
            'ستُفتح هذه الشاشة وتبدأ مباشرة.\n'
            'نقرأ أسماء الأغاني فقط، ولا نحتاج حسابك. القائمة يجب أن تكون عامة.',
            style: TextStyle(color: t.muted, height: 1.6, fontSize: 13),
          ),
        ),
      ],
    );
  }

  Widget _workingView() {
    final t = context.mij;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 20),
            Text(_status, textAlign: TextAlign.center, style: TextStyle(color: t.muted)),
          ],
        ),
      ),
    );
  }

  Widget _reviewView() {
    final t = context.mij;
    final found = _matches.where((m) => m.chosen != null && m.include).length;
    final review = _matches.where((m) => m.chosen != null && m.needsReview).length;
    final missing = _matches.where((m) => m.chosen == null).length;
    final visible = [
      for (final m in _matches)
        if (_filter == _Filter.all ||
            (_filter == _Filter.review && m.chosen != null && m.needsReview) ||
            (_filter == _Filter.missing && m.chosen == null))
          m,
    ];

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _name,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  decoration: InputDecoration(
                    labelText: 'اسم القائمة',
                    filled: true,
                    fillColor: t.surface,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'وجدنا ${_matches.length - missing} من ${_matches.length} أغنية من $_source في مكتبة MijWiz.',
                  style: TextStyle(color: t.muted),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: Text('الكل (${_matches.length})'),
                      selected: _filter == _Filter.all,
                      onSelected: (_) => setState(() => _filter = _Filter.all),
                    ),
                    if (review > 0)
                      ChoiceChip(
                        label: Text('تحقق منها ($review)'),
                        selected: _filter == _Filter.review,
                        onSelected: (_) => setState(() => _filter = _Filter.review),
                      ),
                    if (missing > 0)
                      ChoiceChip(
                        label: Text('غير موجودة ($missing)'),
                        selected: _filter == _Filter.missing,
                        onSelected: (_) => setState(() => _filter = _Filter.missing),
                      ),
                  ],
                ),
                if (found == 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text('اضغط على أي أغنية لتبحث عنها بنفسك.', style: TextStyle(color: t.muted)),
                  ),
              ],
            ),
          ),
        ),
        SliverList.builder(
          itemCount: visible.length,
          itemBuilder: (context, i) => _row(visible[i]),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }

  Widget _row(TrackMatch m) {
    final t = context.mij;
    final catalog = context.read<CatalogStore>();
    final s = m.chosen;
    final original = Text(
      '$_source: ${m.track.label}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textDirection: TextDirection.rtl,
      style: TextStyle(color: t.muted.withValues(alpha: 0.8), fontSize: 11.5),
    );
    if (s == null) {
      return ListTile(
        leading: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(8)),
          child: Icon(Icons.search_off_rounded, color: t.muted),
        ),
        title: Text(m.track.parts.first, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: t.muted)),
        subtitle: Text(
          m.track.parts.length > 1 ? '${m.track.parts[1]} • غير موجودة في المكتبة' : 'غير موجودة في المكتبة',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: t.muted, fontSize: 12),
        ),
        trailing: TextButton(onPressed: () => _pick(m), child: const Text('ابحث')),
        onTap: () => _pick(m),
      );
    }
    final check = m.needsReview;
    return ListTile(
      leading: Artwork(url: catalog.imageForSong(s), size: 48, label: s.title),
      title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(children: [
            if (check)
              Container(
                margin: const EdgeInsetsDirectional.only(end: 6),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(color: Colors.amber.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(6)),
                child: const Text('تحقق', style: TextStyle(color: Colors.amber, fontSize: 11, fontWeight: FontWeight.w700)),
              ),
            Expanded(
              child: Text(s.singer, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: t.muted, fontSize: 12.5)),
            ),
          ]),
          if (check || m.confirmed) original,
        ],
      ),
      trailing: Checkbox(value: m.include, onChanged: (v) => setState(() => m.include = v ?? false)),
      onTap: () => _pick(m),
    );
  }

  Widget _saveBar() {
    final t = context.mij;
    final count = _matches.where((m) => m.include && m.chosen != null).map((m) => m.chosen!.id).toSet().length;
    return Material(
      color: t.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: FilledButton.icon(
            onPressed: count == 0 ? null : _save,
            icon: const Icon(Icons.playlist_add_check_rounded),
            label: Text('حفظ القائمة ($count أغنية)'),
          ),
        ),
      ),
    );
  }
}

/// Choose the right song yourself: the closest matches, or search the library.
class _SongPicker extends StatefulWidget {
  const _SongPicker({required this.match});

  final TrackMatch match;

  @override
  State<_SongPicker> createState() => _SongPickerState();
}

class _SongPickerState extends State<_SongPicker> {
  late final TextEditingController _q;
  late List<Song> _results;
  late final String _initial;

  @override
  void initState() {
    super.initState();
    _initial = cleanTitle(widget.match.track.parts.first);
    _q = TextEditingController(text: _initial);
    _results = _search(_initial);
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  List<Song> _search(String q) {
    final catalog = context.read<CatalogStore>();
    final found = q.trim().isEmpty ? <Song>[] : catalog.search(q, limit: 40);
    if (q == _initial) {
      final ids = widget.match.candidates.map((s) => s.id).toSet();
      return [...widget.match.candidates, ...found.where((s) => !ids.contains(s.id))];
    }
    return found;
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final catalog = context.read<CatalogStore>();
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      builder: (context, scroll) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(
              'في $_label: ${widget.match.track.label}',
              textAlign: TextAlign.center,
              style: TextStyle(color: t.muted, fontSize: 13),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              controller: _q,
              textInputAction: TextInputAction.search,
              onChanged: (v) => setState(() => _results = _search(v)),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: 'ابحث عن الأغنية أو المطرب',
                filled: true,
                fillColor: t.surface,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
          ),
          Expanded(
            child: _results.isEmpty
                ? Center(child: Text('لا نتائج. جرّب اسماً آخر.', style: TextStyle(color: t.muted)))
                : ListView.builder(
                    controller: scroll,
                    itemCount: _results.length,
                    itemBuilder: (context, i) {
                      final s = _results[i];
                      return ListTile(
                        leading: Artwork(url: catalog.imageForSong(s), size: 44, label: s.title),
                        title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(s.singer, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: t.muted)),
                        trailing: widget.match.chosen?.id == s.id ? Icon(Icons.check_rounded, color: t.accent) : null,
                        onTap: () => Navigator.of(context).pop(s),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  String get _label => 'القائمة';
}
