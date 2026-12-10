import 'package:flutter/material.dart';

import '../data/arabic_search.dart';

/// Tags are short strings: "r:eg" (region), "s:pop" (style), "m:sad" (mood),
/// "e:90s" (era), "c:top" (chart).
enum Dimension { mood, region, style, era, chart }

class TagCategory {
  const TagCategory(this.tag, this.nameAr, this.icon, this.color, this.dimension);

  final String tag;
  final String nameAr;
  final IconData icon;
  final Color color;
  final Dimension dimension;
}

String dimensionTitle(Dimension d) => switch (d) {
      Dimension.mood => 'حسب المزاج',
      Dimension.region => 'حسب اللهجة',
      Dimension.style => 'حسب النوع',
      Dimension.era => 'حسب الزمن',
      Dimension.chart => 'الأكثر',
    };

const _red = Color(0xFF9B2226);
const _blue = Color(0xFF1E3A8A);
const _purple = Color(0xFF5B21B6);
const _teal = Color(0xFF0F766E);
const _amber = Color(0xFFA14A0B);
const _pink = Color(0xFF9D174D);
const _green = Color(0xFF166534);
const _brown = Color(0xFF6B3A1F);
const _slate = Color(0xFF334155);
const _indigo = Color(0xFF3730A3);
const _olive = Color(0xFF5F6B12);
const _cyan = Color(0xFF0E6E85);

const List<TagCategory> allCategories = [
  // Mood and moment
  TagCategory('m:romantic', 'رومانسي', Icons.favorite_rounded, _pink, Dimension.mood),
  TagCategory('m:sad', 'حزين وفراق', Icons.water_drop_rounded, _slate, Dimension.mood),
  TagCategory('m:wedding', 'أعراس وأفراح', Icons.celebration_rounded, _amber, Dimension.mood),
  TagCategory('m:party', 'رقص وحفلات', Icons.nightlife_rounded, _purple, Dimension.mood),
  TagCategory('m:sahra', 'سهرة طرب', Icons.nights_stay_rounded, _indigo, Dimension.mood),
  TagCategory('m:calm', 'هدوء وصباح', Icons.wb_twilight_rounded, _teal, Dimension.mood),
  TagCategory('m:drive', 'للطريق', Icons.directions_car_rounded, _blue, Dimension.mood),
  TagCategory('m:ramadan', 'رمضان والعيد', Icons.mosque_rounded, _green, Dimension.mood),
  // Region / dialect
  TagCategory('r:eg', 'مصري', Icons.location_on_rounded, _amber, Dimension.region),
  TagCategory('r:gulf', 'خليجي', Icons.location_on_rounded, _cyan, Dimension.region),
  TagCategory('r:lev', 'شامي', Icons.location_on_rounded, _red, Dimension.region),
  TagCategory('r:iq', 'عراقي', Icons.location_on_rounded, _brown, Dimension.region),
  TagCategory('r:mag', 'مغاربي', Icons.location_on_rounded, _green, Dimension.region),
  TagCategory('r:sd', 'سوداني', Icons.location_on_rounded, _olive, Dimension.region),
  TagCategory('r:ye', 'يمني', Icons.location_on_rounded, _purple, Dimension.region),
  TagCategory('r:intl', 'أجنبي', Icons.public_rounded, _slate, Dimension.region),
  // Style
  TagCategory('s:tarab', 'طرب أصيل', Icons.music_note_rounded, _brown, Dimension.style),
  TagCategory('s:pop', 'بوب عربي', Icons.graphic_eq_rounded, _pink, Dimension.style),
  TagCategory('s:shaabi', 'شعبي', Icons.storefront_rounded, _amber, Dimension.style),
  TagCategory('s:mahr', 'مهرجانات', Icons.speaker_rounded, _purple, Dimension.style),
  TagCategory('s:sheilat', 'شيلات', Icons.record_voice_over_rounded, _cyan, Dimension.style),
  TagCategory('s:rai', 'راي', Icons.album_rounded, _red, Dimension.style),
  TagCategory('s:dabke', 'دبكة', Icons.groups_rounded, _green, Dimension.style),
  TagCategory('s:rap', 'راب عربي', Icons.mic_rounded, _slate, Dimension.style),
  TagCategory('s:nasheed', 'أناشيد', Icons.auto_awesome_rounded, _teal, Dimension.style),
  TagCategory('s:tv', 'تترات مسلسلات', Icons.tv_rounded, _indigo, Dimension.style),
  TagCategory('s:patriotic', 'أغاني وطنية', Icons.flag_rounded, _olive, Dimension.style),
  TagCategory('s:remix', 'ريمكس', Icons.tune_rounded, _blue, Dimension.style),
  TagCategory('s:live', 'حفلات لايف', Icons.stadium_rounded, _red, Dimension.style),
  // Era
  TagCategory('e:golden', 'الزمن الجميل', Icons.radio_rounded, _brown, Dimension.era),
  TagCategory('e:80s', 'الثمانينات', Icons.history_rounded, _purple, Dimension.era),
  TagCategory('e:90s', 'التسعينات', Icons.history_rounded, _teal, Dimension.era),
  TagCategory('e:00s', 'الألفينات', Icons.history_rounded, _blue, Dimension.era),
  TagCategory('e:10s', 'العقد الماضي', Icons.history_rounded, _pink, Dimension.era),
  TagCategory('e:new', 'إصدارات جديدة', Icons.fiber_new_rounded, _green, Dimension.era),
  // Charts
  TagCategory('c:top', 'الأكثر استماعاً', Icons.leaderboard_rounded, _red, Dimension.chart),
  TagCategory('c:trending', 'الرائج الآن', Icons.trending_up_rounded, _amber, Dimension.chart),
  TagCategory('c:classics', 'كلاسيكيات خالدة', Icons.workspace_premium_rounded, _brown, Dimension.chart),
  TagCategory('c:long', 'جلسات طرب طويلة', Icons.hourglass_bottom_rounded, _indigo, Dimension.chart),
];

