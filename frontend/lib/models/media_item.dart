class MediaItem {
  final String id;
  final String title;
  final String? originalTitle;
  final String? originalLanguage;
  final String type;
  final String poster;
  final String? banner;
  final String? year;
  final String? rating;
  final String? ratingSource;
  final String? ageRating;
  final String? quality;
  final String? duration;
  final String? overview;
  final List<String>? genres;
  final List<int>? seasons;

  MediaItem({
    required this.id,
    required this.title,
    this.originalTitle,
    this.originalLanguage,
    required this.type,
    required this.poster,
    this.banner,
    this.year,
    this.rating,
    this.ratingSource,
    this.ageRating,
    this.quality,
    this.duration,
    this.overview,
    this.genres,
    this.seasons,
  });

  factory MediaItem.fromJson(Map<String, dynamic> json) {
    return MediaItem(
      id: json['id'] ?? '',
      title: json['title'] ?? '',
      originalTitle: json['original_title'] ?? json['originalTitle'],
      originalLanguage: json['original_language'] ?? json['originalLanguage'],
      type: json['type'] ?? 'movie',
      poster: json['poster'] ?? '',
      banner: json['banner'],
      year: json['year'],
      rating: json['rating'],
      ratingSource: json['rating_source'] ?? 'TMDB',
      ageRating: json['age_rating'] ?? json['ageRating'],
      quality: json['quality'] ?? '1080p HD',
      duration: json['duration'],
      overview: json['overview'],
      genres: (json['genres'] as List<dynamic>?)?.map((e) => e.toString()).toList(),
      seasons: (json['seasons'] as List<dynamic>?)?.map((e) => (e as num).toInt()).toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'original_title': originalTitle,
        'original_language': originalLanguage,
        'type': type,
        'poster': poster,
        'banner': banner,
        'year': year,
        'rating': rating,
        'rating_source': ratingSource,
        'age_rating': ageRating,
        'quality': quality,
        'duration': duration,
        'overview': overview,
        'genres': genres,
        'seasons': seasons,
      };
}

class Episode {
  final String id;
  final int number;
  final int season;
  final String title;
  final String? overview;

  Episode({
    required this.id,
    required this.number,
    required this.season,
    required this.title,
    this.overview,
  });

  factory Episode.fromJson(Map<String, dynamic> json) {
    return Episode(
      id: json['id'] ?? '',
      number: json['number'] ?? 1,
      season: json['season'] ?? 1,
      title: json['title'] ?? '',
      overview: json['overview'],
    );
  }
}

class Server {
  final String id;
  final String name;
  final String? flag;
  final String? audio;
  final String? badge;

  Server({
    required this.id,
    required this.name,
    this.flag,
    this.audio,
    this.badge,
  });

  factory Server.fromJson(Map<String, dynamic> json) {
    return Server(
      id: json['id'] ?? '',
      name: json['name'] ?? '',
      flag: json['flag'],
      audio: json['audio'],
      badge: json['badge'],
    );
  }
}

class SubtitleTrack {
  final String url;
  final String lang;

  SubtitleTrack({required this.url, required this.lang});

  factory SubtitleTrack.fromJson(Map<String, dynamic> json) {
    return SubtitleTrack(
      url: json['url'] ?? '',
      lang: json['lang'] ?? 'English',
    );
  }
}

class StreamSource {
  final String url;
  final String quality;
  final bool isM3U8;

  StreamSource({
    required this.url,
    required this.quality,
    required this.isM3U8,
  });

  factory StreamSource.fromJson(Map<String, dynamic> json) {
    return StreamSource(
      url: json['url'] ?? '',
      quality: json['quality'] ?? 'auto',
      isM3U8: json['is_m3u8'] ?? true,
    );
  }
}

class StreamResult {
  final List<StreamSource> sources;
  final List<SubtitleTrack> subtitles;
  final Map<String, String> headers;

  StreamResult({
    required this.sources,
    required this.subtitles,
    required this.headers,
  });

  factory StreamResult.fromJson(Map<String, dynamic> json) {
    final rawSources = (json['sources'] as List<dynamic>?) ?? [];
    final rawSubs = (json['subtitles'] as List<dynamic>?) ?? [];
    final rawHeaders = (json['headers'] as Map<String, dynamic>?) ?? {};

    return StreamResult(
      sources: rawSources.map((e) => StreamSource.fromJson(e)).toList(),
      subtitles: rawSubs.map((e) => SubtitleTrack.fromJson(e)).toList(),
      headers: rawHeaders.map((k, v) => MapEntry(k, v.toString())),
    );
  }
}

/// Parses numeric vertical resolution (e.g. "1080p HD" -> 1080, "4K" -> 2160).
int parseSourceResolutionHeight(String quality) {
  final lower = quality.toLowerCase();
  if (lower.contains('2160') || lower.contains('4k')) return 2160;
  final m = RegExp(r'(\d{3,4})\s*p').firstMatch(lower);
  if (m != null) {
    return int.tryParse(m.group(1)!) ?? 0;
  }
  return 0;
}

/// Selects the best [StreamSource] matching [preferredQuality] (e.g. "Auto", "720p", "480p").
/// When [preferConcrete] is true (e.g. for downloads), non-Auto explicit resolution sources are preferred.
StreamSource pickPreferredQualitySource(
  List<StreamSource> sources,
  String preferredQuality, {
  bool preferConcrete = false,
}) {
  if (sources.isEmpty) {
    return StreamSource(url: '', quality: preferredQuality, isM3U8: true);
  }
  final pref = preferredQuality.trim().toLowerCase();
  final isAutoOrBest = pref.isEmpty || pref == 'auto' || pref.startsWith('best');
  final concrete = sources.where((s) => !s.quality.toLowerCase().startsWith('auto')).toList();

  if (isAutoOrBest) {
    if (preferConcrete && concrete.isNotEmpty) {
      concrete.sort((a, b) => parseSourceResolutionHeight(b.quality).compareTo(parseSourceResolutionHeight(a.quality)));
      return concrete.first;
    }
    return sources.first;
  }

  final targetH = parseSourceResolutionHeight(pref);
  final pool = concrete.isNotEmpty ? concrete : sources;

  if (targetH > 0) {
    // 1. Exact resolution match
    for (final s in pool) {
      if (parseSourceResolutionHeight(s.quality) == targetH) return s;
    }
    // 2. Highest available at or below target cap (ideal for data-saver)
    final atOrBelow = pool.where((s) {
      final h = parseSourceResolutionHeight(s.quality);
      return h > 0 && h <= targetH;
    }).toList()
      ..sort((a, b) => parseSourceResolutionHeight(b.quality).compareTo(parseSourceResolutionHeight(a.quality)));
    if (atOrBelow.isNotEmpty) return atOrBelow.first;

    // 3. Lowest available above target
    final above = pool.where((s) => parseSourceResolutionHeight(s.quality) > targetH).toList()
      ..sort((a, b) => parseSourceResolutionHeight(a.quality).compareTo(parseSourceResolutionHeight(b.quality)));
    if (above.isNotEmpty) return above.first;
  }

  return pool.first;
}
