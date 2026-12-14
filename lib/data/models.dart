/// Plain data classes used across the app.
/// Live radio is played as a "song" whose id starts with `radio:`.
extension SongKind on Song {
  bool get isRadio => id.startsWith('radio:');
}

class Song {
  const Song({
    required this.id,
    required this.title,
    this.singer = '',
    this.singerId,
    this.album,
    this.image,
    this.durationSec,
    this.listens,
    this.audioUrl,
  });

  final String id;
  final String title;
  final String singer;
  final String? singerId;
  final String? album;
  final String? image;
  final int? durationSec;
  final int? listens;
  final String? audioUrl;

  /// Combines two descriptions of the same song, preferring non-empty values
  /// from [other].
  Song merge(Song other) => Song(
        id: id,
        title: other.title.isNotEmpty ? other.title : title,
        singer: other.singer.isNotEmpty ? other.singer : singer,
        singerId: other.singerId ?? singerId,
        album: other.album ?? album,
        image: other.image ?? image,
        durationSec: other.durationSec ?? durationSec,
        listens: other.listens ?? listens,
        audioUrl: other.audioUrl ?? audioUrl,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'singer': singer,
        if (singerId != null) 'singerId': singerId,
        if (album != null) 'album': album,
        if (image != null) 'image': image,
        if (durationSec != null) 'dur': durationSec,
        if (listens != null) 'listens': listens,
        if (audioUrl != null) 'audio': audioUrl,
      };

  factory Song.fromJson(Map<String, dynamic> j) => Song(
        id: j['id'].toString(),
        title: (j['title'] ?? '').toString(),
        singer: (j['singer'] ?? '').toString(),
        singerId: j['singerId']?.toString(),
        album: j['album']?.toString(),
        image: j['image']?.toString(),
        durationSec: (j['dur'] as num?)?.toInt(),
        listens: (j['listens'] as num?)?.toInt(),
        audioUrl: j['audio']?.toString(),
      );

  @override
  bool operator ==(Object other) => other is Song && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

class Singer {
  const Singer({required this.id, required this.name, this.image, this.categoryId});

  final String id;
  final String name;
  final String? image;
  final String? categoryId;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (image != null) 'image': image,
        if (categoryId != null) 'cat': categoryId,
      };

  factory Singer.fromJson(Map<String, dynamic> j) => Singer(
        id: j['id'].toString(),
        name: (j['name'] ?? '').toString(),
        image: j['image']?.toString(),
        categoryId: j['cat']?.toString(),
      );
}

class Album {
  const Album({required this.id, required this.title, this.year, this.image, this.singerName});

  final String id;
  final String title;
  final String? year;
  final String? image;
  final String? singerName;
}

class Category {
  const Category(this.id, this.name);

  final String id;
  final String name;
}

class SingerDetails {
  const SingerDetails({required this.singer, required this.songs, required this.albums});

  final Singer singer;
  final List<Song> songs;
  final List<Album> albums;
}

class AlbumDetails {
  const AlbumDetails({
    required this.album,
    required this.songs,
    this.singerName,
    this.singerId,
    this.image,
  });

  final Album album;
  final List<Song> songs;
  final String? singerName;
  final String? singerId;
  final String? image;
}

class Playlist {
  Playlist({required this.id, required this.name, List<Song>? songs, DateTime? created})
      : songs = songs ?? <Song>[],
        created = created ?? DateTime.now();

  final String id;
  String name;
  final List<Song> songs;
  final DateTime created;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'created': created.millisecondsSinceEpoch,
        'songs': songs.map((s) => s.toJson()).toList(),
      };

  factory Playlist.fromJson(Map<String, dynamic> j) => Playlist(
        id: j['id'].toString(),
        name: (j['name'] ?? '').toString(),
        created: DateTime.fromMillisecondsSinceEpoch((j['created'] as num?)?.toInt() ?? 0),
        songs: ((j['songs'] as List?) ?? const [])
            .map((e) => Song.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );
}

String formatDuration(int? seconds) {
  if (seconds == null || seconds <= 0) return '';
  final m = seconds ~/ 60;
  final s = seconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

String formatDurationObj(Duration? d) {
  if (d == null) return '0:00';
  final total = d.inSeconds;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  if (h > 0) return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  return '$m:${s.toString().padLeft(2, '0')}';
}

String formatCount(int? n) {
  if (n == null) return '';
  if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(1)} مليون';
  if (n >= 1000) return '${(n / 1000).toStringAsFixed(n >= 100000 ? 0 : 1)} ألف';
  return '$n';
}
