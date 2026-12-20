import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// One GBIF species suggestion while typing in Add Plant.
class SpeciesSuggestion {
  final String scientificName;
  final String family;
  final String rank;
  const SpeciesSuggestion(this.scientificName, this.family, this.rank);
}

/// Authentic-source information shown on plant details (item 17).
/// All sources are free and key-less; credits/links are shown in UI.
class PlantInfo {
  final String wikiExtract;
  final String wikiUrl;
  final String wikiLang;
  final String inatPhotoUrl;
  final String inatPhotoCredit;
  final String inatCommonName;
  final String inatUrl;
  final String gbifFamily;
  final String gbifGenus;
  final String gbifUrl;
  final String powoUrl;

  /// Full GBIF classification, Kingdom -> Species ('' when unknown).
  final String gbifKingdom;
  final String gbifPhylum;
  final String gbifClass;
  final String gbifOrder;
  final String gbifSpecies;

  /// Wikipedia "Uses / medicinal" and "Description / characteristics"
  /// sections (plain text, capped), '' when the article has none.
  final String wikiUses;
  final String wikiFeatures;

  const PlantInfo({
    this.wikiExtract = '',
    this.wikiUrl = '',
    this.wikiLang = '',
    this.inatPhotoUrl = '',
    this.inatPhotoCredit = '',
    this.inatCommonName = '',
    this.inatUrl = '',
    this.gbifFamily = '',
    this.gbifGenus = '',
    this.gbifUrl = '',
    this.powoUrl = '',
    this.gbifKingdom = '',
    this.gbifPhylum = '',
    this.gbifClass = '',
    this.gbifOrder = '',
    this.gbifSpecies = '',
    this.wikiUses = '',
    this.wikiFeatures = '',
  });

  bool get isEmpty =>
      wikiExtract.isEmpty && inatPhotoUrl.isEmpty && gbifFamily.isEmpty;

  Map<String, dynamic> toJson() => {
        'wikiExtract': wikiExtract,
        'wikiUrl': wikiUrl,
        'wikiLang': wikiLang,
        'inatPhotoUrl': inatPhotoUrl,
        'inatPhotoCredit': inatPhotoCredit,
        'inatCommonName': inatCommonName,
        'inatUrl': inatUrl,
        'gbifFamily': gbifFamily,
        'gbifGenus': gbifGenus,
        'gbifUrl': gbifUrl,
        'powoUrl': powoUrl,
        'gbifKingdom': gbifKingdom,
        'gbifPhylum': gbifPhylum,
        'gbifClass': gbifClass,
        'gbifOrder': gbifOrder,
        'gbifSpecies': gbifSpecies,
        'wikiUses': wikiUses,
        'wikiFeatures': wikiFeatures,
      };

  factory PlantInfo.fromJson(Map<String, dynamic> j) => PlantInfo(
        wikiExtract: j['wikiExtract'] as String? ?? '',
        wikiUrl: j['wikiUrl'] as String? ?? '',
        wikiLang: j['wikiLang'] as String? ?? '',
        inatPhotoUrl: j['inatPhotoUrl'] as String? ?? '',
        inatPhotoCredit: j['inatPhotoCredit'] as String? ?? '',
        inatCommonName: j['inatCommonName'] as String? ?? '',
        inatUrl: j['inatUrl'] as String? ?? '',
        gbifFamily: j['gbifFamily'] as String? ?? '',
        gbifGenus: j['gbifGenus'] as String? ?? '',
        gbifUrl: j['gbifUrl'] as String? ?? '',
        powoUrl: j['powoUrl'] as String? ?? '',
        gbifKingdom: j['gbifKingdom'] as String? ?? '',
        gbifPhylum: j['gbifPhylum'] as String? ?? '',
        gbifClass: j['gbifClass'] as String? ?? '',
        gbifOrder: j['gbifOrder'] as String? ?? '',
        gbifSpecies: j['gbifSpecies'] as String? ?? '',
        wikiUses: j['wikiUses'] as String? ?? '',
        wikiFeatures: j['wikiFeatures'] as String? ?? '',
      );
}

/// Free, key-less authentic data: GBIF (taxonomy), Wikipedia
/// (Bangla/English description), iNaturalist (photo + common name),
/// POWO (link; API access is limited). Results cached on-device.
class PlantInfoService {
  static const _timeout = Duration(seconds: 8);

