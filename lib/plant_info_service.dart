import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// One GBIF species suggestion while typing in Add Plant.
/// Flowering/fruiting months from iNaturalist annotations
/// (South-Asia bbox, same threshold everywhere) — ONE source so
/// "Flowering now" and the plant profile always agree
/// (fix list 9 item 6).
class Phenology {
  final List<int> floweringCounts;
  final List<int> fruitingCounts;
  const Phenology(this.floweringCounts, this.fruitingCounts);
  static List<int> _months(List<int> counts) {
    if (counts.length < 12) return const [];
    final peak = counts.fold<int>(0, (a, b) => b > a ? b : a);
    if (peak == 0) return const [];
    return [
      for (var i = 0; i < 12; i++)
        if (counts[i] >= 3 && counts[i] >= peak * 0.1) i + 1
    ];
  }
  List<int> get floweringMonths => _months(floweringCounts);
  List<int> get fruitingMonths => _months(fruitingCounts);
  bool floweringIn(int month) => floweringMonths.contains(month);
}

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
  final List<String> inatPhotos;
  final List<String> inatPhotoCredits;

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
    this.inatPhotos = const [],
    this.inatPhotoCredits = const [],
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
        'inatPhotos': inatPhotos, 'inatPhotoCredits': inatPhotoCredits,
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
        inatPhotos: ((j['inatPhotos'] as List?) ?? const []).map((e) => e.toString()).toList(),
        inatPhotoCredits: ((j['inatPhotoCredits'] as List?) ?? const []).map((e) => e.toString()).toList(),
      );
}

/// Free, key-less authentic data: GBIF (taxonomy), Wikipedia
/// (Bangla/English description), iNaturalist (photo + common name),
/// POWO (link; API access is limited). Results cached on-device.
class PlantInfoService {
  static const _timeout = Duration(seconds: 6);

  /// In-memory suggestion cache: repeat queries (backspace /
  /// retype) return instantly instead of another ~1.5 s round trip.
  static final Map<String, Future<List<SpeciesSuggestion>>> _suggestCache =
      {};

  Future<List<SpeciesSuggestion>> gbifSuggest(String query) {
    final q = query.trim().toLowerCase();
    if (q.length < 2) return Future.value(const []);
    return _suggestCache.putIfAbsent(q, () => _gbifSuggest(q));
  }

