import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:path_provider/path_provider.dart';

/// MijWiz on a computer (Windows). Android-only parts of the app check this.
final bool isDesktop = Platform.isWindows;

final _winDrive = RegExp(r'^[A-Za-z]:[\\/]');

/// A picture or file on this device rather than a web link: "/data/…" on the
/// phone, "C:\…" on Windows.
bool isLocalPath(String p) => p.startsWith('/') || _winDrive.hasMatch(p) || p.startsWith(r'\\');

/// Windows versions of what the phone does through its own system pickers
/// and gallery: choosing files, saving pictures and videos, and the ffmpeg
/// tools that ship next to MijWiz.exe for the studio.
class Desktop {
  Desktop._();

  static String get _appDir => File(Platform.resolvedExecutable).parent.path;

  /// ffmpeg.exe next to MijWiz.exe (as installed), else one on the PATH.
  static String _tool(String name) {
    final here = '$_appDir${Platform.pathSeparator}$name';
    if (File(here).existsSync()) return here;
    for (final dir in (Platform.environment['PATH'] ?? '').split(';')) {
      final p = '$dir${Platform.pathSeparator}$name';
      if (dir.isNotEmpty && File(p).existsSync()) return p;
    }
    return here;
  }

  static final String ffmpeg = _tool('ffmpeg.exe');
  static final String ffprobe = _tool('ffprobe.exe');
  static bool get hasFfmpeg => File(ffmpeg).existsSync();

  static String get _home => Platform.environment['USERPROFILE'] ?? Directory.systemTemp.path;

  /// Videos\MijWiz (created if missing).
  static Directory get videosDir => Directory('$_home\\Videos\\MijWiz')..createSync(recursive: true);

  /// Pictures\MijWiz (created if missing).
  static Directory get picturesDir => Directory('$_home\\Pictures\\MijWiz')..createSync(recursive: true);

  static const _images = XTypeGroup(label: 'صور', extensions: ['jpg', 'jpeg', 'png', 'webp', 'bmp', 'gif']);
  static const _videos = XTypeGroup(label: 'فيديو', extensions: ['mp4', 'mov', 'mkv', 'webm', 'avi', 'm4v']);
  static const _audio =
      XTypeGroup(label: 'أغاني', extensions: ['mp3', 'm4a', 'aac', 'wav', 'flac', 'ogg', 'opus', 'wma']);

  /// A picture, copied into the app's files (so it stays if the original moves).
  static Future<String?> pickImage() async {
    final f = await openFile(acceptedTypeGroups: const [_images]);
    if (f == null) return null;
    final dir = Directory('${(await getApplicationSupportDirectory()).path}\\my_images')..createSync(recursive: true);
    final ext = f.name.contains('.') ? f.name.split('.').last.toLowerCase() : 'jpg';
    final out = File('${dir.path}\\${DateTime.now().millisecondsSinceEpoch}.$ext');
    await out.writeAsBytes(await f.readAsBytes(), flush: true);
    return out.path;
  }

  static Future<String?> pickVideo() async => (await openFile(acceptedTypeGroups: const [_videos]))?.path;

  /// Songs from the computer, with their tags read by ffprobe: the same fields
  /// the phone's picker gives (uri, title, artist, album, durationMs).
  static Future<List<Map<String, dynamic>>> pickAudio() async {
    final files = await openFiles(acceptedTypeGroups: const [_audio]);
    return [
      for (final f in files)
        {
          'uri': Uri.file(f.path).toString(),
          ...await _tags(f.path, f.name),
        }
    ];
  }

  static Future<Map<String, dynamic>> _tags(String path, String name) async {
    final base = name.contains('.') ? name.substring(0, name.lastIndexOf('.')) : name;
    final out = <String, dynamic>{'title': base};
    try {
      final r = await Process.run(ffprobe, ['-v', 'quiet', '-print_format', 'json', '-show_format', path],
          stdoutEncoding: utf8);
      final fmt = (jsonDecode(r.stdout as String) as Map)['format'] as Map?;
      final tags = {for (final e in ((fmt?['tags'] as Map?) ?? const {}).entries) e.key.toString().toLowerCase(): e.value};
      if ((tags['title'] as String?)?.trim().isNotEmpty == true) out['title'] = tags['title'];
      if (tags['artist'] != null) out['artist'] = tags['artist'];
      if (tags['album'] != null) out['album'] = tags['album'];
      final d = double.tryParse('${fmt?['duration']}');
      if (d != null) out['durationMs'] = (d * 1000).round();
    } catch (_) {}
    // The album cover inside the file, if it has one, as a picture in the app's files.
    try {
      final dir = Directory('${(await getApplicationSupportDirectory()).path}\\my_images')..createSync(recursive: true);
      final art = '${dir.path}\\art-${DateTime.now().microsecondsSinceEpoch}.jpg';
      final r = await Process.run(ffmpeg, ['-v', 'error', '-y', '-i', path, '-an', '-frames:v', '1', '-vf', "scale='min(1024,iw)':-2", art]);
      if (r.exitCode == 0 && File(art).existsSync() && File(art).lengthSync() > 0) out['art'] = art;
    } catch (_) {}
    return out;
  }

  /// Tags of a file as «أغانيي» reads them (for tests and re-reading).
  static Future<Map<String, dynamic>> tagsOf(String path) =>
      _tags(path, path.split(Platform.pathSeparator).last);

  static Future<bool> saveImage(Uint8List bytes, String name) async {
    try {
      final n = name.toLowerCase().endsWith('.png') ? name : '$name.png';
      await File('${picturesDir.path}\\$n').writeAsBytes(bytes, flush: true);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// «Save as…» for a text file (the backup).
  static Future<bool> saveText(String name, String text) async {
    final loc = await getSaveLocation(suggestedName: name);
    if (loc == null) return false;
    await File(loc.path).writeAsString(text, flush: true);
    return true;
  }

  static Future<String?> openText() async {
    final f = await openFile();
    return f == null ? null : await f.readAsString();
  }

  /// Opens File Explorer with the file selected.
  static Future<void> reveal(String path) async {
    try {
      await Process.start('explorer.exe', ['/select,', path], runInShell: false);
    } catch (_) {}
  }

  /// Opens a file in its default app (a video in the player, say).
  static Future<void> open(String path) async {
    try {
      await Process.start('cmd', ['/c', 'start', '', path]);
    } catch (_) {}
  }
}
