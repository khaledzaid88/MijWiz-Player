import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../import/import_sources.dart';
import '../../theme/themes.dart';

/// Opens a playlist page inside MijWiz (some apps only show their songs once
/// the page has loaded) and reads the song names from it.
class ImportReaderScreen extends StatefulWidget {
  const ImportReaderScreen({super.key, required this.url});

  final Uri url;

  @override
  State<ImportReaderScreen> createState() => _ImportReaderScreenState();
}

class _ImportReaderScreenState extends State<ImportReaderScreen> {
  late final WebViewController _web;
  final List<ImportedTrack> _tracks = [];
  final Set<String> _seen = {};
  String _name = '';
  bool _loading = true;
  bool _reading = false;
  int _autoReads = 0;
  Timer? _timer;

  static const _readScript = '''
(function(){
  var s=[];
  document.querySelectorAll('script').forEach(function(e){
    var t=(e.type||'').toLowerCase();
    if(t.indexOf('json')>=0||e.id==='__NEXT_DATA__'||e.id==='serialized-server-data'){s.push(e.textContent);}
  });
  var og=document.querySelector('meta[property="og:title"]');
  return JSON.stringify({title:(og&&og.content)||document.title||'',text:document.body?document.body.innerText:'',json:s});
})()''';

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onPageStarted: (_) => setState(() => _loading = true),
        onPageFinished: (_) {
          if (!mounted) return;
          setState(() => _loading = false);
          _timer?.cancel();
          _timer = Timer(const Duration(milliseconds: 2500), _autoRead);
        },
        onNavigationRequest: (req) {
          final u = req.url;
          if (u.startsWith('http://') || u.startsWith('https://')) return NavigationDecision.navigate;
          // The page tries to open the other app: stay on the web page instead.
          final page = PlaylistImporter.anghamiPage(u) ?? _fallbackOf(u);
          if (page != null) _web.loadRequest(page);
          return NavigationDecision.prevent;
        },
      ))
      ..loadRequest(widget.url);
  }

  Uri? _fallbackOf(String intentUrl) {
    final m = RegExp(r'S\.browser_fallback_url=([^;]+)').firstMatch(intentUrl);
    if (m == null) return null;
    final u = Uri.tryParse(Uri.decodeComponent(m.group(1)!));
    return u != null && (u.scheme == 'http' || u.scheme == 'https') ? u : null;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _autoRead() async {
    if (!mounted || _autoReads >= 4) return;
    _autoReads++;
    final before = _tracks.length;
    await _read(scroll: true);
    // Long lists load more rows as you scroll: keep reading while it grows.
    if (mounted && _tracks.length > before) {
      _timer = Timer(const Duration(milliseconds: 1800), _autoRead);
    }
  }

  Future<void> _read({bool scroll = false}) async {
    if (_reading) return;
    setState(() => _reading = true);
    try {
      final raw = await _web.runJavaScriptReturningResult(_readScript);
      var s = raw is String ? raw : raw.toString();
      if (s.startsWith('"')) s = jsonDecode(s) as String;
      final data = Map<String, dynamic>.from(jsonDecode(s) as Map);
      final blobs = List<String>.from((data['json'] as List? ?? const []).map((e) => e.toString()));
      final fromJson = PlaylistImporter.tracksFromJsonBlobs(blobs);
      var found = fromJson.tracks;
      if (found.length < 2) found = PlaylistImporter.tracksFromPageText((data['text'] ?? '').toString());
      for (final t in found) {
        if (_seen.add(t.key)) _tracks.add(t);
      }
      final title = fromJson.name ?? (data['title'] ?? '').toString();
      if (_name.isEmpty && title.trim().isNotEmpty) _name = PlaylistImporter.cleanName(title);
      if (scroll) {
        await _web.runJavaScript('window.scrollTo(0, document.body.scrollHeight);');
      }
    } catch (_) {
      // page not ready yet
    }
    if (mounted) setState(() => _reading = false);
  }

  void _done() {
    Navigator.of(context).pop(ImportedPlaylist(
      name: _name,
      source: PlaylistImporter.serviceName(widget.url),
      tracks: List.of(_tracks),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final count = _tracks.length;
    return Scaffold(
      appBar: AppBar(
        title: const Text('قراءة القائمة'),
        actions: [
          IconButton(
            tooltip: 'إعادة التحميل',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => _web.reload(),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_loading || _reading) const LinearProgressIndicator(minHeight: 2),
          Expanded(child: WebViewWidget(controller: _web)),
          Material(
            color: t.surface,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      count == 0
                          ? (_loading
                              ? 'نفتح الصفحة…'
                              : 'إذا ظهرت الأغاني ولم نجدها، مرّر القائمة للأسفل ثم اضغط "اقرأ الأغاني". '
                                  'إذا طلبت الصفحة تسجيل الدخول فيمكنك الدخول هنا.')
                          : 'وجدنا $count أغنية. مرّر للأسفل ثم اقرأ مجدداً إذا كانت القائمة أطول.',
                      style: TextStyle(color: t.muted, fontSize: 13, height: 1.5),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _reading ? null : () => _read(),
                            icon: const Icon(Icons.manage_search_rounded),
                            label: const Text('اقرأ الأغاني'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton(
                            onPressed: count == 0 ? null : _done,
                            child: Text(count == 0 ? 'متابعة' : 'متابعة ($count)'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
