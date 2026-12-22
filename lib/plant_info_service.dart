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
  final String banglaName;
  final String englishName;
  final String localName;
  final String habit;
  final double? heightM;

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
    this.banglaName = '',
    this.englishName = '',
    this.localName = '',
    this.habit = '',
    this.heightM,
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
        'banglaName': banglaName, 'englishName': englishName,
        'localName': localName, 'habit': habit, 'heightM': heightM,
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
        banglaName: j['banglaName'] as String? ?? '',
        englishName: j['englishName'] as String? ?? '',
        localName: j['localName'] as String? ?? '',
        habit: j['habit'] as String? ?? '',
        heightM: (j['heightM'] as num?)?.toDouble(),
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
      final res = await http.get(uri).timeout(PlantInfoService._timeout);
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
        'plant_info_v4_${lang}_${scientificName.toLowerCase().replaceAll(' ', '_')}';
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
    var autoBangla = '', autoEnglish = '', autoLocal = '', autoHabit = '';
    double? autoHeight;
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
        final res = await http.get(uri).timeout(PlantInfoService._timeout);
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
        final res = await http.get(uri).timeout(PlantInfoService._timeout);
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

    if (lang == 1 && wikiLang == 'en' && wikiExtract.isNotEmpty) {
      wikiExtract = await _translateBn(wikiExtract);
      if (wikiUses.isNotEmpty) wikiUses = await _translateBn(wikiUses);
      if (wikiFeatures.isNotEmpty) wikiFeatures = await _translateBn(wikiFeatures);
    }
    // iNaturalist taxa: photo + common name, with attribution.
    if (sci.isNotEmpty) {
      try {
        final uri = Uri.https('api.inaturalist.org', '/v1/taxa/autocomplete',
            {'q': sci, 'per_page': '5'});
        final res = await http.get(uri).timeout(PlantInfoService._timeout);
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
            autoEnglish = inatCommon;
            // Bangla/local names from iNaturalist taxonomy (locale bn).
            try {
              final bnUri = Uri.https('api.inaturalist.org', '/v1/taxa/autocomplete', {'q': sci, 'per_page': '5', 'locale': 'bn'});
              final bnRes = await http.get(bnUri).timeout(PlantInfoService._timeout);
              if (bnRes.statusCode == 200) {
                final bnResults = (jsonDecode(bnRes.body)['results'] as List?) ?? const [];
                for (final e in bnResults) {
                  final r = Map<String, dynamic>.from(e as Map);
                  if ((r['name'] ?? '').toString().toLowerCase() == sci.toLowerCase()) {
                    final n = (r['preferred_common_name'] ?? '').toString();
                    if (RegExp(r'[\u0980-\u09FF]').hasMatch(n)) autoBangla = n;
                    break;
                  }
                }
              }
            } catch (_) {}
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
        final res = await http.get(uri).timeout(PlantInfoService._timeout);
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

    // Wikidata: Bangla/English labels, common name, height (P2048).
    if (sci.isNotEmpty) {
      try {
        final searchUri = Uri.https('www.wikidata.org', '/w/api.php', {'action':'wbsearchentities','search':sci,'language':'en','format':'json','limit':'3'});
        final sr = await http.get(searchUri).timeout(PlantInfoService._timeout);
        if (sr.statusCode == 200) {
          final hits = (jsonDecode(sr.body)['search'] as List?) ?? const [];
          if (hits.isNotEmpty) {
            final qid = (hits.first as Map)['id'].toString();
            final entUri = Uri.https('www.wikidata.org', '/w/api.php', {'action':'wbgetentities','ids':qid,'props':'labels|aliases|claims','languages':'bn|en','format':'json'});
            final er = await http.get(entUri).timeout(PlantInfoService._timeout);
            if (er.statusCode == 200) {
              final ent = ((jsonDecode(er.body)['entities'] as Map?)?[qid] as Map?) ?? const {};
              final labels = (ent['labels'] as Map?) ?? const {};
              if (autoBangla.isEmpty) autoBangla = ((labels['bn'] as Map?)?['value'] ?? '').toString();
              if (autoEnglish.isEmpty) autoEnglish = ((labels['en'] as Map?)?['value'] ?? '').toString();
              final aliases = (ent['aliases'] as Map?) ?? const {};
              final bnAlias = (aliases['bn'] as List?) ?? const [];
              if (bnAlias.isNotEmpty) autoLocal = ((bnAlias.first as Map)['value'] ?? '').toString();
              final claims = (ent['claims'] as Map?) ?? const {};
              final heights = (claims['P2048'] as List?) ?? const [];
              if (heights.isNotEmpty) {
                final amount = (((heights.first as Map)['mainsnak'] as Map?)?['datavalue'] as Map?)?['value']?['amount'];
                autoHeight = double.tryParse(amount.toString().replaceAll('+',''));
              }
              final commons = (claims['P1843'] as List?) ?? const [];
              if (autoLocal.isEmpty && commons.isNotEmpty) {
                final v = (((commons.first as Map)['mainsnak'] as Map?)?['datavalue'] as Map?)?['value'];
                if (v is Map) autoLocal = (v['text'] ?? '').toString();
              }
            }
          }
        }
      } catch (_) {}
    }
    // Habit/height heuristic from Wikipedia text (editable in form).
    final wikiLow = '$wikiExtract $wikiFeatures'.toLowerCase();
    if (wikiLow.contains('shrub')) autoHabit = 'Shrub';
    else if (wikiLow.contains('climber') || wikiLow.contains('vine')) autoHabit = 'Climber';
    else if (wikiLow.contains('grass')) autoHabit = 'Grass';
    else if (wikiLow.contains('herb')) autoHabit = 'Herb';
    else if (wikiLow.contains('tree')) autoHabit = 'Tree';
    if (autoHeight == null) {
      final m = RegExp(r'(?:grow|grows|height of|reach|reaches)[^.]{0,40}?(\d+(?:\.\d+)?)\s*(?:m|metres|meters)\b').firstMatch(wikiLow);
      if (m != null) autoHeight = double.tryParse(m.group(1)!);
    }
    if (autoLocal.isEmpty) autoLocal = autoBangla;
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
      banglaName: autoBangla, englishName: autoEnglish,
      localName: autoLocal, habit: autoHabit, heightM: autoHeight,
    );
    if (!info.isEmpty) {
      await prefs.setString(key, jsonEncode(info.toJson()));
    }
    return info;
  }

  /// Free MyMemory translation EN->BN, chunked + caller caches result.
  Future<String> _translateBn(String text) async {
    final input = text.length > 2400 ? text.substring(0, 2400) : text;
    final chunks = <String>[]; var rest = input;
    while (rest.length > 450) { var cut = rest.lastIndexOf('. ', 450); if (cut < 200) cut = 450; chunks.add(rest.substring(0, cut + 1)); rest = rest.substring(cut + 1).trim(); }
    if (rest.isNotEmpty) chunks.add(rest);
    final out = <String>[];
    for (final c in chunks) {
      try {
        final uri = Uri.https('api.mymemory.translated.net', '/get', {'q': c, 'langpair': 'en|bn'});
        final r = await http.get(uri).timeout(PlantInfoService._timeout);
        final t = r.statusCode == 200 ? (jsonDecode(r.body)['responseData']?['translatedText'] ?? '').toString() : '';
        out.add(t.isEmpty ? c : t);
      } catch (_) { out.add(c); }
    }
    return out.join(' ');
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

/// One statistics chart: title key + (label, count) bars.
class StatChart {
  final String titleEn;
  final String titleBn;
  final List<(String, int)> bars;
  const StatChart(this.titleEn, this.titleBn, this.bars);
}

/// iNaturalist statistics for a species (fix list 2 item 5):
/// seasonality histogram + annotation breakdowns. Free, key-less.
/// Only charts with data are returned. Cached on-device 7 days.
class SpeciesStats {
  final List<int> seasonality; // 12 months, verifiable
  final List<int> researchGrade;
  final List<StatChart> charts;
  final int taxonId;
  const SpeciesStats(this.seasonality, this.charts, this.taxonId, [this.researchGrade = const []]);
}

extension SpeciesStatsService on PlantInfoService {
  Future<SpeciesStats?> fetchStats(String scientificName) async {
    final sci = scientificName.trim();
    if (sci.isEmpty) return null;
    final prefs = await SharedPreferences.getInstance();
    final key = 'inat_stats_v2_${sci.toLowerCase().replaceAll(' ', '_')}';
    final cachedAt = prefs.getInt('${key}_at') ?? 0;
    final cached = prefs.getString(key);
    if (cached != null &&
        DateTime.now().millisecondsSinceEpoch - cachedAt <
            7 * 24 * 3600 * 1000) {
      try {
        return _decodeStats(cached);
      } catch (_) {}
    }
    try {
      final taxaUri = Uri.https('api.inaturalist.org',
          '/v1/taxa/autocomplete', {'q': sci, 'per_page': '5'});
      final taxaRes = await http.get(taxaUri).timeout(PlantInfoService._timeout);
      if (taxaRes.statusCode != 200) return null;
      final taxa =
          (jsonDecode(taxaRes.body)['results'] as List?) ?? const [];
      int? taxonId;
      for (final t in taxa) {
        final m = Map<String, dynamic>.from(t as Map);
        if ((m['name'] ?? '').toString().toLowerCase() ==
            sci.toLowerCase()) {
          taxonId = (m['id'] as num).toInt();
          break;
        }
      }
      taxonId ??= taxa.isEmpty
          ? null
          : (Map<String, dynamic>.from(taxa.first as Map)['id'] as num)
              .toInt();
      if (taxonId == null) return null;

      Future<List<int>> histogram(Map<String, String> extra) async {
        final months = List<int>.filled(12, 0);
        try {
          final uri = Uri.https('api.inaturalist.org', '/v1/observations/histogram',
              {'taxon_id': '$taxonId', 'interval': 'month_of_year', ...extra});
          final r = await http.get(uri).timeout(PlantInfoService._timeout);
          if (r.statusCode == 200) {
            final m = (jsonDecode(r.body)['results']?['month_of_year'] as Map?) ?? const {};
            m.forEach((k, v) { final i = int.tryParse(k.toString()); if (i != null && i >= 1 && i <= 12) months[i - 1] = (v as num).toInt(); });
          }
        } catch (_) {}
        return months;
      }
      final both = await Future.wait([histogram({'verifiable': 'true'}), histogram({'quality_grade': 'research'})]);
      final months = both[0]; final research = both[1];

      // Annotation breakdowns: (term, value, labelEn, labelBn grouped)
      const groups = <(String, String, int, List<(int, String)>)>[
        ('Alive or Dead', 'জীবিত না মৃত', 17,
            [(18, 'Alive'), (19, 'Dead'), (20, 'Cannot Be Determined')]),
        ('Evidence of Presence', 'উপস্থিতির প্রমাণ', 22,
            [(24, 'Organism'), (26, 'Track'), (27, 'Bone'), (25, 'Scat')]),
        ('Life Stage', 'জীবন পর্যায়', 1, [(2, 'Adult'), (8, 'Juvenile')]),
        ('Sex', 'লিঙ্গ', 9,
            [(10, 'Female'), (11, 'Male'), (20, 'Cannot Be Determined')]),
        ('Flowers and Fruits', 'ফুল ও ফল', 12, [
          (13, 'Flowers'),
          (14, 'Fruits or Seeds'),
          (15, 'Flower Buds'),
          (21, 'No Flowers or Fruits')
        ]),
        ('Leaves', 'পাতা', 36, [
          (37, 'Breaking Leaf Buds'),
          (38, 'Green Leaves'),
          (39, 'Colored Leaves'),
          (40, 'No Live Leaves')
        ]),
      ];
      final charts = <StatChart>[];
      for (final (titleEn, titleBn, termId, values) in groups) {
        final counts = await Future.wait(values.map((v) async {
          try {
            final uri = Uri.https('api.inaturalist.org',
                '/v1/observations', {
              'taxon_id': '$taxonId',
              'term_id': '$termId',
              'term_value_id': '${v.$1}',
              'per_page': '0'
            });
            final r = await http.get(uri).timeout(PlantInfoService._timeout);
            if (r.statusCode != 200) return 0;
            return (jsonDecode(r.body)['total_results'] as num?)?.toInt() ??
                0;
          } catch (_) {
            return 0;
          }
        }));
        final bars = <(String, int)>[
          for (var i = 0; i < values.length; i++)
            if (counts[i] > 0) (values[i].$2, counts[i])
        ];
        if (bars.isNotEmpty) charts.add(StatChart(titleEn, titleBn, bars));
      }
      final stats = SpeciesStats(months, charts, taxonId, research);
      await prefs.setString(key, _encodeStats(stats));
      await prefs.setInt(
          '${key}_at', DateTime.now().millisecondsSinceEpoch);
      return stats;
    } catch (_) {
      return null;
    }
  }

  String _encodeStats(SpeciesStats s) => jsonEncode({
        'months': s.seasonality, 'research': s.researchGrade,
        'taxonId': s.taxonId,
        'charts': [
          for (final c in s.charts)
            {
              'en': c.titleEn,
              'bn': c.titleBn,
              'bars': [for (final b in c.bars) [b.$1, b.$2]]
            }
        ]
      });

  SpeciesStats _decodeStats(String raw) {
    final m = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    return SpeciesStats(
      ((m['months'] as List?) ?? const [])
          .map((e) => (e as num).toInt())
          .toList(),
      [
        for (final c in (m['charts'] as List?) ?? const [])
          StatChart(
            (c as Map)['en'].toString(),
            c['bn'].toString(),
            [
              for (final b in (c['bars'] as List?) ?? const [])
                ((b as List)[0].toString(), (b[1] as num).toInt())
            ],
          )
      ],
      (m['taxonId'] as num?)?.toInt() ?? 0,
      ((m['research'] as List?) ?? const []).map((e) => (e as num).toInt()).toList(),
    );
  }
}
