import 'dart:math' as math;

import '../catalog/catalog_store.dart';
import '../data/arabic_search.dart';
import '../data/models.dart';

/// A title as it reads in a quiz: without the « - from the film …» part.
String quizTitle(String t) => t.split(' - ').first.trim();

/// «احزر الأغنية»: this song's title and two others close to it (same style
/// or era, other singers, known enough to be fair guesses), shuffled.
/// Returns the titles and which one is right.
(List<String>, int) makeQuizChoices(CatalogStore catalog, Song song, {math.Random? random}) {
  final rnd = random ?? math.Random();
  final mine = normalizeArabic(quizTitle(song.title));
  final meSinger = song.singerId ?? song.singer;
  final pool = <Song>[];
  if (catalog.ready) {
    for (final tag in catalog.tagsOfId(song.id)) {
      if (tag.startsWith('c:')) continue;
      pool.addAll(catalog.songsInTag(tag));
    }
    if (pool.length < 40) pool.addAll(catalog.songsFor('c:top'));
  }
  pool.shuffle(rnd);
  final picked = <String>[];
  final seen = {mine};
  for (final s in pool) {
    if (picked.length == 2) break;
    if ((s.singerId ?? s.singer) == meSinger || (s.listens ?? 0) < 20000) continue;
    final title = quizTitle(s.title);
    if (title.isEmpty || title.length > 28 || !seen.add(normalizeArabic(title))) continue;
    picked.add(title);
  }
  final all = [quizTitle(song.title), ...picked]..shuffle(rnd);
  return (all, all.indexOf(quizTitle(song.title)));
}