  Future<List<SpeciesSuggestion>> gbifSuggest(String query) async {
    final q = query.trim();
    if (q.length < 3) return [];
    try {
      final uri = Uri.https('api.gbif.org', '/v1/species/suggest',
          {'q': q, 'rank': 'SPECIES', 'limit': '8'});
      final res = await http.get(uri).timeout(_timeout);
      if (res.statusCode != 200) return [];
      final list = jsonDecode(res.body) as List;
      final seen = <String>{};
      final out = <SpeciesSuggestion>[];
      for (final e in list) {
        final m = Map<String, dynamic>.from(e as Map);
        final name = (m['canonicalName'] ?? m['scientificName'] ?? '')
            .toString()
            .trim();
        if (name.isEmpty || !seen.add(name.toLowerCase())) continue;
        out.add(SpeciesSuggestion(
            name, (m['family'] ?? '').toString(), (m['rank'] ?? '').toString()));
      }
      return out;
    } catch (_) {
      return [];
    }
  }

  Future<PlantInfo> fetchInfo({
    required String scientificName,
    required String englishName,
    required String banglaName,
    required int lang, // 0 English, 1 Bangla
  }) async {
    final key =
        'plant_info_v2_${lang}_${scientificName.toLowerCase().replaceAll(' ', '_')}';
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString(key);
    if (cached != null) {
      try {
        return PlantInfo.fromJson(
            Map<String, dynamic>.from(jsonDecode(cached) as Map));
      } catch (_) {
        // Corrupt cache: fetch fresh below.
      }
    }
    final sci = scientificName.trim();
    final powo = sci.isEmpty
        ? ''
        : 'https://powo.science.kew.org/results?q=${Uri.encodeQueryComponent(sci)}';
    var wikiExtract = '', wikiUrl = '', wikiLang = '';
    var wikiUses = '', wikiFeatures = '';
    var inatPhoto = '', inatCredit = '', inatCommon = '', inatUrl = '';
    var gbifFamily = '', gbifGenus = '', gbifUrl = '';
    var gbifKingdom = '', gbifPhylum = '', gbifClass = '';
    var gbifOrder = '', gbifSpecies = '';

    // Wikipedia: Bangla first when UI is Bangla, else English;
    // scientific name is the most reliable title across languages.
    final wikiTries = lang == 1
        ? [
            ('bn', banglaName),
            ('bn', sci),
            ('en', sci),
            ('en', englishName),
          ]
        : [
            ('en', sci),
            ('en', englishName),
            ('bn', banglaName),
          ];
    for (final (code, title) in wikiTries) {
      if (title.trim().isEmpty) continue;
      // Full plain-text extract first: the complete intro for About,
      // plus Uses/Description sections when the article has them.
      try {
        final uri = Uri.https('$code.wikipedia.org', '/w/api.php', {
          'action': 'query',
          'prop': 'extracts',
          'explaintext': '1',
          'redirects': '1',
          'titles': title.trim(),
          'format': 'json',
        });
        final res = await http.get(uri).timeout(_timeout);
        if (res.statusCode == 200) {
          final m = Map<String, dynamic>.from(jsonDecode(res.body) as Map);
          final pages = ((m['query'] as Map?)?['pages'] as Map?) ?? const {};
          for (final page in pages.values) {
            if (page is! Map) continue;
            final full = (page['extract'] ?? '').toString().trim();
            if (full.isEmpty) continue;
            final intro = full.split(RegExp(r'\n==')).first.trim();
            if (intro.isEmpty) continue;
            wikiExtract = intro;
            wikiLang = code;
            final pageTitle = (page['title'] ?? title).toString();
            wikiUrl =
                'https://$code.wikipedia.org/wiki/${Uri.encodeComponent(pageTitle.replaceAll(' ', '_'))}';
            wikiUses = _wikiSection(full, const [
              'uses', 'use', 'medicinal', 'medicine', 'traditional medicine',
              'ব্যবহার', 'ঔষধি', 'ভেষজ ব্যবহার',
            ]);
            wikiFeatures = _wikiSection(full, const [
              'description', 'characteristics', 'morphology', 'cultivation',
              'ecology', 'বর্ণনা', 'বৈশিষ্ট্য', 'চাষ',
            ]);
            break;
          }
        }
      } catch (_) {
        // Fall through to the summary endpoint below.
      }
      if (wikiExtract.isNotEmpty) break;
      try {
        final uri = Uri.https('$code.wikipedia.org',
            '/api/rest_v1/page/summary/${Uri.encodeComponent(title.trim().replaceAll(' ', '_'))}');
        final res = await http.get(uri).timeout(_timeout);
        if (res.statusCode != 200) continue;
        final m = Map<String, dynamic>.from(jsonDecode(res.body) as Map);
        final extract = (m['extract'] ?? '').toString().trim();
        if (extract.isEmpty) continue;
        wikiExtract = extract;
        wikiLang = code;
        final urls = m['content_urls'];
        if (urls is Map && urls['desktop'] is Map) {
          wikiUrl = ((urls['desktop'] as Map)['page'] ?? '').toString();
        }
        break;
      } catch (_) {
        // Try next language/title.
      }
    }

    // iNaturalist taxa: photo + common name, with attribution.
    if (sci.isNotEmpty) {
      try {
        final uri = Uri.https('api.inaturalist.org', '/v1/taxa/autocomplete',
            {'q': sci, 'per_page': '5'});
        final res = await http.get(uri).timeout(_timeout);
        if (res.statusCode == 200) {
          final m = Map<String, dynamic>.from(jsonDecode(res.body) as Map);
          final results = (m['results'] as List?) ?? const [];
          Map<String, dynamic>? best;
          for (final e in results) {
            final r = Map<String, dynamic>.from(e as Map);
            if ((r['name'] ?? '').toString().toLowerCase() ==
                sci.toLowerCase()) {
              best = r;
              break;
            }
          }
          best ??= results.isEmpty
              ? null
              : Map<String, dynamic>.from(results.first as Map);
          if (best != null) {
            inatCommon =
                (best['preferred_common_name'] ?? '').toString();
            final id = best['id'];
            if (id != null) inatUrl = 'https://www.inaturalist.org/taxa/$id';
            final photo = best['default_photo'];
            if (photo is Map) {
              inatPhoto =
                  (photo['medium_url'] ?? photo['square_url'] ?? '')
                      .toString();
              inatCredit = (photo['attribution'] ?? '').toString();
            }
          }
        }
      } catch (_) {
        // Photo is optional.
      }
    }

    // GBIF species match: family/genus + taxon link.
    if (sci.isNotEmpty) {
      try {
        final uri = Uri.https(
            'api.gbif.org', '/v1/species/match', {'name': sci});
        final res = await http.get(uri).timeout(_timeout);
        if (res.statusCode == 200) {
          final m = Map<String, dynamic>.from(jsonDecode(res.body) as Map);
          gbifKingdom = (m['kingdom'] ?? '').toString();
          gbifPhylum = (m['phylum'] ?? '').toString();
          gbifClass = (m['class'] ?? '').toString();
          gbifOrder = (m['order'] ?? '').toString();
          gbifFamily = (m['family'] ?? '').toString();
          gbifGenus = (m['genus'] ?? '').toString();
          gbifSpecies = (m['species'] ?? m['canonicalName'] ?? '').toString();
          final usageKey = m['usageKey'];
          if (usageKey != null) {
            gbifUrl = 'https://www.gbif.org/species/$usageKey';
          }
        }
      } catch (_) {
        // Taxonomy extra is optional.
      }
    }

    final info = PlantInfo(
      wikiExtract: wikiExtract,
      wikiUrl: wikiUrl,
      wikiLang: wikiLang,
      inatPhotoUrl: inatPhoto,
      inatPhotoCredit: inatCredit,
      inatCommonName: inatCommon,
      inatUrl: inatUrl,
      gbifFamily: gbifFamily,
      gbifGenus: gbifGenus,
      gbifUrl: gbifUrl,
      powoUrl: powo,
      gbifKingdom: gbifKingdom,
      gbifPhylum: gbifPhylum,
      gbifClass: gbifClass,
      gbifOrder: gbifOrder,
      gbifSpecies: gbifSpecies,
      wikiUses: wikiUses,
      wikiFeatures: wikiFeatures,
    );
    if (!info.isEmpty) {
      await prefs.setString(key, jsonEncode(info.toJson()));
    }
    return info;
  }

  /// Plain-text Wikipedia section whose heading matches one of
  /// [names] (case-insensitive), capped so the on-device cache and
  /// the details page stay light. '' when absent.
  static String _wikiSection(String full, List<String> names) {
    final heading = RegExp(r'^==+\s*([^=]+?)\s*==+\s*$', multiLine: true);
    final matches = heading.allMatches(full).toList();
    for (var i = 0; i < matches.length; i++) {
      final title = matches[i].group(1)!.trim().toLowerCase();
      if (!names.any((n) => title == n || title.startsWith('$n '))) {
        continue;
      }
      final start = matches[i].end;
      final end = i + 1 < matches.length ? matches[i + 1].start : full.length;
      var body = full.substring(start, end).trim();
      // Drop any nested sub-headings, keep their text.
      body = body.replaceAll(RegExp(r'^==+[^=]*==+\s*$', multiLine: true), '');
      body = body.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
      if (body.length > 1400) body = '${body.substring(0, 1400).trim()}…';
      return body;
    }
    return '';
  }
}