  Future<List<SpeciesSuggestion>> _gbifSuggest(String q) async {
    try {
      // Plantae only (higherTaxonKey 6), 20 results so prefix
      // filtering still leaves a useful list.
      final uri = Uri.https('api.gbif.org', '/v1/species/suggest', {
        'q': q,
        'rank': 'SPECIES',
        'limit': '20',
        'higherTaxonKey': '6',
      });
      final res = await http.get(uri).timeout(_timeout);
      if (res.statusCode != 200) {
        _suggestCache.remove(q);
        return [];
      }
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
      if (out.isEmpty) _suggestCache.remove(q);
      return out;
    } catch (_) {
      _suggestCache.remove(q);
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
        'plant_info_v5_${lang}_${scientificName.toLowerCase().replaceAll(' ', '_')}';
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
    final inatPhotos = <String>[];
    final inatCredits = <String>[];
    bool isBangla(String v) => RegExp(r'[\u0980-\u09FF]').hasMatch(v);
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

    if (lang == 1 && wikiLang == 'en' && wikiExtract.isNotEmpty) {
      wikiExtract = await _translateBn(wikiExtract);
      if (wikiUses.isNotEmpty) wikiUses = await _translateBn(wikiUses);
      if (wikiFeatures.isNotEmpty) wikiFeatures = await _translateBn(wikiFeatures);
    }
    // iNaturalist taxa: photo + common name, with attribution.
    if (sci.isNotEmpty) {
      try {
        final uri = Uri.https('api.inaturalist.org', '/v1/taxa/autocomplete',
            {'q': sci, 'per_page': '5', 'locale': 'en'});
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
            autoEnglish = inatCommon;
            // Bangla/local names from iNaturalist taxonomy (locale bn).
            try {
              final bnUri = Uri.https('api.inaturalist.org', '/v1/taxa/autocomplete', {'q': sci, 'per_page': '5', 'locale': 'bn'});
              final bnRes = await http.get(bnUri).timeout(_timeout);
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
              if (inatPhoto.isNotEmpty) { inatPhotos.add(inatPhoto); inatCredits.add(inatCredit); }
            }
            // Full iNaturalist photo carousel for suggestion details.
            if (id != null) {
              try {
                final detailUri = Uri.https('api.inaturalist.org', '/v1/taxa/$id');
                final dr = await http.get(detailUri).timeout(_timeout);
                if (dr.statusCode == 200) {
                  final taxon = ((jsonDecode(dr.body)['results'] as List?) ?? const []).firstOrNull;
                  final taxonPhotos = taxon is Map ? ((taxon['taxon_photos'] as List?) ?? const []) : const [];
                  for (final tp in taxonPhotos) {
                    final ph = tp is Map ? tp['photo'] : null;
                    if (ph is! Map) continue;
                    final url = (ph['medium_url'] ?? ph['square_url'] ?? '').toString();
                    if (url.isEmpty || inatPhotos.contains(url)) continue;
                    inatPhotos.add(url);
                    inatCredits.add((ph['attribution'] ?? '').toString());
                    if (inatPhotos.length >= 10) break;
                  }
                }
              } catch (_) {}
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

    // Wikidata: Bangla/English labels, common name, height (P2048).
    if (sci.isNotEmpty) {
      try {
        final searchUri = Uri.https('www.wikidata.org', '/w/api.php', {'action':'wbsearchentities','search':sci,'language':'en','format':'json','limit':'3'});
        final sr = await http.get(searchUri).timeout(_timeout);
        if (sr.statusCode == 200) {
          final hits = (jsonDecode(sr.body)['search'] as List?) ?? const [];
          if (hits.isNotEmpty) {
            final qid = (hits.first as Map)['id'].toString();
            final entUri = Uri.https('www.wikidata.org', '/w/api.php', {'action':'wbgetentities','ids':qid,'props':'labels|aliases|claims','languages':'bn|en','format':'json'});
            final er = await http.get(entUri).timeout(_timeout);
            if (er.statusCode == 200) {
              final ent = ((jsonDecode(er.body)['entities'] as Map?)?[qid] as Map?) ?? const {};
              final labels = (ent['labels'] as Map?) ?? const {};
              final bnLabel = ((labels['bn'] as Map?)?['value'] ?? '').toString();
              if (autoBangla.isEmpty && isBangla(bnLabel)) autoBangla = bnLabel;
              if (autoEnglish.isEmpty) autoEnglish = ((labels['en'] as Map?)?['value'] ?? '').toString();
              final aliases = (ent['aliases'] as Map?) ?? const {};
              final bnAlias = (aliases['bn'] as List?) ?? const [];
              for (final a in bnAlias) {
                final v = ((a as Map)['value'] ?? '').toString();
                if (isBangla(v) && v != autoBangla) { autoLocal = v; break; }
              }
              final claims = (ent['claims'] as Map?) ?? const {};
              final heights = (claims['P2048'] as List?) ?? const [];
              if (heights.isNotEmpty) {
                final amount = (((heights.first as Map)['mainsnak'] as Map?)?['datavalue'] as Map?)?['value']?['amount'];
                autoHeight = double.tryParse(amount.toString().replaceAll('+',''));
              }
              final commons = (claims['P1843'] as List?) ?? const [];
              if (autoLocal.isEmpty && commons.isNotEmpty) {
                final v = (((commons.first as Map)['mainsnak'] as Map?)?['datavalue'] as Map?)?['value'];
                if (v is Map) {
                  final t = (v['text'] ?? '').toString();
                  // Local name is Bangladeshi only; foreign common
                  // names must never fill it.
                  if (isBangla(t)) autoLocal = t;
                }
              }
            }
          }
        }
      } catch (_) {}
    }
    // Habit: stronger multi-source inference (editable in form).
    // English Wikipedia text is fetched too when the UI extract is
    // Bangla, because habit keywords are far richer there. POWO's
    // API is bot-blocked, so family + Wikidata/iNat/Wikipedia carry it.
    var habitText = '$wikiExtract $wikiFeatures $wikiUses'.toLowerCase();
    if (wikiLang != 'en' && sci.isNotEmpty) {
      try {
        final uri = Uri.https('en.wikipedia.org', '/w/api.php', {
          'action': 'query', 'prop': 'extracts', 'explaintext': '1',
          'redirects': '1', 'titles': sci, 'format': 'json',
        });
        final res = await http.get(uri).timeout(_timeout);
        if (res.statusCode == 200) {
          final pages = ((jsonDecode(res.body)['query'] as Map?)?['pages'] as Map?) ?? const {};
          for (final page in pages.values) {
            if (page is Map) habitText += ' ${(page['extract'] ?? '').toString().toLowerCase()}';
          }
        }
      } catch (_) {}
    }
    final fam = gbifFamily.toLowerCase();
    if (fam == 'poaceae' || fam == 'cyperaceae' || RegExp(r'\b(grass|grasses|ঘাস)\b').hasMatch(habitText)) {
      autoHabit = 'Grass';
    } else if (RegExp(r'\b(climber|climbing|vine|liana|creeping|trailing|লতা)\b').hasMatch(habitText)) {
      autoHabit = habitText.contains('herbaceous') || habitText.contains('creeping herb') ? 'Herb' : 'Climber';
    } else if (RegExp(r'\b(shrub|shrubs|bush|গুল্ম)\b').hasMatch(habitText)) {
      autoHabit = 'Shrub';
    } else if (RegExp(r'\b(herb|herbaceous|perennial herb|annual herb|বীরুৎ)\b').hasMatch(habitText)) {
      autoHabit = 'Herb';
    } else if (fam == 'arecaceae' || RegExp(r'\b(tree|trees|বৃক্ষ)\b').hasMatch(habitText)) {
      autoHabit = 'Tree';
    }
    if (autoHeight == null) {
      final m = RegExp(r'(?:grow|grows|height of|reach|reaches|tall)[^.]{0,50}?(\d+(?:\.\d+)?)\s*(?:m|metres|meters)\b').firstMatch(habitText);
      if (m != null) autoHeight = double.tryParse(m.group(1)!);
    }
    if (autoHabit.isEmpty && autoHeight != null) {
      autoHabit = autoHeight > 5 ? 'Tree' : autoHeight >= 1.5 ? 'Shrub' : 'Herb';
    }
    if (!isBangla(autoBangla)) autoBangla = '';
    if (!isBangla(autoLocal)) autoLocal = '';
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
      inatPhotos: inatPhotos, inatPhotoCredits: inatCredits,
    );
    if (!info.isEmpty) {
      await prefs.setString(key, jsonEncode(info.toJson()));
    }
    return info;
  }


  /// Fast autofill-only fetch for Add Plant (fix list 7 item 4):
  /// GBIF, iNaturalist (en+bn), Wikidata and English Wikipedia run
  /// IN PARALLEL with a short timeout, instead of the sequential
  /// full-details chain. Cached like fetchInfo.
  Future<PlantInfo> fetchAutofill({
    required String scientificName,
    String englishName = '',
  }) async {
    final sci = scientificName.trim();
    if (sci.isEmpty) return const PlantInfo();
    final key =
        'plant_autofill_v2_${sci.toLowerCase().replaceAll(' ', '_')}';
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString(key);
    if (cached != null) {
      try {
        return PlantInfo.fromJson(
            Map<String, dynamic>.from(jsonDecode(cached) as Map));
      } catch (_) {}
    }
    const t = Duration(seconds: 6);
    Future<dynamic> getJson(Uri uri) async {
      try {
        final r = await http.get(uri).timeout(t);
        return r.statusCode == 200 ? jsonDecode(r.body) : null;
      } catch (_) {
        return null;
      }
    }

    final results = await Future.wait([
      getJson(Uri.https('api.gbif.org', '/v1/species/match', {'name': sci})),
      getJson(Uri.https('api.inaturalist.org', '/v1/taxa/autocomplete',
          {'q': sci, 'per_page': '5', 'locale': 'en'})),
      getJson(Uri.https('api.inaturalist.org', '/v1/taxa/autocomplete',
          {'q': sci, 'per_page': '5', 'locale': 'bn'})),
      getJson(Uri.https('www.wikidata.org', '/w/api.php', {
        'action': 'wbsearchentities', 'search': sci,
        'language': 'en', 'format': 'json', 'limit': '1'
      })),
      getJson(Uri.https('en.wikipedia.org', '/w/api.php', {
        'action': 'query', 'prop': 'extracts', 'explaintext': '1',
        'redirects': '1', 'titles': sci, 'format': 'json'
      })),
    ]);
    bool isBangla(String v) => RegExp(r'[\u0980-\u09FF]').hasMatch(v);
    var family = '', english = englishName, bangla = '', local = '';
    double? height;
    final gbif = results[0];
    if (gbif is Map) family = (gbif['family'] ?? '').toString();
    String inatName(dynamic body) {
      final list = body is Map ? (body['results'] as List?) ?? const [] : const [];
      for (final e in list) {
        final r = Map<String, dynamic>.from(e as Map);
        if ((r['name'] ?? '').toString().toLowerCase() == sci.toLowerCase()) {
          return (r['preferred_common_name'] ?? '').toString();
        }
      }
      return '';
    }
    final enName = inatName(results[1]);
    if (enName.isNotEmpty && !isBangla(enName)) english = enName;
    final bnName = inatName(results[2]);
    if (isBangla(bnName)) bangla = bnName;
    // Wikidata entity (labels/aliases/height) — one follow-up call.
    final wd = results[3];
    final hits = wd is Map ? (wd['search'] as List?) ?? const [] : const [];
    if (hits.isNotEmpty) {
      final qid = (hits.first as Map)['id'].toString();
      final entBody = await getJson(Uri.https('www.wikidata.org', '/w/api.php', {
        'action': 'wbgetentities', 'ids': qid,
        'props': 'labels|aliases|claims', 'languages': 'bn|en',
        'format': 'json'
      }));
      final ent = entBody is Map
          ? ((entBody['entities'] as Map?)?[qid] as Map?) ?? const {}
          : const {};
      final labels = (ent['labels'] as Map?) ?? const {};
      final bnLabel = ((labels['bn'] as Map?)?['value'] ?? '').toString();
      if (bangla.isEmpty && isBangla(bnLabel)) bangla = bnLabel;
      if (english.isEmpty) {
        english = ((labels['en'] as Map?)?['value'] ?? '').toString();
      }
      final aliases = (ent['aliases'] as Map?) ?? const {};
      for (final a in (aliases['bn'] as List?) ?? const []) {
        final v = ((a as Map)['value'] ?? '').toString();
        if (isBangla(v) && v != bangla) { local = v; break; }
      }
      final claims = (ent['claims'] as Map?) ?? const {};
      final heights = (claims['P2048'] as List?) ?? const [];
      if (heights.isNotEmpty) {
        final amount = (((heights.first as Map)['mainsnak'] as Map?)
            ?['datavalue'] as Map?)?['value']?['amount'];
        height = double.tryParse(amount.toString().replaceAll('+', ''));
      }
    }
    var habitText = '';
    final wiki = results[4];
    if (wiki is Map) {
      final pages = ((wiki['query'] as Map?)?['pages'] as Map?) ?? const {};
      for (final page in pages.values) {
        if (page is Map) {
          habitText += ' ${(page['extract'] ?? '').toString().toLowerCase()}';
        }
      }
    }
    var habit = '';
    final fam = family.toLowerCase();
    // Score habit keywords, weighted to the article opening where
    // Wikipedia states what the plant IS ("is a species of tree").
    final head = habitText.length > 1400
        ? habitText.substring(0, 1400)
        : habitText;
    int score(List<String> words) {
      var total = 0;
      for (final w in words) {
        total += RegExp('\\b$w\\b').allMatches(head).length * 2;
        total += RegExp('\\b$w\\b').allMatches(habitText).length;
      }
      return total;
    }
    final scores = <String, int>{
      'Grass': score(['grass', 'grasses']),
      'Climber': score(['climber', 'climbing', 'vine', 'liana']),
      'Shrub': score(['shrub', 'shrubs', 'bush']),
      'Herb': score(['herb', 'herbaceous', 'perennial plant', 'annual plant']),
      'Tree': score(['tree', 'trees']),
    };
    if (fam == 'poaceae' || fam == 'cyperaceae') scores['Grass'] = 99;
    if (fam == 'arecaceae') scores['Tree'] = 99;
    // "species of flowering tree/shrub/..." in the opening wins.
    final opening = RegExp(
            r'species of (?:flowering )?(tree|shrub|herb|climber|vine|grass)')
        .firstMatch(head);
    if (opening != null) {
      final w = opening.group(1)!;
      habit = w == 'vine'
          ? 'Climber'
          : '${w[0].toUpperCase()}${w.substring(1)}';
    } else {
      final best = scores.entries.reduce((a, b) => a.value >= b.value ? a : b);
      if (best.value > 0) habit = best.key;
    }
    if (height == null) {
      final m = RegExp(
              r'(?:grow|grows|height of|reach|reaches|tall)[^.]{0,50}?(\d+(?:\.\d+)?)\s*(?:m|metres|meters)\b')
          .firstMatch(habitText);
      if (m != null) height = double.tryParse(m.group(1)!);
    }
    if (habit.isEmpty && height != null) {
      habit = height > 5 ? 'Tree' : height >= 1.5 ? 'Shrub' : 'Herb';
    }
    final info = PlantInfo(
      gbifFamily: family,
      englishName: english,
      inatCommonName: enName,
      banglaName: isBangla(bangla) ? bangla : '',
      localName: isBangla(local) ? local : '',
      habit: habit,
      heightM: height,
    );
    if (habit.isNotEmpty) {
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
        final r = await http.get(uri).timeout(_timeout);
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
  /// 12-month iNaturalist series per bar label, for the interactive
  /// area graph (Sex / Flowers and Fruits / Leaves etc.).
  final Map<String, List<int>> monthly;
  const StatChart(this.titleEn, this.titleBn, this.bars, [this.monthly = const {}]);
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
    final key = 'inat_stats_v4_${sci.toLowerCase().replaceAll(' ', '_')}';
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
        ('Sex', 'লিঙ্গ', 9,
            [(10, 'Female'), (11, 'Male'), (20, 'Cannot Be Determined')]),
        ('Life Stage', 'জীবন পর্যায়', 1, [(2, 'Adult'), (8, 'Juvenile')]),
        ('Alive or Dead', 'জীবিত না মৃত', 17,
            [(18, 'Alive'), (19, 'Dead'), (20, 'Cannot Be Determined')]),
        ('Evidence of Presence', 'উপস্থিতির প্রমাণ', 22,
            [(24, 'Organism'), (26, 'Track'), (27, 'Bone'), (25, 'Scat')]),
      ];
      final charts = <StatChart>[];
      for (final (titleEn, titleBn, termId, values) in groups) {
        // Monthly histogram per annotation value: same interactive
        // area graph as Seasonality, tap/drag shows month + count.
        final series = await Future.wait(values.map((v) async {
          final months = List<int>.filled(12, 0);
          try {
            final uri = Uri.https('api.inaturalist.org',
                '/v1/observations/histogram', {
              'taxon_id': '$taxonId',
              'interval': 'month_of_year',
              'term_id': '$termId',
              'term_value_id': '${v.$1}',
            });
            final r = await http.get(uri).timeout(PlantInfoService._timeout);
            if (r.statusCode == 200) {
              final m = (jsonDecode(r.body)['results']?['month_of_year'] as Map?) ?? const {};
              m.forEach((k, val) { final i = int.tryParse(k.toString()); if (i != null && i >= 1 && i <= 12) months[i - 1] = (val as num).toInt(); });
            }
          } catch (_) {}
          return months;
        }));
        final bars = <(String, int)>[];
        final monthly = <String, List<int>>{};
        for (var i = 0; i < values.length; i++) {
          final total = series[i].fold<int>(0, (a, b) => a + b);
          if (total > 0) { bars.add((values[i].$2, total)); monthly[values[i].$2] = series[i]; }
        }
        if (bars.isNotEmpty) charts.add(StatChart(titleEn, titleBn, bars, monthly));
      }
      final stats = SpeciesStats(months, charts, taxonId, research);
      // Never cache an empty/partial result for 7 days: one bad
      // network open would hide the Flowers chart all week.
      if (charts.isNotEmpty) {
        await prefs.setString(key, _encodeStats(stats));
      }
      if (charts.isNotEmpty) {
        await prefs.setInt(
            '${key}_at', DateTime.now().millisecondsSinceEpoch);
      }
      return stats;
    } catch (_) {
      return null;
    }
  }

  Future<Phenology?> fetchPhenology(String scientificName) async {
    final sci = scientificName.trim();
    if (sci.isEmpty) return null;
    final prefs = await SharedPreferences.getInstance();
    final key = 'inat_phenology_v1_'
        '${sci.toLowerCase().replaceAll(' ', '_')}';
    final at = prefs.getInt('${key}_at') ?? 0;
    final cached = prefs.getString(key);
    if (cached != null &&
        DateTime.now().millisecondsSinceEpoch - at <
            const Duration(days: 30).inMilliseconds) {
      try {
        final j = jsonDecode(cached) as Map;
        List<int> conv(Object? v) =>
            [for (final e in (v as List? ?? const [])) (e as num).toInt()];
        return Phenology(conv(j['f']), conv(j['r']));
      } catch (_) {}
    }
    try {
      final taxaUri = Uri.https('api.inaturalist.org',
          '/v1/taxa/autocomplete', {'q': sci, 'per_page': '5'});
      final taxaRes =
          await http.get(taxaUri).timeout(PlantInfoService._timeout);
      if (taxaRes.statusCode != 200) return null;
      final taxa = (jsonDecode(taxaRes.body)['results'] as List?) ?? const [];
      int? taxonId;
      for (final t in taxa) {
        final m = Map<String, dynamic>.from(t as Map);
        if ((m['name'] ?? '').toString().toLowerCase().replaceAll('× ', '') ==
            sci.toLowerCase().replaceAll('× ', '')) {
          taxonId = (m['id'] as num).toInt();
          break;
        }
      }
      if (taxonId == null) return null;
      Future<List<int>> hist(String valueId) async {
        final uri = Uri.https(
            'api.inaturalist.org', '/v1/observations/histogram', {
          'taxon_id': '$taxonId', 'interval': 'month_of_year',
          'term_id': '12', 'term_value_id': valueId,
          // South-Asia bbox: global counts include the southern
          // hemisphere (December = summer there).
          'nelat': '35', 'nelng': '100', 'swlat': '5', 'swlng': '70',
        });
        final r = await http.get(uri).timeout(PlantInfoService._timeout);
        if (r.statusCode != 200) return List.filled(12, 0);
        final m =
            (jsonDecode(r.body)['results']?['month_of_year'] as Map?) ??
                const {};
        return [for (var i = 1; i <= 12; i++) (m['$i'] as num?)?.toInt() ?? 0];
      }
      final both = await Future.wait([hist('13'), hist('14')]);
      final phen = Phenology(both[0], both[1]);
      await prefs.setString(
          key, jsonEncode({'f': both[0], 'r': both[1]}));
      await prefs.setInt(
          '${key}_at', DateTime.now().millisecondsSinceEpoch);
      return phen;
    } catch (_) {
      return null;
    }
  }

  /// Current-month flowering count when in season, else 0;
  /// null when unknown. Derived from fetchPhenology so the
  /// dashboard and profile can never disagree.
  Future<int?> floweringThisMonth(String scientificName) async {
    final phen = await fetchPhenology(scientificName);
    if (phen == null) return null;
    final month = DateTime.now().month;
    return phen.floweringIn(month) ? phen.floweringCounts[month - 1] : 0;
  }

  /// True when iNaturalist Flowers data shows this species in
  /// flower in the current month but not in the previous month
  /// (month-of-year histogram, all years) — i.e. its flowering
  /// season is starting now. Null when unknown. Cached per month.
  Future<bool?> floweringSeasonStartedThisMonth(
      String scientificName) async {
    final sci = scientificName.trim();
    if (sci.isEmpty) return null;
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now();
    final month = now.month;
    final prevMonth = month == 1 ? 12 : month - 1;
    final key = 'inat_flowering_season_v2_${now.year}_$month'
        '_${sci.toLowerCase().replaceAll(' ', '_')}';
    final cached = prefs.getInt(key);
    if (cached != null) return cached < 0 ? null : cached == 1;
    try {
      final taxaUri = Uri.https('api.inaturalist.org',
          '/v1/taxa/autocomplete', {'q': sci, 'per_page': '5'});
      final taxaRes = await http.get(taxaUri).timeout(PlantInfoService._timeout);
      if (taxaRes.statusCode != 200) return null;
      final taxa = (jsonDecode(taxaRes.body)['results'] as List?) ?? const [];
      int? taxonId;
      for (final t in taxa) {
        final m = Map<String, dynamic>.from(t as Map);
        if ((m['name'] ?? '').toString().toLowerCase().replaceAll('× ', '') == sci.toLowerCase().replaceAll('× ', '')) {
          taxonId = (m['id'] as num).toInt(); break;
        }
      }
      if (taxonId == null) { await prefs.setInt(key, -1); return null; }
      final uri = Uri.https('api.inaturalist.org', '/v1/observations/histogram', {
        'taxon_id': '$taxonId', 'interval': 'month_of_year',
        'term_id': '12', 'term_value_id': '13',
        'nelat': '35', 'nelng': '100', 'swlat': '5', 'swlng': '70',
      });
      final r = await http.get(uri).timeout(PlantInfoService._timeout);
      if (r.statusCode != 200) return null;
      final m = (jsonDecode(r.body)['results']?['month_of_year'] as Map?) ?? const {};
      final current = (m['$month'] as num?)?.toInt() ?? 0;
      final previous = (m['$prevMonth'] as num?)?.toInt() ?? 0;
      final peak2 = m.values.fold<int>(0, (a, v) => (v as num).toInt() > a ? (v).toInt() : a);
      final started = peak2 > 0 && current >= 3 && current >= peak2 * 0.1 && previous < peak2 * 0.1;
      await prefs.setInt(key, started ? 1 : 0);
      return started;
    } catch (_) { return null; }
  }

  String _encodeStats(SpeciesStats s) => jsonEncode({
        'months': s.seasonality, 'research': s.researchGrade,
        'taxonId': s.taxonId,
        'charts': [
          for (final c in s.charts)
            {
              'en': c.titleEn,
              'bn': c.titleBn,
              'bars': [for (final b in c.bars) [b.$1, b.$2]],
              'monthly': c.monthly,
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
            ((c['monthly'] as Map?) ?? const {}).map((k, v) => MapEntry(k.toString(),
                ((v as List?) ?? const []).map((e) => (e as num).toInt()).toList())),
          )
      ],
      (m['taxonId'] as num?)?.toInt() ?? 0,
      ((m['research'] as List?) ?? const []).map((e) => (e as num).toInt()).toList(),
    );
  }
}