TagCategory? categoryByTag(String tag) {
  for (final c in allCategories) {
    if (c.tag == tag) return c;
  }
  return null;
}

/// Tags the listener may set by hand (charts are computed only).
List<TagCategory> editableCategories(Dimension d) =>
    allCategories.where((c) => c.dimension == d && c.dimension != Dimension.chart).toList();

// ------------------------------------------------------------------ title keywords

/// Words in a title that point to a mood or style. A trailing "*" means
/// "starts with" (a stem); entries with a space are matched as phrases.
const Map<String, List<String>> titleKeywords = {
  'm:romantic': [
    'حب', 'حبي', 'حبيبي', 'حبيبتي', 'حبيت', 'حبيتك', 'بحبك', 'احبك', 'حبك', 'قلبي', 'عشق*', 'غرام*', 'هوى', 'هواك',
    'عيونك', 'عينيك', 'روحي', 'اشتقت*', 'شوق*', 'حنين', 'وحشتني', 'وحشني', 'حياتي', 'عمري', 'يا عمري', 'غلاك', 'هيام',
  ],
  'm:sad': [
    'فراق', 'وداع', 'جرح*', 'دموع*', 'دمعه', 'حزين*', 'حزن', 'زعلان*', 'ندم*', 'خاين*', 'خيانه', 'ظلم*', 'بعدك',
    'نسيتك', 'انساك', 'تعبت', 'وجع*', 'غدر*', 'الم', 'ابكي', 'بكيت', 'سامحني', 'مكسور*', 'وحيد*', 'غربه', 'ضاع*', 'جفا',
    'هجر*', 'الفراق', 'الوداع',
  ],
  'm:wedding': ['عرس', 'زفه', 'عريس', 'عروس*', 'مبروك', 'زغروده', 'زغاريد', 'حنه', 'ليله العمر', 'افراح', 'الفرح', 'فرحه'],
  'm:party': ['رقص*', 'ارقص', 'هيصه', 'مهرجان', 'طبله', 'دبكه', 'دق', 'اشطه'],
  'm:sahra': ['موال', 'مواويل', 'يا ليل', 'ليالي', 'سهره', 'طقطوقه'],
  'm:calm': ['صباح', 'صباحك', 'صباحيه', 'قهوه', 'هدوء', 'نسمه', 'بحر', 'مطر', 'شتي', 'فجر'],
  'm:ramadan': [
    'رمضان', 'عيد', 'العيد', 'الهلال', 'تواشيح', 'ابتهال*', 'مدح', 'الرسول', 'رسول', 'النبي', 'يا رب', 'الله اكبر',
    'ليله القدر', 'الفطر', 'الاضحي', 'المولد', 'المصطفي', 'طلع البدر', 'الحج',
  ],
  's:patriotic': [
    'وطن*', 'بلادي', 'فلسطين', 'القدس', 'غزه', 'مصر', 'العراق', 'بغداد', 'الجزائر', 'السودان', 'سوريا', 'الشام', 'لبنان',
    'اليمن', 'السعوديه', 'الامارات', 'الكويت', 'تونس', 'المغرب', 'الاردن', 'تحيا', 'جيش*', 'شهيد', 'الشهداء', 'عروبه',
    'ارضي', 'يا بلادي', 'حماك',
  ],
  's:tv': ['مسلسل', 'تتر', 'فيلم', 'من فيلم', 'من مسلسل'],
  's:mahr': ['مهرجان', 'مهرجانات'],
  's:live': ['لايف', 'live', 'حفله', 'حفل', 'مسرح', 'كونسرت'],
  's:remix': ['ريمكس', 'remix', 'ميكس', 'توزيع جديد', 'rmx'],
};

