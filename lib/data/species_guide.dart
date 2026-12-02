import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';

class SpeciesGuideEntry {
  const SpeciesGuideEntry({
    required this.scientific,
    required this.family,
    required this.order,
    required this.birdAlbumSlug,
    required this.descZh,
    required this.funFactZh,
    required this.wikiZh,
    required this.wikiEn,
  });

  final String scientific;
  final String family;
  final String order;
  final String birdAlbumSlug;
  final String descZh;
  final String funFactZh;
  final String wikiZh;
  final String wikiEn;

  String get imageUrl => birdAlbumSlug.isNotEmpty
      ? 'https://birdalbum.com/img/b/$birdAlbumSlug.webp'
      : '';

  String birdAlbumUrl(bool isZh) {
    if (birdAlbumSlug.isEmpty) return 'https://birdalbum.com/';
    return isZh
        ? 'https://birdalbum.com/zh/birds/$birdAlbumSlug/'
        : 'https://birdalbum.com/birds/$birdAlbumSlug/';
  }

  String wikiUrl(bool isZh) => isZh ? wikiZh : wikiEn;

  factory SpeciesGuideEntry.fromJson(Map<String, dynamic> j) {
    return SpeciesGuideEntry(
      scientific: (j['s'] as String?) ?? '',
      family: (j['f'] as String?) ?? '',
      order: (j['o'] as String?) ?? '',
      birdAlbumSlug: (j['k'] as String?) ?? '',
      descZh: (j['d'] as String?) ?? '',
      funFactZh: (j['n'] as String?) ?? '',
      wikiZh: (j['wz'] as String?) ?? '',
      wikiEn: (j['we'] as String?) ?? '',
    );
  }
}

class SpeciesGuideStore {
  static List<SpeciesGuideEntry>? _entries;
  static final Map<String, String> _remoteBioCache = {};

  static final RegExp _answerRe = RegExp(
    r'<p\s+class="answer"[^>]*>(.*?)</p>',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _metaDescRe = RegExp(
    r'<meta\s+name="description"\s+content="([^"]+)"',
    caseSensitive: false,
  );
  static final RegExp _htmlTagRe = RegExp(r'<[^>]+>');

  static Future<List<SpeciesGuideEntry>> load() async {
    if (_entries != null) return _entries!;
    final raw = await rootBundle.loadString('assets/data/species_guide.json');
    final list = jsonDecode(raw) as List<dynamic>;
    _entries = list
        .map((e) => SpeciesGuideEntry.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
    return _entries!;
  }

  static String? cachedRemoteBio(String slug, bool isZh) {
    return _remoteBioCache['${isZh ? 'zh' : 'en'}:$slug'];
  }

  /// Fetches the concise one-paragraph species summary from birdalbum.com
  /// when no local offline description is available (or in English mode).
  static Future<String?> fetchRemoteBio(
    SpeciesGuideEntry entry,
    bool isZh,
  ) async {
    if (entry.birdAlbumSlug.isEmpty) return null;
    final key = '${isZh ? 'zh' : 'en'}:${entry.birdAlbumSlug}';
    if (_remoteBioCache.containsKey(key)) {
      return _remoteBioCache[key];
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final uri = Uri.parse(entry.birdAlbumUrl(isZh));
      final req = await client.getUrl(uri);
      req.headers.set(
        HttpHeaders.acceptLanguageHeader,
        isZh ? 'zh-CN,zh;q=0.9' : 'en-US,en;q=0.9',
      );
      final resp = await req.close().timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return null;
      final html = await resp.transform(utf8.decoder).join();

      String? text;
      final m = _answerRe.firstMatch(html);
      if (m != null) {
        text = _cleanHtml(m.group(1) ?? '');
      }
      if (text == null || text.isEmpty) {
        final md = _metaDescRe.firstMatch(html);
        if (md != null) {
          text = _cleanHtml(md.group(1) ?? '');
        }
      }
      if (text != null && text.isNotEmpty) {
        _remoteBioCache[key] = text;
        return text;
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static String _cleanHtml(String s) {
    return s
        .replaceAll(_htmlTagRe, '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}