/// Everyday words that reveal a dialect, used to guess a singer's region
/// when they have no hand-made profile.
const Map<String, List<String>> dialectWords = {
  'r:eg': ['اوي', 'ازاي', 'عشان', 'علشان', 'كده', 'دلوقتي', 'بتاع', 'مش', 'خالص', 'بقي', 'ليه', 'اهو', 'يابني', 'بيه', 'انتي'],
  'r:gulf': ['وش', 'ابي', 'ابيك', 'ياخي', 'مب', 'عساك', 'يبه', 'زين', 'هالحين', 'ويش', 'يالغلا', 'يالغالي', 'غلاك', 'هقيت'],
  'r:iq': ['شلون', 'هوايه', 'اريد', 'ماكو', 'اكو', 'يمه', 'شكو', 'ليش', 'عيوني', 'كلش', 'جا', 'هسه'],
  'r:lev': ['شو', 'هيك', 'كتير', 'بدي', 'هلق', 'منيح', 'هلا', 'لك', 'عنجد', 'يا ريت', 'حبيبتي'],
  'r:mag': ['بزاف', 'واش', 'راني', 'نتي', 'كيفاش', 'مزال', 'ديما', 'خويا', 'ماشي', 'حبيبتي', 'لالة', 'ولفي', 'زهري'],
};

class _Keyword {
  _Keyword(String raw)
      : stem = raw.endsWith('*'),
        phrase = raw.contains(' '),
        text = normalizeArabic(raw.replaceAll('*', ''));
  final bool stem;
  final bool phrase;
  final String text;
}

final Map<String, List<_Keyword>> _compiledKeywords = {
  for (final e in titleKeywords.entries) e.key: e.value.map(_Keyword.new).toList(),
};

final Map<String, Set<String>> _compiledDialect = {
  for (final e in dialectWords.entries) e.key: e.value.map(normalizeArabic).toSet(),
};

final RegExp _splitter = RegExp(r'[\s\-–—_,.،:;!?()\[\]"«»/|]+');

/// The words of a title, each with its common prefixes removed as variants.
List<Set<String>> titleTokens(String normalizedTitle) {
  final out = <Set<String>>[];
  for (final w in normalizedTitle.split(_splitter)) {
    if (w.isEmpty) continue;
    final v = <String>{w};
    for (final p in const ['وال', 'بال', 'فال', 'كال', 'لل', 'ال', 'و']) {
      if (w.length > p.length + 1 && w.startsWith(p)) v.add(w.substring(p.length));
    }
    out.add(v);
  }
  return out;
}

/// Tags suggested by the words of a title.
Set<String> keywordTags(String normalizedTitle, List<Set<String>> tokens) {
  final padded = ' $normalizedTitle ';
  final tags = <String>{};
  _compiledKeywords.forEach((tag, words) {
    for (final k in words) {
      bool hit;
      if (k.phrase) {
        hit = padded.contains(' ${k.text} ');
      } else if (k.stem) {
        hit = tokens.any((v) => v.any((t) => t.startsWith(k.text)));
      } else {
        hit = tokens.any((v) => v.contains(k.text));
      }
      if (hit) {
        tags.add(tag);
        break;
      }
    }
  });
  return tags;
}

/// Counts dialect words in a title, per region.
void countDialect(List<Set<String>> tokens, Map<String, int> counts) {
  _compiledDialect.forEach((region, words) {
    for (final v in tokens) {
      if (v.any(words.contains)) counts[region] = (counts[region] ?? 0) + 1;
    }
  });
}
