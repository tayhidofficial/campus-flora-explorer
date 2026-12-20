import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'models.dart';
import 'plant_info_service.dart';
import 'plant_repository.dart';
import 'seed_data.dart';
import 'supabase_config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Supabase.initialize(
      url: supabaseUrl,
      publishableKey: supabasePublishableKey,
    );
  } catch (_) {
    // Never block the app on backend setup: cached/sample data still opens.
  }
  runApp(const FloraApp());
}

const Color kGreen900 = Color(0xFF0B3D20);
const Color kGreen800 = Color(0xFF0D5C2E);
const Color kGreen700 = Color(0xFF0D7A38);
const Color kGreen100 = Color(0xFFE3F2E2);
const Color kBg = Color(0xFFF4F8F1);

const List<String> kRoles = [
  'Student',
  'Faculty Member',
  'Administrative Officer',
  'Office Staff',
  'Security Staff',
  'Alumni',
  'Visitor',
];
const List<String> kStudentLevels = [
  'Intermediate',
  'Honours',
  'Degree',
  'Masters'
];
const List<String> kGenders = ['Male', 'Female', 'Hijra (Third Gender)'];
const List<String> kConditions = ['Healthy', 'Damaged', 'Diseased', 'Dead'];
const List<String> kLandmarks = [
  'Administrative Building',
  'Bijoy 24 Hall',
  'Bijoy 24 Hall Playground',
  'BNCC Playground',
  'Botanical Garden',
  'Cafeteria',
  'Central Library',
  'Degree Gate',
  'Department of Bangla',
  'Department of Botany',
  'Department of Chemistry',
  'Department of Economics',
  'Department of Physics',
  'Department of Zoology',
  'Dormitory',
  'Gymnasium',
  'July 36 Hall',
  'Kamal Uddin Hall',
  'Kamal Uddin Math',
  'Main Campus',
  'Main Gate',
  "Principal's Residence",
  'Shaheed Minar',
  'Others',
];

List<String> avatarsForRole(String role) {
  switch (role) {
    case 'Faculty Member':
      return ['🎓', '📚', '🔬', '🌳', '🦉', '🌿', '🌺'];
    case 'Administrative Officer':
      return ['🏛️', '📋', '🖋️', '🌿', '🌳'];
    case 'Office Staff':
      return ['🗂️', '💼', '🖨️', '🌿', '🌼'];
    case 'Security Staff':
      return ['🛡️', '🔦', '🚪', '🌿', '🌳'];
    case 'Alumni':
      return ['🎓', '🌿', '📸', '🌺', '🍎'];
    case 'Visitor':
      return ['🧭', '🌼', '🦋', '🌿', '🌻'];
    default: // Student: plant / flower / fruit sets
      return [
        '🌱', '🌿', '🍃', '🌺', '🌻', '🌹', '🌷',
        '🍎', '🍊', '🍉', '🍇', '🍒', '🍍'
      ];
  }
}

Color habitColor(String habit) {
  switch (habit) {
    case 'Shrub':
      return const Color(0xFFE56B9F);
    case 'Herb':
      return const Color(0xFF3AA655);
    case 'Climber':
      return const Color(0xFF8E5BB5);
    default:
      return kGreen700;
  }
}

double haversineMeters(double lat1, double lng1, double lat2, double lng2) {
  const r = 6371000.0;
  final dLat = (lat2 - lat1) * math.pi / 180;
  final dLng = (lng2 - lng1) * math.pi / 180;
  final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(lat1 * math.pi / 180) *
          math.cos(lat2 * math.pi / 180) *
          math.sin(dLng / 2) *
          math.sin(dLng / 2);
  return 2 * r * math.asin(math.sqrt(a));
}

String formatDistance(double meters) {
  if (meters < 1000) return '${meters.round()} m';
  return '${(meters / 1000).toStringAsFixed(1)} km';
}

int walkMinutes(double meters) => math.max(1, (meters / 83.3).round());

String statusLabel(String status, int lang) {
  final map = <String, List<String>>{
    PlantStatus.pending: ['Pending', 'অপেক্ষমাণ'],
    PlantStatus.approved: ['Approved', 'অনুমোদিত'],
    PlantStatus.rejected: ['Rejected', 'বাতিল'],
    PlantStatus.needAttention: ['Need Attention', 'মনোযোগ প্রয়োজন'],
    PlantStatus.hidden: ['Hidden', 'লুকানো'],
  };
  return (map[status] ?? [status, status])[lang];
}

Color statusColor(String status) {
  switch (status) {
    case PlantStatus.approved:
      return kGreen700;
    case PlantStatus.rejected:
      return Colors.red.shade700;
    case PlantStatus.needAttention:
      return Colors.deepOrange;
    case PlantStatus.hidden:
      return Colors.grey;
    default:
      return Colors.orange.shade800;
  }
}

/// Tiny two-language label table: index 0 = English, 1 = Bangla.
class L {
  final int lang;
  const L(this.lang);
  String t(String key) => (_labels[key] ?? [key, key])[lang];
  static const Map<String, List<String>> _labels = {
    'home': ['Home', 'হোম'],
    'map': ['Map', 'মানচিত্র'],
    'more': ['More', 'আরও'],
    'contributions': ['My Contributions', 'আমার অবদান'],
    'species': ['Species', 'প্রজাতি'],
    'plants': ['Mapped plants', 'ম্যাপ করা গাছ'],
    'families': ['Families', 'পরিবার'],
    'floweringNow': ['Flowering now', 'এখন ফুল ফুটছে'],
    'nearYou': ['Near you', 'আপনার কাছে'],
    'exploreMap': ['Explore Map', 'মানচিত্র দেখুন'],
    'database': ['Plant Database', 'উদ্ভিদ ডাটাবেস'],
    'searchHint': [
      'Search Bangla, English or scientific name…',
      'বাংলা, ইংরেজি বা বৈজ্ঞানিক নাম খুঁজুন…'
    ],
    'navigate': ['Navigate', 'পথ দেখান'],
    'details': ['Details', 'বিস্তারিত'],
    'addPlant': ['Add Plant', 'গাছ যোগ করুন'],
    'favorites': ['Favorites', 'পছন্দের তালিকা'],
    'language': ['Language', 'ভাষা'],
    'about': ['About', 'অ্যাপ সম্পর্কে'],
    'developer': ['Developer', 'ডেভেলপার'],
    'license': ['License', 'লাইসেন্স'],
    'sampleData': ['Sample data', 'নমুনা ডেটা'],
    'all': ['All', 'সব'],
    'tree': ['Tree', 'গাছ'],
    'shrub': ['Shrub', 'গুল্ম'],
    'herb': ['Herb', 'ভেষজ'],
    'climber': ['Climber', 'লতা'],
    'flowering': ['Flowering', 'ফুল ফুটছে'],
    'family': ['Family', 'পরিবার'],
    'habit': ['Habit', 'প্রকৃতি'],
    'floweringSeason': ['Flowering', 'ফুল ফোটার সময়'],
    'fruiting': ['Fruiting', 'ফল ধরার সময়'],
    'native': ['Native', 'দেশি'],
    'introduced': ['Introduced', 'বিদেশি'],
    'location': ['Location', 'অবস্থান'],
    'distance': ['Distance', 'দূরত্ব'],
    'uses': ['Uses', 'ব্যবহার'],
    'save': ['Save', 'সংরক্ষণ'],
    'submitApproval': ['Submit for approval', 'অনুমোদনের জন্য জমা দিন'],
    'pendingApprovals': ['Pending approvals', 'অনুমোদনের অপেক্ষায়'],
    'admin': ['Admin', 'অ্যাডমিন'],
    'logout': ['Logout', 'লগআউট'],
    'login': ['Login', 'লগইন'],
    'signup': ['Create account', 'অ্যাকাউন্ট তৈরি করুন'],
    'skip': ['Skip for now', 'আপাতত এড়িয়ে যান'],
    'approve': ['Approve', 'অনুমোদন'],
    'reject': ['Reject', 'বাতিল'],
    'needAttention': ['Need Attention', 'মনোযোগ প্রয়োজন'],
    'profile': ['Profile', 'প্রোফাইল'],
    'settings': ['Settings', 'সেটিংস'],
    'report': ['Report / Suggest edit', 'রিপোর্ট / সংশোধনের পরামর্শ'],
    'edit': ['Edit', 'সম্পাদনা'],
    'refresh': ['Refresh', 'রিফ্রেশ'],
  };
}

class LangToggle extends StatelessWidget {
  final int lang;
  final ValueChanged<int> onChanged;
  const LangToggle({super.key, required this.lang, required this.onChanged});
  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: () => onChanged(lang == 0 ? 1 : 0),
      child: Text(lang == 0 ? 'বাংলা' : 'EN',
          style: const TextStyle(
              color: Colors.white, fontWeight: FontWeight.bold)),
    );
  }
}

/// Everything pages need from app state, rebuilt on each state change.
class AppData {
  final int lang;
  final List<Plant> plants;
  final List<Species> species;
  final Species Function(Plant) speciesOf;
  final Set<String> favorites;
  final UserProfile? profile;
  final bool isSignedIn;
  final bool isAdmin;
  final DataSource dataSource;
  final int queuedCount;
  final List<Plant> myPlants;
  final List<PlantReport> myReports;
  final List<Plant> adminPlants;
  final List<PlantReport> adminReports;
  final PlantRepository repo;
  final ValueChanged<int> onLangChange;
  final ValueChanged<String> onToggleFavorite;
  final Future<void> Function() onRefresh;
  final VoidCallback onAuthChanged;
  final VoidCallback onResetCampus;

  const AppData({
    required this.lang,
    required this.plants,
    required this.species,
    required this.speciesOf,
    required this.favorites,
    required this.profile,
    required this.isSignedIn,
    required this.isAdmin,
    required this.dataSource,
    required this.queuedCount,
    required this.myPlants,
    required this.myReports,
    required this.adminPlants,
    required this.adminReports,
    required this.repo,
    required this.onLangChange,
    required this.onToggleFavorite,
    required this.onRefresh,
    required this.onAuthChanged,
    required this.onResetCampus,
  });

  L get l => L(lang);
  int get attentionCount =>
      myPlants.where((p) => p.isNeedAttention || p.isRejected).length +
      myReports
          .where((r) =>
              r.status == PlantStatus.needAttention ||
              r.status == PlantStatus.rejected)
          .length;
}

void snack(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));
}

Future<void> openLink(BuildContext context, String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null) return;
  final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) snack(context, 'Could not open link');
}

class FloraApp extends StatefulWidget {
  const FloraApp({super.key});
  @override
  State<FloraApp> createState() => _FloraAppState();
}

class _FloraAppState extends State<FloraApp> {
  final PlantRepository _repo = PlantRepository();
  bool _loading = true;
  String _loadStatus = 'Loading your campus…';
  bool _campusSelected = false;
  bool _authSkipped = false;
  int _lang = 0;
  Set<String> _favorites = {};
  List<Plant> _remotePlants = [];
  List<Species> _remoteSpecies = [];
  List<Plant> _myPlants = [];
  List<PlantReport> _myReports = [];
  List<Plant> _adminPlants = [];
  List<PlantReport> _adminReports = [];
  List<QueuedSubmission> _queue = [];
  UserProfile? _profile;
  DataSource _dataSource = DataSource.sampleOnly;

  bool get _isAdmin => _repo.isAdminLoggedIn;
  bool get _isSignedIn => _repo.isSignedIn;

  List<Species> get _allSpecies => [
        ...seedSpecies,
        ..._remoteSpecies
            .where((s) => !seedSpecies.any((seed) => seed.id == s.id)),
        ..._queue.map((q) => q.species).where((s) =>
            !seedSpecies.any((seed) => seed.id == s.id) &&
            !_remoteSpecies.any((r) => r.id == s.id)),
        ..._myPlants
            .map((p) => _remoteSpecies.where((s) => s.id == p.speciesId))
            .expand((e) => e),
      ];

  List<Plant> get _plants {
    final seen = <String>{};
    return [
      ...seedPlants,
      ..._remotePlants.where((p) => p.isApproved),
      ..._queue.map((q) => q.plant).where((p) => p.isApproved),
    ].where((p) => seen.add(p.id)).toList();
  }

  List<Species> get _species {
    final approvedIds = _plants.map((p) => p.speciesId).toSet();
    final seen = <String>{};
    return _allSpecies
        .where((s) =>
            seedSpecies.any((seed) => seed.id == s.id) ||
            approvedIds.contains(s.id))
        .where((s) => seen.add(s.id))
        .toList();
  }

  Species speciesOf(Plant p) => _allSpecies.firstWhere(
        (s) => s.id == p.speciesId,
        orElse: () => Species(
          id: p.speciesId,
          englishName: 'Unknown species',
          banglaName: '',
          scientificName: '',
          family: '—',
          habit: 'Tree',
          floweringMonths: const [],
          fruiting: '—',
          native: true,
          description: '',
          uses: '',
        ),
      );

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final started = DateTime.now();
    void stage(String text) {
      if (mounted) setState(() => _loadStatus = text);
    }

    stage('Loading settings…');
    final prefs = await SharedPreferences.getInstance();
    final cache = await _repo.loadCache();
    final queue = await _repo.loadQueue();
    if (!mounted) return;
    setState(() {
      _campusSelected = prefs.getBool('campus_selected') ?? false;
      _authSkipped = prefs.getBool('auth_skipped') ?? false;
      _lang = prefs.getInt('lang') ?? 0;
      _favorites = (prefs.getStringList('favorites') ?? []).toSet();
      _queue = queue;
      if (cache != null) {
        _remotePlants = cache.approvedPlants;
        _remoteSpecies = cache.species;
        _dataSource = DataSource.cache;
      }
    });
    // Preload live plants, profile/session and queues behind the welcome
    // page. Offline/slow network must not trap the user here: after the
    // timeout we enter with cache/sample data, honestly labelled in-app.
    stage('Loading plants…');
    try {
      await _refresh().timeout(const Duration(seconds: 8));
    } catch (_) {
      // Cache/sample fallback already in state.
    }
    stage('Almost ready…');
    final elapsed = DateTime.now().difference(started);
    const minimum = Duration(milliseconds: 1200);
    if (elapsed < minimum) {
      await Future<void>.delayed(minimum - elapsed);
    }
    if (!mounted) return;
    setState(() => _loading = false);
  }

  Future<void> _refresh() async {
    if (_isSignedIn) await _repo.syncQueue();
    final queue = await _repo.loadQueue();
    try {
      final data = await _repo.fetchApproved();
      await _repo.saveCache(data);
      UserProfile? profile = _profile;
      var myPlants = _myPlants;
      var myReports = _myReports;
      var adminPlants = _adminPlants;
      var adminReports = _adminReports;
      if (_isSignedIn) {
        await _repo.refreshAdminStatus();
        profile = await _repo.fetchProfile() ?? profile;
        try {
          myPlants = await _repo.fetchMyPlants();
          myReports = await _repo.fetchMyReports();
        } catch (_) {}
      } else {
        profile = null;
        myPlants = [];
        myReports = [];
      }
      if (_isAdmin) {
        try {
          adminPlants = await _repo.fetchAdminQueue();
          adminReports = await _repo.fetchAdminReports();
        } catch (_) {}
      } else {
        adminPlants = [];
        adminReports = [];
      }
      if (!mounted) return;
      setState(() {
        _remotePlants = data.approvedPlants;
        _remoteSpecies = data.species;
        _profile = profile;
        _myPlants = myPlants;
        _myReports = myReports;
        _adminPlants = adminPlants;
        _adminReports = adminReports;
        _queue = queue;
        _dataSource = DataSource.online;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _queue = queue);
    }
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('campus_selected', _campusSelected);
    await prefs.setBool('auth_skipped', _authSkipped);
    await prefs.setInt('lang', _lang);
    await prefs.setStringList('favorites', _favorites.toList());
  }

  AppData get _data => AppData(
        lang: _lang,
        plants: _plants,
        species: _species,
        speciesOf: speciesOf,
        favorites: _favorites,
        profile: _profile,
        isSignedIn: _isSignedIn,
        isAdmin: _isAdmin,
        dataSource: _dataSource,
        queuedCount: _queue.length,
        myPlants: _myPlants,
        myReports: _myReports,
        adminPlants: _adminPlants,
        adminReports: _adminReports,
        repo: _repo,
        onLangChange: (v) {
          setState(() => _lang = v);
          _save();
        },
        onToggleFavorite: (id) {
          setState(() {
            if (!_favorites.remove(id)) _favorites.add(id);
          });
          _save();
        },
        onRefresh: _refresh,
        onAuthChanged: () {
          setState(() {});
          _refresh();
        },
        onResetCampus: () {
          setState(() => _campusSelected = false);
          _save();
        },
      );

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Campus Flora Explorer',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: kGreen700,
          primary: kGreen700,
          surface: Colors.white,
        ),
        scaffoldBackgroundColor: kBg,
        appBarTheme: const AppBarTheme(
          backgroundColor: kGreen800,
          foregroundColor: Colors.white,
        ),
      ),
      home: _loading
          ? WelcomePage(status: _loadStatus, lang: _lang)
          : !_campusSelected
              ? SelectCampusPage(onSelect: () {
                  setState(() => _campusSelected = true);
                  _save();
                })
              : (!_isSignedIn && !_authSkipped)
                  ? AuthPage(
                      data: _data,
                      onSkip: () {
                        setState(() => _authSkipped = true);
                        _save();
                      },
                      onDone: () {
                        setState(() {});
                        _refresh();
                      },
                    )
                  : MainShell(data: _data),
    );
  }
}

/// GPS Camera Pro-style welcome page: shown on every app start while
/// settings, cache, live plants and the profile/session preload behind it.
class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key, required this.status, required this.lang});
  final String status;
  final int lang;

  @override
  Widget build(BuildContext context) {
    final bn = lang == 1;
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [kGreen800, kGreen700, Color(0xFF2E7D32)],
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
            child: Column(
              children: [
                const Spacer(flex: 2),
                Container(
                  width: 148,
                  height: 148,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(36),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.22),
                        blurRadius: 24,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Image.asset('assets/icon/app_icon_1024.png',
                      fit: BoxFit.contain),
                ),
                const SizedBox(height: 28),
                const Text(
                  'Campus Flora Explorer',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.2,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  bn
                      ? 'সরকারি এডওয়ার্ড কলেজ, পাবনা'
                      : 'Government Edward College, Pabna',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      color: Colors.white70, fontSize: 16),
                ),
                const SizedBox(height: 10),
                Text(
                  bn
                      ? 'ক্যাম্পাসের প্রতিটি গাছ খুঁজুন, জানুন, পৌঁছান'
                      : 'Explore, learn and navigate to every campus plant',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      color: Colors.white60, fontSize: 13.5),
                ),
                const Spacer(flex: 2),
                const SizedBox(
                  width: 34,
                  height: 34,
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 3,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  status,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                ),
                const Spacer(),
                const Text(
                  'v1.1.0 · Md Tayhid Hasan',
                  style: TextStyle(color: Colors.white54, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class SelectCampusPage extends StatelessWidget {
  final VoidCallback onSelect;
  const SelectCampusPage({super.key, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(24, 64, 24, 32),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [kGreen900, kGreen700],
              ),
            ),
            child: Column(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: Image.asset('assets/icon/app_icon_1024.png',
                      width: 96, height: 96, fit: BoxFit.cover),
                ),
                const SizedBox(height: 16),
                const Text('Campus Flora\nExplorer',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                        height: 1.15)),
                const SizedBox(height: 10),
                const Text(
                    'Explore, Learn, and Document\nCampus Plant Diversity',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white70, fontSize: 15)),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Select Your Campus',
                      style:
                          TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  const Text(
                      'Shown only on first launch — your choice is remembered.',
                      style: TextStyle(color: Colors.black54)),
                  const SizedBox(height: 18),
                  Card(
                    elevation: 2,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                      side: const BorderSide(color: kGreen700, width: 2),
                    ),
                    child: ListTile(
                      contentPadding: const EdgeInsets.all(14),
                      leading: Container(
                        width: 58,
                        height: 58,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                              colors: [Color(0xFF7FC98F), kGreen800]),
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child:
                            const Icon(Icons.eco, color: Colors.white, size: 30),
                      ),
                      title: const Text('Government Edward College',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: const Text(
                          'Pabna, Bangladesh · সরকারি এডওয়ার্ড কলেজ'),
                      trailing: const CircleAvatar(
                        radius: 13,
                        backgroundColor: kGreen700,
                        child: Icon(Icons.check, size: 16, color: Colors.white),
                      ),
                      onTap: onSelect,
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Center(
                    child: Text('More campuses coming later',
                        style: TextStyle(color: Colors.black45, fontSize: 13)),
                  ),
                  const Spacer(),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: kGreen700,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: onSelect,
                      child: const Text('Continue →',
                          style: TextStyle(fontSize: 16)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Signup email rules: allowed domains only, one name part (>=3
/// letters) must appear before @, temporary mail blocked.
String? validateSignupEmail(String email, String fullName) {
  final e = email.trim().toLowerCase();
  final parts = e.split('@');
  if (parts.length != 2 || parts[0].isEmpty || !parts[1].contains('.')) {
    return 'Enter a valid email address';
  }
  final domain = parts[1];
  const temp = [
    'tempmail', 'temp-mail', 'mailinator', '10minutemail', 'guerrillamail',
    'yopmail', 'throwaway', 'fakeinbox', 'sharklasers', 'getnada'
  ];
  if (temp.any(domain.contains)) return 'Temporary email is not allowed';
  final allowed = domain == 'gmail.com' ||
      domain == 'yahoo.com' ||
      domain.startsWith('yahoo.') ||
      domain.endsWith('.edu') ||
      domain.endsWith('.bd');
  if (!allowed) {
    return 'Use a Gmail, Yahoo, .edu or .bd email to sign up';
  }
  final local = parts[0].replaceAll(RegExp(r'[^a-z]'), '');
  final nameParts = fullName
      .toLowerCase()
      .split(RegExp(r'[^a-z]+'))
      .where((p) => p.length >= 3)
      .toList();
  if (nameParts.isNotEmpty && !nameParts.any(local.contains)) {
    return 'Email should contain part of your full name';
  }
  return null;
}

bool departmentRequired(String role) =>
    !['Visitor', 'Alumni', 'Security Staff'].contains(role);

/// Profile fields shared by signup and edit-profile.
class ProfileForm extends StatefulWidget {
  final UserProfile? initial;
  final String email;
  final bool emailLocked;
  const ProfileForm({
    super.key,
    this.initial,
    this.email = '',
    this.emailLocked = false,
  });
  @override
  State<ProfileForm> createState() => ProfileFormState();
}

class ProfileFormState extends State<ProfileForm> {
  late final TextEditingController college;
  late final TextEditingController fullName;
  late final TextEditingController department;
  late final TextEditingController email;
  String role = 'Student';
  String studentLevel = 'Honours';
  String gender = 'Male';
  String avatar = '🌱';

  @override
  void initState() {
    super.initState();
    final i = widget.initial;
    college = TextEditingController(
        text: i?.college ?? 'Government Edward College');
    fullName = TextEditingController(text: i?.fullName ?? '');
    department = TextEditingController(text: i?.department ?? '');
    email = TextEditingController(text: widget.email);
    if (i != null) {
      role = i.role;
      studentLevel =
          i.studentLevel.isEmpty ? 'Honours' : i.studentLevel;
      gender = i.gender.isEmpty ? 'Male' : i.gender;
      avatar = i.avatar;
    }
  }

  @override
  void dispose() {
    college.dispose();
    fullName.dispose();
    department.dispose();
    email.dispose();
    super.dispose();
  }

  String? validate({required bool checkEmail}) {
    if (college.text.trim().length < 3) return 'Enter your college name';
    if (fullName.text.trim().length < 3) return 'Enter your full name';
    if (departmentRequired(role) && department.text.trim().length < 2) {
      return 'Enter your department';
    }
    if (checkEmail) {
      return validateSignupEmail(email.text, fullName.text);
    }
    return null;
  }

  UserProfile buildProfile(String id, String userEmail) => UserProfile(
        id: id,
        email: userEmail,
        college: college.text.trim(),
        fullName: fullName.text.trim(),
        department: department.text.trim(),
        role: role,
        studentLevel: role == 'Student' ? studentLevel : '',
        gender: gender,
        avatar: avatar,
      );

  InputDecoration _dec(String label, {String? hint}) => InputDecoration(
        labelText: label,
        hintText: hint,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      );

  @override
  Widget build(BuildContext context) {
    final avatars = avatarsForRole(role);
    if (!avatars.contains(avatar)) avatar = avatars.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
            controller: college,
            decoration: _dec('College name',
                hint: 'Government Edward College')),
        const SizedBox(height: 12),
        TextField(
            controller: fullName,
            decoration: _dec('Full Name', hint: 'e.g. Md Tayhid Hasan')),
        const SizedBox(height: 12),
        TextField(
          controller: department,
          decoration: _dec(
              departmentRequired(role)
                  ? 'Department'
                  : 'Department (optional)',
              hint: 'e.g. Botany'),
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                value: role,
                decoration: _dec('Role · পরিচয়'),
                items: kRoles
                    .map((r) => DropdownMenuItem(value: r, child: Text(r)))
                    .toList(),
                onChanged: (v) => setState(() {
                  role = v ?? role;
                  avatar = avatarsForRole(role).first;
                }),
              ),
            ),
            if (role == 'Student') ...[
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: studentLevel,
                  decoration: _dec('Level'),
                  items: kStudentLevels
                      .map(
                          (r) => DropdownMenuItem(value: r, child: Text(r)))
                      .toList(),
                  onChanged: (v) =>
                      setState(() => studentLevel = v ?? studentLevel),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          value: gender,
          decoration: _dec('Gender'),
          items: kGenders
              .map((r) => DropdownMenuItem(value: r, child: Text(r)))
              .toList(),
          onChanged: (v) => setState(() => gender = v ?? gender),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: email,
          enabled: !widget.emailLocked,
          keyboardType: TextInputType.emailAddress,
          decoration: _dec('Email',
              hint: 'Gmail / Yahoo / .edu / .bd'),
        ),
        const SizedBox(height: 16),
        const Text('Choose your avatar',
            style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: avatars
              .map((a) => ChoiceChip(
                    label: Text(a, style: const TextStyle(fontSize: 22)),
                    selected: avatar == a,
                    onSelected: (_) => setState(() => avatar = a),
                  ))
              .toList(),
        ),
      ],
    );
  }
}

/// Signup (profile -> 6-digit email code) and login (email code by
/// default, password as a generic alternative). Skip = browse only;
/// adding/reporting requires an account.
class AuthPage extends StatefulWidget {
  final AppData data;
  final VoidCallback? onSkip;
  final VoidCallback onDone;
  const AuthPage({super.key, required this.data, this.onSkip, required this.onDone});
  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final _formKey = GlobalKey<ProfileFormState>();
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _loginEmail = TextEditingController();
  bool _signupMode = true;
  bool _codeSent = false;
  bool _usePassword = false;
  bool _busy = false;
  String _pendingEmail = '';

  @override
  void dispose() {
    _code.dispose();
    _password.dispose();
    _loginEmail.dispose();
    super.dispose();
  }

  Future<void> _sendCode() async {
    String email;
    if (_signupMode) {
      final err = _formKey.currentState?.validate(checkEmail: true);
      if (err != null) {
        snack(context, err);
        return;
      }
      email = _formKey.currentState!.email.text.trim().toLowerCase();
    } else {
      email = _loginEmail.text.trim().toLowerCase();
      if (!email.contains('@')) {
        snack(context, 'Enter your email');
        return;
      }
    }
    setState(() => _busy = true);
    final ok = await widget.data.repo
        .sendEmailCode(email, createUser: _signupMode);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (ok) {
        _codeSent = true;
        _pendingEmail = email;
      }
    });
    snack(
        context,
        ok
            ? '6-digit code sent to $email'
            : 'Could not send code. Check email / try again later');
  }

  Future<void> _verify() async {
    setState(() => _busy = true);
    final ok =
        await widget.data.repo.verifyEmailCode(_pendingEmail, _code.text);
    if (!ok) {
      if (mounted) {
        setState(() => _busy = false);
        snack(context, 'Wrong or expired code');
      }
      return;
    }
    // Save profile right after signup verification.
    if (_signupMode && _formKey.currentState != null) {
      final uid = widget.data.repo.currentUserId;
      if (uid != null) {
        await widget.data.repo.saveProfile(
            _formKey.currentState!.buildProfile(uid, _pendingEmail));
      }
    }
    if (!mounted) return;
    setState(() => _busy = false);
    widget.onDone();
    if (Navigator.of(context).canPop()) Navigator.of(context).pop();
  }

  Future<void> _passwordLogin() async {
    if (!_loginEmail.text.contains('@') || _password.text.isEmpty) {
      snack(context, 'Enter your email and password');
      return;
    }
    setState(() => _busy = true);
    final ok = await widget.data.repo
        .passwordLogin(_loginEmail.text, _password.text);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      widget.onDone();
      if (Navigator.of(context).canPop()) Navigator.of(context).pop();
    } else {
      snack(context, 'Sign in failed. Check email and password');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.data.l;
    return Scaffold(
      appBar: AppBar(
        title: Text(_signupMode ? l.t('signup') : l.t('login')),
        actions: [
          LangToggle(
              lang: widget.data.lang,
              onChanged: widget.data.onLangChange),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Image.asset('assets/icon/app_icon_1024.png',
                  width: 84, height: 84, fit: BoxFit.cover),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            _signupMode
                ? 'Create your profile to add plants and track your contributions. A 6-digit code will be emailed — no password needed.'
                : 'Login with a 6-digit email code. Your profile and contributions will come back on any phone.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.black54),
          ),
          const SizedBox(height: 18),
          if (!_codeSent) ...[
            if (_signupMode)
              ProfileForm(key: _formKey)
            else ...[
              TextField(
                controller: _loginEmail,
                keyboardType: TextInputType.emailAddress,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'Email',
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () =>
                      setState(() => _usePassword = !_usePassword),
                  child: Text(_usePassword
                      ? 'Use email code instead'
                      : 'Use password instead'),
                ),
              ),
              if (_usePassword) ...[
                TextField(
                  controller: _password,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: 'Password',
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ],
            ],
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: kGreen700,
                    padding: const EdgeInsets.symmetric(vertical: 15)),
                onPressed: _busy
                    ? null
                    : (!_signupMode && _usePassword ? _passwordLogin : _sendCode),
                child: Text(_busy
                    ? 'Please wait…'
                    : (!_signupMode && _usePassword
                        ? 'Sign in'
                        : 'Send 6-digit code')),
              ),
            ),
          ] else ...[
            Text('Code sent to $_pendingEmail',
                style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            TextField(
              controller: _code,
              keyboardType: TextInputType.number,
              maxLength: 6,
              decoration: InputDecoration(
                labelText: '6-digit code',
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: kGreen700,
                    padding: const EdgeInsets.symmetric(vertical: 15)),
                onPressed: _busy ? null : _verify,
                child: Text(_busy ? 'Please wait…' : 'Verify & continue'),
              ),
            ),
            TextButton(
              onPressed: _busy ? null : _sendCode,
              child: const Text('Resend code'),
            ),
          ],
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => setState(() {
              _signupMode = !_signupMode;
              _codeSent = false;
            }),
            child: Text(_signupMode
                ? 'Already have an account? Login'
                : 'New here? Create account'),
          ),
          if (widget.onSkip != null)
            TextButton(
              onPressed: widget.onSkip,
              child: Text('${l.t('skip')} — browse only, '
                  'signup needed to add plants'),
            ),
        ],
      ),
    );
  }
}

class ProfilePage extends StatefulWidget {
  final AppData data;
  const ProfilePage({super.key, required this.data});
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final _formKey = GlobalKey<ProfileFormState>();
  bool _editing = false;
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final p = data.profile;
    return Scaffold(
      appBar: AppBar(
        title: Text(data.l.t('profile')),
        actions: [
          LangToggle(lang: data.lang, onChanged: data.onLangChange)
        ],
      ),
      body: !data.isSignedIn
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Login to see your profile'),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => AuthPage(
                            data: data, onDone: data.onAuthChanged),
                      ),
                    ),
                    child: Text(data.l.t('login')),
                  ),
                ],
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Center(
                  child: CircleAvatar(
                    radius: 42,
                    backgroundColor: kGreen100,
                    child: Text(p?.avatar ?? '🌱',
                        style: const TextStyle(fontSize: 40)),
                  ),
                ),
                const SizedBox(height: 12),
                if (!_editing) ...[
                  Text(p?.fullName.isNotEmpty == true
                          ? p!.fullName
                          : (data.repo.currentEmail ?? ''),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Text(
                    [
                      if (p != null) p.college,
                      if (p != null && p.department.isNotEmpty) p.department,
                      if (p != null)
                        p.role +
                            (p.studentLevel.isEmpty
                                ? ''
                                : ' · ${p.studentLevel}'),
                      if (p != null && p.gender.isNotEmpty) p.gender,
                      data.repo.currentEmail ?? '',
                    ].join('\n'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.black54),
                  ),
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    onPressed: () => setState(() => _editing = true),
                    icon: const Icon(Icons.edit),
                    label: Text(p == null
                        ? 'Complete profile'
                        : 'Edit profile'),
                  ),
                ] else ...[
                  ProfileForm(
                    key: _formKey,
                    initial: p,
                    email: data.repo.currentEmail ?? '',
                    emailLocked: true,
                  ),
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: _busy
                        ? null
                        : () async {
                            final err = _formKey.currentState
                                ?.validate(checkEmail: false);
                            if (err != null) {
                              snack(context, err);
                              return;
                            }
                            setState(() => _busy = true);
                            final uid = data.repo.currentUserId!;
                            final ok = await data.repo.saveProfile(
                                _formKey.currentState!.buildProfile(
                                    uid, data.repo.currentEmail ?? ''));
                            if (!context.mounted) return;
                            setState(() {
                              _busy = false;
                              if (ok) _editing = false;
                            });
                            snack(context,
                                ok ? 'Profile saved' : 'Could not save');
                            if (ok) data.onAuthChanged();
                          },
                    child: const Text('Save profile'),
                  ),
                ],
                const SizedBox(height: 24),
                OutlinedButton.icon(
                  onPressed: () async {
                    await data.repo.signOut();
                    data.onAuthChanged();
                    if (context.mounted) Navigator.of(context).pop();
                  },
                  icon: const Icon(Icons.logout),
                  label: Text(data.l.t('logout')),
                ),
              ],
            ),
    );
  }
}

class MainShell extends StatefulWidget {
  final AppData data;
  const MainShell({super.key, required this.data});
  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _tab = 0;

  Future<void> _addPlant() async {
    final data = widget.data;
    if (!data.isSignedIn) {
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => AuthPage(data: data, onDone: data.onAuthChanged),
      ));
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => AddPlantPage(data: data),
    ));
    await data.onRefresh();
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final l = data.l;
    final pages = [
      HomePage(data: data, onOpenMap: () => setState(() => _tab = 1)),
      MapPage(data: data),
      ContributionsPage(data: data),
      MorePage(data: data),
    ];
    return Scaffold(
      body: IndexedStack(index: _tab, children: pages),
      floatingActionButton: FloatingActionButton(
        backgroundColor: kGreen700,
        foregroundColor: Colors.white,
        onPressed: _addPlant,
        child: const Icon(Icons.add, size: 30),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      bottomNavigationBar: BottomAppBar(
        shape: const CircularNotchedRectangle(),
        notchMargin: 8,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            _navItem(0, Icons.home, l.t('home')),
            _navItem(1, Icons.map, l.t('map')),
            const SizedBox(width: 48),
            _navItem(2, Icons.eco, l.t('contributions'),
                badge: data.attentionCount),
            _navItem(3, Icons.more_horiz, l.t('more')),
          ],
        ),
      ),
    );
  }

  Widget _navItem(int index, IconData icon, String label, {int badge = 0}) {
    final selected = _tab == index;
    final color = selected ? kGreen700 : Colors.black54;
    return InkWell(
      onTap: () => setState(() => _tab = index),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Badge(
              isLabelVisible: badge > 0,
              label: Text('$badge'),
              child: Icon(icon, color: color),
            ),
            Text(label,
                style: TextStyle(
                    color: color,
                    fontSize: 11,
                    fontWeight:
                        selected ? FontWeight.bold : FontWeight.normal)),
          ],
        ),
      ),
    );
  }
}

class HomePage extends StatelessWidget {
  final AppData data;
  final VoidCallback onOpenMap;
  const HomePage({super.key, required this.data, required this.onOpenMap});

  @override
  Widget build(BuildContext context) {
    final l = data.l;
    final month = DateTime.now().month;
    final flowering = data.plants
        .where((p) => data.speciesOf(p).floweringIn(month))
        .toList();
    final families =
        data.species.map((s) => s.family).toSet().length;
    final sourceText = switch (data.dataSource) {
      DataSource.online => 'Live data from the online database',
      DataSource.cache => 'Offline — showing last cached online data',
      DataSource.sampleOnly => 'Sample seed data — field data coming',
    };
    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Campus Flora Explorer',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
            Text('Government Edward College, Pabna',
                style: TextStyle(fontSize: 12, color: Colors.white70)),
          ],
        ),
        actions: [
          LangToggle(lang: data.lang, onChanged: data.onLangChange),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: InkWell(
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => ProfilePage(data: data))),
              child: CircleAvatar(
                backgroundColor: Colors.white,
                child: Text(data.profile?.avatar ?? '👤',
                    style: const TextStyle(fontSize: 20)),
              ),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: data.onRefresh,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Hero card: gradient + pattern + supplied icon motif.
            // A real Edward College photo will replace the motif when
            // Tawhid supplies his own photo (no copyrighted web photo).
            Container(
              height: 168,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF7FC98F), kGreen800, kGreen900],
                ),
              ),
              child: Stack(
                children: [
                  Positioned(
                    right: -30,
                    top: -40,
                    child: CircleAvatar(
                        radius: 80,
                        backgroundColor: Colors.white.withOpacity(0.12)),
                  ),
                  Positioned(
                    right: 70,
                    bottom: -50,
                    child: CircleAvatar(
                        radius: 60,
                        backgroundColor: Colors.white.withOpacity(0.10)),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text('Explore your green campus',
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 24,
                                      fontWeight: FontWeight.bold)),
                              SizedBox(height: 6),
                              Text(
                                  'Map, search and navigate to every plant',
                                  style: TextStyle(color: Colors.white70)),
                              SizedBox(height: 6),
                              Text('সরকারি এডওয়ার্ড কলেজ, পাবনা',
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w600)),
                            ],
                          ),
                        ),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: Image.asset(
                              'assets/icon/app_icon_1024.png',
                              width: 92,
                              height: 92,
                              fit: BoxFit.cover),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(
                    data.dataSource == DataSource.online
                        ? Icons.cloud_done
                        : Icons.cloud_off,
                    size: 18,
                    color: kGreen700),
                const SizedBox(width: 6),
                Expanded(child: Text(sourceText)),
                if (data.queuedCount > 0)
                  Chip(label: Text('${data.queuedCount} waiting to sync')),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                _stat('${data.species.length}', l.t('species')),
                _stat('${data.plants.length}', l.t('plants')),
                _stat('$families', l.t('families')),
                _stat('${flowering.length}', l.t('floweringNow')),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                        backgroundColor: kGreen100,
                        foregroundColor: kGreen900,
                        padding: const EdgeInsets.symmetric(vertical: 14)),
                    onPressed: onOpenMap,
                    icon: const Icon(Icons.map),
                    label: Text(l.t('exploreMap')),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                        backgroundColor: kGreen100,
                        foregroundColor: kGreen900,
                        padding: const EdgeInsets.symmetric(vertical: 14)),
                    onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => PlantListPage(data: data))),
                    icon: const Icon(Icons.eco),
                    label: Text(l.t('database')),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Text(l.t('floweringNow'),
                style: const TextStyle(
                    fontSize: 19, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            SizedBox(
              height: 168,
              child: flowering.isEmpty
                  ? const Center(child: Text('—'))
                  : ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: flowering.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 12),
                      itemBuilder: (context, i) =>
                          _plantCard(context, flowering[i], width: 170),
                    ),
            ),
            const SizedBox(height: 20),
            Text(l.t('nearYou'),
                style: const TextStyle(
                    fontSize: 19, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            ...data.plants.take(6).map((p) => _plantTile(context, p)),
            const SizedBox(height: 70),
          ],
        ),
      ),
    );
  }

  Widget _stat(String value, String label) => Expanded(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
            child: Column(
              children: [
                Text(value,
                    style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: kGreen700)),
                Text(label,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12)),
              ],
            ),
          ),
        ),
      );

  Widget _plantCard(BuildContext context, Plant p, {double width = 170}) {
    final s = data.speciesOf(p);
    return InkWell(
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => PlantDetailsPage(data: data, plant: p))),
      child: Container(
        width: width,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              height: 82,
              decoration: BoxDecoration(
                color: habitColor(s.habit),
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(18)),
              ),
              child: const Center(
                  child: Icon(Icons.eco, color: Colors.white, size: 36)),
            ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${s.englishName} · ${s.banglaName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text(s.scientificName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontStyle: FontStyle.italic,
                          color: Colors.black54)),
                  if (p.sample)
                    Text(data.l.t('sampleData'),
                        style: const TextStyle(
                            fontSize: 11, color: Colors.orange)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _plantTile(BuildContext context, Plant p) {
    final s = data.speciesOf(p);
    final d = haversineMeters(campusLat, campusLng, p.lat, p.lng);
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: habitColor(s.habit),
          child: const Icon(Icons.eco, color: Colors.white),
        ),
        title: Text('${s.englishName} · ${s.banglaName}'),
        subtitle: Text(
            '${p.landmark} · ${formatDistance(d)}${p.sample ? ' · ${data.l.t('sampleData')}' : ''}'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => PlantDetailsPage(data: data, plant: p))),
      ),
    );
  }
}

class MapPage extends StatefulWidget {
  final AppData data;
  const MapPage({super.key, required this.data});
  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  final MapController _controller = MapController();
  final TextEditingController _search = TextEditingController();
  bool _satellite = false;
  String _filter = 'All';
  Plant? _selected;
  LatLng? _myPos;
  bool _navigating = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<Plant> get _visible {
    final q = _search.text.trim().toLowerCase();
    final month = DateTime.now().month;
    return widget.data.plants.where((p) {
      final s = widget.data.speciesOf(p);
      if (_filter == 'Tree' && s.habit != 'Tree') return false;
      if (_filter == 'Shrub' && s.habit != 'Shrub') return false;
      if (_filter == 'Herb' && s.habit != 'Herb') return false;
      if (_filter == 'Flowering' && !s.floweringIn(month)) return false;
      if (q.isEmpty) return true;
      return s.englishName.toLowerCase().contains(q) ||
          s.banglaName.contains(q) ||
          s.scientificName.toLowerCase().contains(q) ||
          p.landmark.toLowerCase().contains(q);
    }).toList();
  }

  Future<void> _locate() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        if (mounted) snack(context, 'Location permission needed');
        return;
      }
      final pos = await Geolocator.getCurrentPosition();
      if (!mounted) return;
      setState(() => _myPos = LatLng(pos.latitude, pos.longitude));
      _controller.move(_myPos!, 17);
    } catch (_) {
      if (mounted) snack(context, 'Could not get GPS location');
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final l = data.l;
    final visible = _visible;
    final origin = _myPos ?? const LatLng(campusLat, campusLng);
    return Scaffold(
      appBar: AppBar(
        title: Text(l.t('map')),
        actions: [
          LangToggle(lang: data.lang, onChanged: data.onLangChange),
          IconButton(
            icon: Icon(_satellite ? Icons.map : Icons.satellite_alt),
            tooltip: _satellite ? 'Map' : 'Satellite',
            onPressed: () => setState(() => _satellite = !_satellite),
          ),
        ],
      ),
      body: Stack(
        children: [
          FlutterMap(
            mapController: _controller,
            options: const MapOptions(
              initialCenter: LatLng(campusLat, campusLng),
              initialZoom: 17,
              minZoom: 14,
              maxZoom: 19,
            ),
            children: [
              TileLayer(
                urlTemplate: _satellite
                    ? 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}'
                    : 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.tayhidofficial.campus_flora_explorer',
              ),
              if (_navigating && _selected != null)
                PolylineLayer(polylines: [
                  Polyline(
                    points: [
                      origin,
                      LatLng(_selected!.lat, _selected!.lng)
                    ],
                    strokeWidth: 5,
                    color: kGreen700,
                  ),
                ]),
              MarkerLayer(
                markers: [
                  if (_myPos != null)
                    Marker(
                      point: _myPos!,
                      width: 22,
                      height: 22,
                      child: const Icon(Icons.my_location,
                          color: Colors.blue, size: 22),
                    ),
                  ...visible.map((p) {
                    final s = data.speciesOf(p);
                    return Marker(
                      point: LatLng(p.lat, p.lng),
                      width: 40,
                      height: 40,
                      child: GestureDetector(
                        onTap: () => setState(() {
                          _selected = p;
                          _navigating = false;
                        }),
                        child: Icon(Icons.location_on,
                            color: habitColor(s.habit), size: 38),
                      ),
                    );
                  }),
                ],
              ),
            ],
          ),
          Positioned(
            top: 10,
            left: 12,
            right: 12,
            child: Column(
              children: [
                Material(
                  elevation: 3,
                  borderRadius: BorderRadius.circular(16),
                  child: TextField(
                    controller: _search,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: l.t('searchHint'),
                      prefixIcon: const Icon(Icons.search),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 14),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final f in [
                        'All', 'Tree', 'Shrub', 'Herb', 'Flowering'
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(l.t(f.toLowerCase())),
                            selected: _filter == f,
                            onSelected: (_) => setState(() => _filter = f),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            right: 12,
            bottom: _selected == null ? 90 : 210,
            child: FloatingActionButton.small(
              heroTag: 'locate',
              backgroundColor: Colors.white,
              foregroundColor: kGreen700,
              onPressed: _locate,
              child: const Icon(Icons.my_location),
            ),
          ),
          if (_selected != null)
            Positioned(
              left: 12,
              right: 12,
              bottom: 84,
              child: _selectedCard(context, _selected!, origin),
            ),
        ],
      ),
    );
  }

  Widget _selectedCard(BuildContext context, Plant p, LatLng origin) {
    final data = widget.data;
    final s = data.speciesOf(p);
    final d = haversineMeters(
        origin.latitude, origin.longitude, p.lat, p.lng);
    return Card(
      elevation: 6,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: habitColor(s.habit),
                  child: const Icon(Icons.eco, color: Colors.white),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${s.englishName} · ${s.banglaName}',
                          style:
                              const TextStyle(fontWeight: FontWeight.bold)),
                      Text(
                          '${p.landmark} · ${formatDistance(d)} · ${walkMinutes(d)} min walk',
                          style: const TextStyle(color: Colors.black54)),
                      if (p.creditLabel.isNotEmpty)
                        Text(p.creditLabel,
                            style: const TextStyle(
                                fontSize: 12, color: kGreen700)),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() {
                    _selected = null;
                    _navigating = false;
                  }),
                ),
              ],
            ),
            if (_navigating)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text(
                    'Straight-line guide (campus walking paths not mapped yet)',
                    style: TextStyle(fontSize: 12, color: Colors.black54)),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                        backgroundColor: kGreen700),
                    onPressed: () => setState(() => _navigating = true),
                    icon: const Icon(Icons.navigation),
                    label: Text(data.l.t('navigate')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) =>
                                PlantDetailsPage(data: data, plant: p))),
                    child: Text(data.l.t('details')),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class PlantPhotoStrip extends StatelessWidget {
  final AppData data;
  final Plant plant;
  const PlantPhotoStrip({super.key, required this.data, required this.plant});

  @override
  Widget build(BuildContext context) {
    final paths = plant.allPhotoPaths;
    if (paths.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 190,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: paths.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, i) => FutureBuilder<String?>(
          future: data.repo.photoUrl(paths[i]),
          builder: (context, snap) {
            if (snap.data == null) {
              return Container(
                width: 240,
                decoration: BoxDecoration(
                    color: kGreen100,
                    borderRadius: BorderRadius.circular(16)),
                child: const Center(child: Icon(Icons.photo, size: 40)),
              );
            }
            return ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.network(snap.data!,
                  width: 240, height: 190, fit: BoxFit.cover),
            );
          },
        ),
      ),
    );
  }
}

class PlantDetailsPage extends StatefulWidget {
  final AppData data;
  final Plant plant;
  const PlantDetailsPage({super.key, required this.data, required this.plant});
  @override
  State<PlantDetailsPage> createState() => _PlantDetailsPageState();
}

class _PlantDetailsPageState extends State<PlantDetailsPage> {
  PlantInfo? _info;
  bool _loadingInfo = true;

  @override
  void initState() {
    super.initState();
    _loadInfo();
  }

  Future<void> _loadInfo() async {
    final s = widget.data.speciesOf(widget.plant);
    final info = await PlantInfoService().fetchInfo(
      scientificName: s.scientificName,
      englishName: s.englishName,
      banglaName: s.banglaName,
      lang: widget.data.lang,
    );
    if (!mounted) return;
    setState(() {
      _info = info;
      _loadingInfo = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final p = widget.plant;
    final s = data.speciesOf(p);
    final l = data.l;
    final d = haversineMeters(campusLat, campusLng, p.lat, p.lng);
    final fav = data.favorites.contains(p.id);
    return Scaffold(
      appBar: AppBar(
        title: Text(s.englishName),
        actions: [
          LangToggle(lang: data.lang, onChanged: data.onLangChange),
          IconButton(
            icon: Icon(fav ? Icons.favorite : Icons.favorite_border),
            onPressed: () => data.onToggleFavorite(p.id),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          PlantPhotoStrip(data: data, plant: p),
          if (p.allPhotoPaths.isNotEmpty) const SizedBox(height: 14),
          if (_info != null && _info!.inatPhotoUrl.isNotEmpty) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Image.network(_info!.inatPhotoUrl,
                  height: 210, width: double.infinity, fit: BoxFit.cover),
            ),
            if (_info!.inatPhotoCredit.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Photo: ${_info!.inatPhotoCredit} · iNaturalist',
                    style:
                        const TextStyle(fontSize: 11, color: Colors.black54)),
              ),
            const SizedBox(height: 12),
          ],
          Text('${s.englishName} · ${s.banglaName}',
              style:
                  const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
          Text(s.scientificName,
              style: const TextStyle(
                  fontStyle: FontStyle.italic,
                  fontSize: 16,
                  color: Colors.black54)),
          if (p.sample)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Chip(
                  label: Text(l.t('sampleData')),
                  backgroundColor: Colors.orange.shade100),
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _chip(l.t('family'), s.family),
              _chip(l.t('habit'), s.habit),
              _chip(l.t('floweringSeason'), s.floweringLabel),
              _chip(l.t('fruiting'), s.fruiting),
              _chip(s.native ? l.t('native') : l.t('introduced'), ''),
              _chip(l.t('location'), p.landmark),
              _chip(l.t('distance'),
                  '${formatDistance(d)} · ${walkMinutes(d)} min'),
              if (p.localName.isNotEmpty) _chip('Local name', p.localName),
              _chip('Condition', p.condition),
              if (p.quantityUncountable)
                _chip('Quantity', 'Many (uncountable)')
              else if (p.quantity != null)
                _chip('Quantity', '${p.quantity}'),
            ],
          ),
          const SizedBox(height: 16),
          if (s.description.isNotEmpty) Text(s.description),
          if (s.uses.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('${l.t('uses')}: ${s.uses}'),
          ],
          if (p.notes.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('Notes: ${p.notes}'),
          ],
          if (p.threats.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('Threats: ${p.threats}',
                style: TextStyle(color: Colors.red.shade700)),
          ],
          if (p.creditLabel.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(p.creditLabel,
                style: const TextStyle(
                    color: kGreen700, fontWeight: FontWeight.w600)),
          ],
          const SizedBox(height: 20),
          const Text('From authentic sources',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          if (_loadingInfo)
            const LinearProgressIndicator(color: kGreen700)
          else if (_info == null || _info!.isEmpty)
            const Text(
                'Online information could not be loaded (offline?). Local data above still works.')
          else ...[
            if (_info!.wikiExtract.isNotEmpty) Text(_info!.wikiExtract),
            if (_info!.inatCommonName.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('iNaturalist common name: ${_info!.inatCommonName}'),
            ],
            if (_info!.gbifFamily.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                  'GBIF taxonomy: family ${_info!.gbifFamily}${_info!.gbifGenus.isEmpty ? '' : ', genus ${_info!.gbifGenus}'}'),
            ],
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (_info != null && _info!.wikiUrl.isNotEmpty)
                _linkChip(context, Icons.menu_book, 'Wikipedia',
                    _info!.wikiUrl),
              if (_info != null && _info!.inatUrl.isNotEmpty)
                _linkChip(context, Icons.photo_camera, 'iNaturalist',
                    _info!.inatUrl),
              if (_info != null && _info!.gbifUrl.isNotEmpty)
                _linkChip(
                    context, Icons.account_tree, 'GBIF', _info!.gbifUrl),
              if (_info != null && _info!.powoUrl.isNotEmpty)
                _linkChip(context, Icons.local_florist, 'POWO (Kew)',
                    _info!.powoUrl),
            ],
          ),
          const SizedBox(height: 22),
          if (!p.sample)
            OutlinedButton.icon(
              onPressed: () async {
                if (!data.isSignedIn) {
                  await Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => AuthPage(
                          data: data, onDone: data.onAuthChanged)));
                  return;
                }
                if (!context.mounted) return;
                final ok = await showReportDialog(context, data, p);
                if (ok && context.mounted) {
                  snack(context,
                      'Report submitted for admin approval');
                  data.onRefresh();
                }
              },
              icon: const Icon(Icons.flag_outlined),
              label: Text(l.t('report')),
            ),
          const SizedBox(height: 30),
        ],
      ),
    );
  }

  Widget _chip(String label, String value) => Chip(
        label: Text(value.isEmpty ? label : '$label: $value'),
        backgroundColor: kGreen100,
      );

  Widget _linkChip(
          BuildContext context, IconData icon, String label, String url) =>
      ActionChip(
        avatar: Icon(icon, size: 18, color: kGreen700),
        label: Text(label),
        onPressed: () => openLink(context, url),
      );
}

Future<bool> showReportDialog(
    BuildContext context, AppData data, Plant plant) async {
  final s = data.speciesOf(plant);
  var type = 'Suggest edit';
  final message = TextEditingController();
  final suggestedLandmark = TextEditingController();
  final suggestedNotes = TextEditingController();
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setLocal) => AlertDialog(
        title: Text(data.l.t('report')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${s.englishName} · ${plant.landmark}'),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: type,
                decoration: const InputDecoration(labelText: 'Type'),
                items: const [
                  'Suggest edit',
                  'Wrong location',
                  'Wrong identification',
                  'Plant removed',
                  'Plant damaged',
                  'Other'
                ]
                    .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                    .toList(),
                onChanged: (v) => setLocal(() => type = v ?? type),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: message,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'What is wrong / what should change?',
                  hintText:
                      'e.g. This is actually a Jarul, not Krishnachura…',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: suggestedLandmark,
                decoration: const InputDecoration(
                    labelText: 'Suggested landmark (optional)'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: suggestedNotes,
                decoration: const InputDecoration(
                    labelText: 'Suggested notes (optional)'),
              ),
              const SizedBox(height: 8),
              const Text(
                  'Admin approval is required before any change takes effect.',
                  style: TextStyle(fontSize: 12, color: Colors.black54)),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              if (message.text.trim().length < 3) {
                snack(context, 'Write a short message');
                return;
              }
              final report = PlantReport(
                id: 'r${DateTime.now().millisecondsSinceEpoch}',
                plantId: plant.id,
                plantName: '${s.englishName} · ${s.banglaName}',
                reporterId: data.repo.currentUserId,
                reporterName: data.profile?.fullName ?? '',
                department: data.profile?.department ?? '',
                reportType: type,
                message: message.text.trim(),
                suggested: {
                  if (suggestedLandmark.text.trim().isNotEmpty)
                    'landmark': suggestedLandmark.text.trim(),
                  if (suggestedNotes.text.trim().isNotEmpty)
                    'notes': suggestedNotes.text.trim(),
                },
              );
              final ok = await data.repo.submitReport(report);
              if (context.mounted) Navigator.of(context).pop(ok);
            },
            child: const Text('Submit'),
          ),
        ],
      ),
    ),
  );
  return result ?? false;
}

class PlantListPage extends StatefulWidget {
  final AppData data;
  final bool favoritesOnly;
  const PlantListPage({super.key, required this.data, this.favoritesOnly = false});
  @override
  State<PlantListPage> createState() => _PlantListPageState();
}

class _PlantListPageState extends State<PlantListPage> {
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final q = _search.text.trim().toLowerCase();
    final plants = data.plants.where((p) {
      if (widget.favoritesOnly && !data.favorites.contains(p.id)) {
        return false;
      }
      if (q.isEmpty) return true;
      final s = data.speciesOf(p);
      return s.englishName.toLowerCase().contains(q) ||
          s.banglaName.contains(q) ||
          s.scientificName.toLowerCase().contains(q) ||
          s.family.toLowerCase().contains(q) ||
          p.landmark.toLowerCase().contains(q);
    }).toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.favoritesOnly
            ? data.l.t('favorites')
            : data.l.t('database')),
        actions: [
          LangToggle(lang: data.lang, onChanged: data.onLangChange)
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: data.l.t('searchHint'),
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16)),
              ),
            ),
          ),
          Expanded(
            child: plants.isEmpty
                ? const Center(child: Text('No plants found'))
                : ListView.builder(
                    itemCount: plants.length,
                    itemBuilder: (context, i) {
                      final p = plants[i];
                      final s = data.speciesOf(p);
                      return Card(
                        margin: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 5),
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: habitColor(s.habit),
                            child:
                                const Icon(Icons.eco, color: Colors.white),
                          ),
                          title: Text('${s.englishName} · ${s.banglaName}'),
                          subtitle: Text(
                              '${s.scientificName} · ${s.family}\n${p.landmark}${p.sample ? ' · Sample' : ''}'),
                          isThreeLine: true,
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                  builder: (_) => PlantDetailsPage(
                                      data: data, plant: p))),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class AddPlantPage extends StatefulWidget {
  final AppData data;

  /// When set, edits this plant (owner resubmit or admin edit).
  final Plant? editing;
  final bool adminEdit;
  const AddPlantPage(
      {super.key, required this.data, this.editing, this.adminEdit = false});
  @override
  State<AddPlantPage> createState() => _AddPlantPageState();
}

class _AddPlantPageState extends State<AddPlantPage> {
  final _english = TextEditingController();
  final _bangla = TextEditingController();
  final _scientific = TextEditingController();
  final _family = TextEditingController();
  final _lat = TextEditingController(text: '$campusLat');
  final _lng = TextEditingController(text: '$campusLng');
  final _otherLandmark = TextEditingController();
  final _notes = TextEditingController();
  final _localName = TextEditingController();
  final _threats = TextEditingController();
  final _quantity = TextEditingController(text: '1');
  String? _speciesId;
  bool _newSpecies = false;
  String _habit = 'Tree';
  String _landmark = 'Main Campus';
  String _condition = 'Healthy';
  bool _uncountable = false;
  bool _busy = false;
  String _gpsNote = 'Campus centre (tap GPS to use your location)';
  final List<String> _photoFiles = [];
  List<SpeciesSuggestion> _suggestions = [];
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    if (e != null) {
      _speciesId = e.speciesId;
      _lat.text = e.lat.toStringAsFixed(5);
      _lng.text = e.lng.toStringAsFixed(5);
      if (kLandmarks.contains(e.landmark)) {
        _landmark = e.landmark;
      } else {
        _landmark = 'Others';
        _otherLandmark.text = e.landmark;
      }
      _notes.text = e.notes;
      _localName.text = e.localName;
      _threats.text = e.threats;
      _condition = e.condition;
      _uncountable = e.quantityUncountable;
      if (e.quantity != null) _quantity.text = '${e.quantity}';
      _gpsNote = 'Existing location';
    } else if (widget.data.species.isNotEmpty) {
      _speciesId = widget.data.species.first.id;
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    for (final c in [
      _english, _bangla, _scientific, _family, _lat, _lng,
      _otherLandmark, _notes, _localName, _threats, _quantity
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  InputDecoration _dec(String label, {String? hint}) => InputDecoration(
        labelText: label,
        hintText: hint,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      );

  void _gbifLookup(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () async {
      final results = await PlantInfoService().gbifSuggest(q);
      if (mounted) setState(() => _suggestions = results);
    });
  }

  Future<String?> _compress(String path) async {
    try {
      var quality = 72;
      String? out;
      for (var attempt = 0; attempt < 3; attempt++) {
        final target =
            '${Directory.systemTemp.path}/cfe_${DateTime.now().millisecondsSinceEpoch}_$attempt.jpg';
        final result = await FlutterImageCompress.compressAndGetFile(
          path,
          target,
          quality: quality,
          minWidth: 1280,
          minHeight: 1280,
          format: CompressFormat.jpeg,
        );
        if (result == null) return path;
        out = result.path;
        final size = await File(out).length();
        if (size <= 1000000) return out;
        quality -= 18;
      }
      return out;
    } catch (_) {
      return path;
    }
  }

  Future<void> _pickPhotos() async {
    if (_photoFiles.length >= 3) {
      snack(context, 'Maximum 3 photos');
      return;
    }
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera),
              title: const Text('Camera'),
              onTap: () => Navigator.of(context).pop(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: const Text('Gallery (up to 3)'),
              onTap: () => Navigator.of(context).pop(ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;
    final picker = ImagePicker();
    final picked = <XFile>[];
    try {
      if (source == ImageSource.gallery) {
        picked.addAll(await picker.pickMultiImage(
            maxWidth: 1920, maxHeight: 1920, imageQuality: 88));
      } else {
        final one = await picker.pickImage(
            source: source,
            maxWidth: 1920,
            maxHeight: 1920,
            imageQuality: 88);
        if (one != null) picked.add(one);
      }
    } catch (_) {
      if (mounted) snack(context, 'Photo picker failed');
      return;
    }
    setState(() => _busy = true);
    for (final file in picked) {
      if (_photoFiles.length >= 3) break;
      final compressed = await _compress(file.path);
      if (compressed != null) _photoFiles.add(compressed);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _gps() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        if (mounted) snack(context, 'Location permission needed');
        return;
      }
      final pos = await Geolocator.getCurrentPosition();
      if (!mounted) return;
      setState(() {
        _lat.text = pos.latitude.toStringAsFixed(5);
        _lng.text = pos.longitude.toStringAsFixed(5);
        _gpsNote =
            'GPS ±${pos.accuracy.round()} m — check the point before saving';
      });
    } catch (_) {
      if (mounted) snack(context, 'Could not get GPS location');
    }
  }

  Species _buildSpecies() {
    if (!_newSpecies && _speciesId != null) {
      final pool = [
        ...widget.data.species,
        if (widget.editing != null) widget.data.speciesOf(widget.editing!),
      ];
      return pool.firstWhere((s) => s.id == _speciesId,
          orElse: () => pool.first);
    }
    final slug = _scientific.text
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
    return Species(
      id: slug.isEmpty
          ? 'sp${DateTime.now().millisecondsSinceEpoch}'
          : slug,
      englishName: _english.text.trim(),
      banglaName: _bangla.text.trim(),
      scientificName: _scientific.text.trim(),
      family: _family.text.trim().isEmpty ? '—' : _family.text.trim(),
      habit: _habit,
      floweringMonths: const [],
      fruiting: '—',
      native: true,
      description: '',
      uses: '',
    );
  }

  Future<void> _save() async {
    final data = widget.data;
    final lat = double.tryParse(_lat.text.trim());
    final lng = double.tryParse(_lng.text.trim());
    if (lat == null || lng == null) {
      snack(context, 'Enter valid latitude / longitude');
      return;
    }
    if (_newSpecies &&
        (_english.text.trim().isEmpty || _scientific.text.trim().isEmpty)) {
      snack(context, 'New species needs English + scientific name');
      return;
    }
    final landmark =
        _landmark == 'Others' ? _otherLandmark.text.trim() : _landmark;
    if (landmark.isEmpty) {
      snack(context, 'Write the landmark name');
      return;
    }
    final species = _buildSpecies();
    final profile = data.profile;
    final editing = widget.editing;
    final plant = Plant(
      id: editing?.id ?? 'p${DateTime.now().millisecondsSinceEpoch}',
      speciesId: species.id,
      lat: lat,
      lng: lng,
      landmark: landmark,
      notes: _notes.text.trim(),
      status: widget.adminEdit && editing != null
          ? editing.status
          : data.isAdmin && editing == null
              ? PlantStatus.approved
              : PlantStatus.pending,
      contributorName: editing?.contributorName.isNotEmpty == true
          ? editing!.contributorName
          : (data.isAdmin
              ? 'Md Tayhid Hasan'
              : (profile?.fullName ?? '')),
      department: editing?.department.isNotEmpty == true
          ? editing!.department
          : (data.isAdmin ? 'Admin' : (profile?.department ?? '')),
      ownerId: editing?.ownerId ?? data.repo.currentUserId,
      quantity: _uncountable ? null : int.tryParse(_quantity.text.trim()),
      quantityUncountable: _uncountable,
      condition: _condition,
      localName: _localName.text.trim(),
      threats: _threats.text.trim(),
      photoPaths: editing?.photoPaths ?? const [],
    );
    setState(() => _busy = true);
    bool ok;
    if (editing != null) {
      ok = await data.repo
          .updatePlant(plant, species, photoFiles: _photoFiles);
      if (ok && widget.adminEdit) {
        // Admin edit-then-approve happens from Admin details; here
        // the edit is saved and status stays for review buttons.
      }
    } else {
      ok = await data.repo
          .submitPlant(plant, species, photoFiles: _photoFiles);
      // Admin's own plant publishes immediately: move photos to
      // approved/ via the review path.
      if (ok && data.isAdmin && plant.isApproved) {
        final fresh = await data.repo.fetchApproved();
        final mine = fresh.approvedPlants
            .where((p) => p.id == plant.id)
            .toList();
        if (mine.isNotEmpty) {
          await data.repo.reviewPlant(plant.id, PlantStatus.approved,
              plant: mine.first);
        }
      }
    }
    if (!mounted) return;
    setState(() => _busy = false);
    await data.onRefresh();
    if (!mounted) return;
    snack(
        context,
        editing != null
            ? (ok ? 'Saved & resubmitted for approval' : 'Could not save')
            : ok
                ? (plant.isApproved
                    ? 'Published to the map'
                    : 'Submitted — pending admin approval')
                : 'Offline: saved on this phone, will sync automatically');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final editing = widget.editing;
    return Scaffold(
      appBar: AppBar(
        title: Text(editing == null
            ? data.l.t('addPlant')
            : '${data.l.t('edit')} — ${data.speciesOf(editing).englishName}'),
        actions: [
          LangToggle(lang: data.lang, onChanged: data.onLangChange)
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.amber.shade50,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.amber.shade200),
            ),
            child: Text(data.isAdmin && editing == null
                ? 'As admin, your plant publishes straight to the online map, credited to Md Tayhid Hasan, Admin.'
                : 'Your plant goes to admin approval first. Approved plants appear on every phone with your name credit.'),
          ),
          const SizedBox(height: 16),
          const Text('Photos (max 3: whole plant / leaf / flower-fruit)',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          if (editing != null && editing.allPhotoPaths.isNotEmpty)
            PlantPhotoStrip(data: data, plant: editing),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (var i = 0; i < _photoFiles.length; i++)
                Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.file(File(_photoFiles[i]),
                          width: 100, height: 100, fit: BoxFit.cover),
                    ),
                    Positioned(
                      right: 2,
                      top: 2,
                      child: InkWell(
                        onTap: () =>
                            setState(() => _photoFiles.removeAt(i)),
                        child: const CircleAvatar(
                          radius: 13,
                          backgroundColor: Colors.black54,
                          child: Icon(Icons.close,
                              size: 15, color: Colors.white),
                        ),
                      ),
                    ),
                  ],
                ),
              if (_photoFiles.length < 3)
                InkWell(
                  onTap: _busy ? null : _pickPhotos,
                  child: Container(
                    width: 100,
                    height: 100,
                    decoration: BoxDecoration(
                      color: kGreen100,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: kGreen700),
                    ),
                    child: const Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.add_a_photo, color: kGreen700),
                        SizedBox(height: 4),
                        Text('Add photo', style: TextStyle(fontSize: 12)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('New species (not in list)'),
            value: _newSpecies,
            onChanged: (v) => setState(() => _newSpecies = v),
          ),
          if (!_newSpecies)
            DropdownButtonFormField<String>(
              value: _speciesId,
              decoration: _dec('Species'),
              items: [
                ...data.species,
                if (editing != null &&
                    !data.species.any((s) => s.id == editing.speciesId))
                  data.speciesOf(editing),
              ]
                  .map((s) => DropdownMenuItem(
                        value: s.id,
                        child: Text(
                            '${s.englishName} · ${s.banglaName} (${s.scientificName})',
                            overflow: TextOverflow.ellipsis),
                      ))
                  .toList(),
              onChanged: (v) => setState(() => _speciesId = v),
            )
          else ...[
            TextField(
                controller: _english,
                decoration: _dec('English name', hint: 'e.g. Krishnachura')),
            const SizedBox(height: 12),
            TextField(
                controller: _bangla,
                decoration: _dec('Bangla name', hint: 'যেমন কৃষ্ণচূড়া')),
            const SizedBox(height: 12),
            TextField(
              controller: _scientific,
              onChanged: _gbifLookup,
              decoration: _dec('Scientific name (GBIF check)',
                  hint: 'Start typing, e.g. Delonix…'),
            ),
            if (_suggestions.isNotEmpty)
              Card(
                child: Column(
                  children: _suggestions
                      .map((s) => ListTile(
                            dense: true,
                            title: Text(s.scientificName,
                                style: const TextStyle(
                                    fontStyle: FontStyle.italic)),
                            subtitle: Text(s.family),
                            onTap: () => setState(() {
                              _scientific.text = s.scientificName;
                              if (s.family.isNotEmpty) {
                                _family.text = s.family;
                              }
                              _suggestions = [];
                            }),
                          ))
                      .toList(),
                ),
              ),
            const SizedBox(height: 12),
            TextField(
                controller: _family,
                decoration: _dec('Family', hint: 'Auto-filled from GBIF')),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: _habit,
              decoration: _dec('Habit'),
              items: const ['Tree', 'Shrub', 'Herb', 'Climber', 'Grass']
                  .map((h) => DropdownMenuItem(value: h, child: Text(h)))
                  .toList(),
              onChanged: (v) => setState(() => _habit = v ?? _habit),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                  child: TextField(
                      controller: _lat,
                      keyboardType: TextInputType.number,
                      decoration: _dec('Latitude'))),
              const SizedBox(width: 10),
              Expanded(
                  child: TextField(
                      controller: _lng,
                      keyboardType: TextInputType.number,
                      decoration: _dec('Longitude'))),
              const SizedBox(width: 10),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: kGreen700),
                onPressed: _gps,
                icon: const Icon(Icons.gps_fixed),
                label: const Text('GPS'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(_gpsNote,
              style: const TextStyle(color: Colors.black54, fontSize: 12)),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            value: _landmark,
            decoration: _dec('Landmark'),
            items: kLandmarks
                .map((h) => DropdownMenuItem(value: h, child: Text(h)))
                .toList(),
            onChanged: (v) => setState(() => _landmark = v ?? _landmark),
          ),
          if (_landmark == 'Others') ...[
            const SizedBox(height: 12),
            TextField(
                controller: _otherLandmark,
                decoration: _dec('Landmark name',
                    hint: 'Write the place name')),
          ],
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  controller: _quantity,
                  enabled: !_uncountable,
                  keyboardType: TextInputType.number,
                  decoration: _dec('Quantity', hint: 'How many plants?'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Many (uncountable)'),
                  value: _uncountable,
                  onChanged: (v) =>
                      setState(() => _uncountable = v ?? false),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: _condition,
            decoration: _dec('Condition'),
            items: kConditions
                .map((h) => DropdownMenuItem(value: h, child: Text(h)))
                .toList(),
            onChanged: (v) => setState(() => _condition = v ?? _condition),
          ),
          const SizedBox(height: 12),
          TextField(
              controller: _localName,
              decoration: _dec('Local name (optional)',
                  hint: 'Name used locally, if different')),
          const SizedBox(height: 12),
          TextField(
            controller: _threats,
            maxLines: 2,
            decoration: _dec('Threats (optional)',
                hint:
                    'e.g. Branch broken, disease spots, may be cut for construction…'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _notes,
            maxLines: 3,
            decoration: _dec('Notes',
                hint: 'Flowering now? Fruit? Anything special…'),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: kGreen700,
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
              onPressed: _busy ? null : _save,
              child: Text(_busy
                  ? 'Please wait…'
                  : editing != null
                      ? 'Save & resubmit'
                      : data.isAdmin
                          ? 'Save plant'
                          : data.l.t('submitApproval')),
            ),
          ),
          const SizedBox(height: 30),
        ],
      ),
    );
  }
}

class ContributionsPage extends StatelessWidget {
  final AppData data;
  const ContributionsPage({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final l = data.l;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.t('contributions')),
        actions: [
          LangToggle(lang: data.lang, onChanged: data.onLangChange),
          IconButton(
              icon: const Icon(Icons.refresh), onPressed: data.onRefresh),
        ],
      ),
      body: !data.isSignedIn
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.eco, size: 52, color: kGreen700),
                    const SizedBox(height: 12),
                    const Text(
                        'Login to add plants and see your submission status, approval notifications and admin feedback here.',
                        textAlign: TextAlign.center),
                    const SizedBox(height: 14),
                    FilledButton(
                      onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(
                              builder: (_) => AuthPage(
                                  data: data,
                                  onDone: data.onAuthChanged))),
                      child: Text(l.t('login')),
                    ),
                  ],
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: data.onRefresh,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (data.attentionCount > 0)
                    Card(
                      color: Colors.orange.shade50,
                      child: ListTile(
                        leading: const Icon(Icons.notifications_active,
                            color: Colors.deepOrange),
                        title: Text(
                            '${data.attentionCount} item(s) need your attention'),
                        subtitle: const Text(
                            'Admin feedback is shown below — edit and resubmit.'),
                      ),
                    ),
                  const Text('My plants',
                      style: TextStyle(
                          fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  if (data.myPlants.isEmpty)
                    const Text(
                        'No submissions yet. Tap + to add your first plant.'),
                  ...data.myPlants.map((p) => _plantCard(context, p)),
                  const SizedBox(height: 20),
                  const Text('My reports / suggestions',
                      style: TextStyle(
                          fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  if (data.myReports.isEmpty)
                    const Text('No reports yet.'),
                  ...data.myReports.map((r) => _reportCard(context, r)),
                  const SizedBox(height: 70),
                ],
              ),
            ),
    );
  }

  Widget _statusChip(String status) => Chip(
        label: Text(statusLabel(status, data.lang),
            style: const TextStyle(color: Colors.white, fontSize: 12)),
        backgroundColor: statusColor(status),
      );

  Widget _plantCard(BuildContext context, Plant p) {
    final s = data.speciesOf(p);
    final canEdit = p.isPending || p.isNeedAttention || p.isRejected;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('${s.englishName} · ${s.banglaName}',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
                _statusChip(p.status),
              ],
            ),
            Text('${p.landmark} · ${p.submittedAt.split('T').first}',
                style: const TextStyle(color: Colors.black54)),
            if (p.reviewNote.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.orange.shade50,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text('Admin: ${p.reviewNote}'),
              ),
            ],
            if (p.isApproved)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('🎉 Approved — now on the campus map!',
                    style: TextStyle(color: kGreen700)),
              ),
            if (canEdit)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () async {
                    await Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) =>
                            AddPlantPage(data: data, editing: p)));
                    await data.onRefresh();
                  },
                  icon: const Icon(Icons.edit),
                  label: const Text('Edit & resubmit'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _reportCard(BuildContext context, PlantReport r) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(r.plantName.isEmpty ? r.plantId : r.plantName,
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
                _statusChip(r.status),
              ],
            ),
            Text('${r.reportType}: ${r.message}'),
            if (r.reviewNote.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Admin: ${r.reviewNote}',
                  style: TextStyle(color: Colors.orange.shade900)),
            ],
          ],
        ),
      ),
    );
  }
}

class AdminPage extends StatelessWidget {
  final AppData data;
  const AdminPage({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final pending = data.adminPlants
        .where((p) => p.isPending || p.isNeedAttention)
        .toList();
    final others = data.adminPlants
        .where((p) => !(p.isPending || p.isNeedAttention))
        .toList();
    final reports = data.adminReports
        .where((r) =>
            r.status == PlantStatus.pending ||
            r.status == PlantStatus.needAttention)
        .toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(data.l.t('pendingApprovals')),
        actions: [
          IconButton(
              icon: const Icon(Icons.refresh), onPressed: data.onRefresh),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: data.onRefresh,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
                'Submissions come from signed-in users in the online database. Approving publishes the plant on every phone\'s map with the contributor\'s credit.'),
            const SizedBox(height: 14),
            if (pending.isEmpty && reports.isEmpty)
              const Card(
                  child: ListTile(
                      leading: Icon(Icons.check_circle, color: kGreen700),
                      title: Text('Nothing waiting for review'))),
            ...pending.map((p) {
              final s = data.speciesOf(p);
              return Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text('${s.englishName} · ${s.banglaName}',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold)),
                      ),
                      Chip(
                        label: Text(statusLabel(p.status, data.lang),
                            style: const TextStyle(
                                color: Colors.white, fontSize: 11)),
                        backgroundColor: statusColor(p.status),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        style: FilledButton.styleFrom(
                            backgroundColor: kGreen700),
                        onPressed: () =>
                            Navigator.of(context).push(MaterialPageRoute(
                                builder: (_) => AdminPlantDetailsPage(
                                    data: data, plant: p))),
                        child: const Text('Details'),
                      ),
                    ],
                  ),
                ),
              );
            }),
            if (reports.isNotEmpty) ...[
              const SizedBox(height: 18),
              const Text('Reports / suggestions',
                  style:
                      TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              ...reports.map((r) => Card(
                    child: ListTile(
                      leading: const Icon(Icons.flag, color: Colors.orange),
                      title: Text(r.plantName),
                      subtitle:
                          Text('${r.reportType} · ${r.reporterName}\n${r.message}'),
                      isThreeLine: true,
                      trailing: Chip(
                        label: Text(statusLabel(r.status, data.lang),
                            style: const TextStyle(
                                color: Colors.white, fontSize: 11)),
                        backgroundColor: statusColor(r.status),
                      ),
                      onTap: () => _reviewReport(context, r),
                    ),
                  )),
            ],
            if (others.isNotEmpty) ...[
              const SizedBox(height: 18),
              const Text('Rejected / hidden',
                  style:
                      TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              ...others.map((p) {
                final s = data.speciesOf(p);
                return ListTile(
                  title: Text('${s.englishName} · ${p.landmark}'),
                  subtitle: Text(p.reviewNote),
                  trailing: Chip(
                    label: Text(statusLabel(p.status, data.lang),
                        style: const TextStyle(
                            color: Colors.white, fontSize: 11)),
                    backgroundColor: statusColor(p.status),
                  ),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) =>
                          AdminPlantDetailsPage(data: data, plant: p))),
                );
              }),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _reviewReport(BuildContext context, PlantReport r) async {
    final note = TextEditingController();
    var hide = false;
    final action = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: Text(r.plantName),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${r.reportType}\nBy: ${r.reporterName} · ${r.department}'),
                const SizedBox(height: 8),
                Text(r.message),
                if (r.suggested.isNotEmpty)
                  Text('\nSuggested: ${r.suggested}'),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Also hide this plant from map'),
                  value: hide,
                  onChanged: (v) => setLocal(() => hide = v ?? false),
                ),
                TextField(
                  controller: note,
                  maxLines: 2,
                  decoration: const InputDecoration(
                      labelText: 'Note to reporter (reject / need attention)'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () =>
                    Navigator.of(context).pop(PlantStatus.rejected),
                child: const Text('Reject')),
            TextButton(
                onPressed: () =>
                    Navigator.of(context).pop(PlantStatus.needAttention),
                child: const Text('Need Attention')),
            FilledButton(
                onPressed: () =>
                    Navigator.of(context).pop(PlantStatus.approved),
                child: const Text('Approve')),
          ],
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    final ok = await data.repo
        .reviewReport(r, action, note: note.text.trim(), hidePlant: hide);
    if (!context.mounted) return;
    snack(context, ok ? 'Report reviewed' : 'Could not review (offline?)');
    await data.onRefresh();
  }
}

class AdminPlantDetailsPage extends StatelessWidget {
  final AppData data;
  final Plant plant;
  const AdminPlantDetailsPage(
      {super.key, required this.data, required this.plant});

  Future<void> _review(BuildContext context, String status) async {
    var note = '';
    if (status != PlantStatus.approved) {
      final controller = TextEditingController();
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(status == PlantStatus.rejected
              ? 'Why rejected?'
              : 'What is needed for approval?'),
          content: TextField(
            controller: controller,
            maxLines: 3,
            decoration: InputDecoration(
              hintText: status == PlantStatus.rejected
                  ? 'e.g. Duplicate of existing plant / wrong location…'
                  : 'e.g. Add a clear leaf photo and correct the name…',
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Send')),
          ],
        ),
      );
      if (ok != true) return;
      note = controller.text.trim();
      if (note.isEmpty && context.mounted) {
        snack(context, 'Write a note for the contributor');
        return;
      }
    }
    final ok =
        await data.repo.reviewPlant(plant.id, status, note: note, plant: plant);
    if (!context.mounted) return;
    snack(
        context,
        ok
            ? 'Done — contributor will see it in My Contributions'
            : 'Could not save (offline?)');
    await data.onRefresh();
    if (context.mounted && ok) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final s = data.speciesOf(plant);
    final rows = <List<String>>[
      ['Species', '${s.englishName} · ${s.banglaName}'],
      ['Scientific', s.scientificName],
      ['Family / Habit', '${s.family} / ${s.habit}'],
      ['Added by', '${plant.contributorName} · ${plant.department}'],
      ['Landmark', plant.landmark],
      ['GPS', '${plant.lat.toStringAsFixed(5)}, ${plant.lng.toStringAsFixed(5)}'],
      ['Quantity',
        plant.quantityUncountable
            ? 'Many (uncountable)'
            : '${plant.quantity ?? 1}'],
      ['Condition', plant.condition],
      ['Local name', plant.localName.isEmpty ? '—' : plant.localName],
      ['Threats', plant.threats.isEmpty ? '—' : plant.threats],
      ['Notes', plant.notes.isEmpty ? '—' : plant.notes],
      ['Photos', '${plant.allPhotoPaths.length}'],
      ['Submitted', plant.submittedAt],
      ['Status', statusLabel(plant.status, data.lang)],
      if (plant.reviewNote.isNotEmpty) ['Review note', plant.reviewNote],
    ];
    return Scaffold(
      appBar: AppBar(title: Text(s.englishName)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          PlantPhotoStrip(data: data, plant: plant),
          if (plant.allPhotoPaths.isEmpty)
            const Card(
                child: ListTile(
                    leading: Icon(Icons.photo_library_outlined),
                    title: Text('No photos submitted'))),
          const SizedBox(height: 14),
          ...rows.map((r) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                        width: 110,
                        child: Text(r[0],
                            style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Colors.black54))),
                    Expanded(child: Text(r[1])),
                  ],
                ),
              )),
          const SizedBox(height: 18),
          OutlinedButton.icon(
            onPressed: () async {
              await Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => AddPlantPage(
                      data: data, editing: plant, adminEdit: true)));
              await data.onRefresh();
              if (context.mounted) Navigator.of(context).pop();
            },
            icon: const Icon(Icons.edit),
            label: const Text('Edit / fix this observation'),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: kGreen700),
                  onPressed: () => _review(context, PlantStatus.approved),
                  icon: const Icon(Icons.check),
                  label: Text(data.l.t('approve')),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                      backgroundColor: Colors.deepOrange),
                  onPressed: () =>
                      _review(context, PlantStatus.needAttention),
                  child: Text(data.l.t('needAttention')),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                      backgroundColor: Colors.red.shade700),
                  onPressed: () => _review(context, PlantStatus.rejected),
                  child: Text(data.l.t('reject')),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextButton.icon(
            onPressed: () => _review(context, PlantStatus.hidden),
            icon: const Icon(Icons.visibility_off),
            label: const Text('Hide from map'),
          ),
        ],
      ),
    );
  }
}

class MorePage extends StatelessWidget {
  final AppData data;
  const MorePage({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final l = data.l;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.t('more')),
        actions: [
          LangToggle(lang: data.lang, onChanged: data.onLangChange)
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: kGreen100,
                child: Text(data.profile?.avatar ?? '👤',
                    style: const TextStyle(fontSize: 22)),
              ),
              title: Text(data.profile?.fullName.isNotEmpty == true
                  ? data.profile!.fullName
                  : data.isSignedIn
                      ? (data.repo.currentEmail ?? 'Profile')
                      : 'Guest'),
              subtitle: Text(data.isAdmin
                  ? 'Admin · Md Tayhid Hasan'
                  : data.isSignedIn
                      ? '${data.profile?.role ?? ''} · ${data.profile?.department ?? ''}'
                      : 'Browse only — login to contribute'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => ProfilePage(data: data))),
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.language),
                  title: Text(l.t('language')),
                  trailing: SegmentedButton<int>(
                    segments: const [
                      ButtonSegment(value: 0, label: Text('EN')),
                      ButtonSegment(value: 1, label: Text('বাংলা')),
                    ],
                    selected: {data.lang},
                    onSelectionChanged: (v) => data.onLangChange(v.first),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.eco),
                  title: Text(l.t('database')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => PlantListPage(data: data))),
                ),
                ListTile(
                  leading: const Icon(Icons.favorite),
                  title: Text(l.t('favorites')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) =>
                          PlantListPage(data: data, favoritesOnly: true))),
                ),
                ListTile(
                  leading: const Icon(Icons.refresh),
                  title: Text(l.t('refresh')),
                  subtitle: data.queuedCount > 0
                      ? Text('${data.queuedCount} submission(s) waiting to sync')
                      : null,
                  onTap: () async {
                    await data.onRefresh();
                    if (context.mounted) snack(context, 'Refreshed');
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.school),
                  title: const Text('Change campus'),
                  onTap: data.onResetCampus,
                ),
              ],
            ),
          ),
          if (data.isAdmin) ...[
            const SizedBox(height: 10),
            Card(
              color: kGreen100,
              child: ListTile(
                leading: const Icon(Icons.admin_panel_settings,
                    color: kGreen800),
                title: Text('${l.t('admin')} · ${l.t('pendingApprovals')}'),
                subtitle: Text(
                    '${data.adminPlants.where((p) => p.isPending || p.isNeedAttention).length} plant(s), '
                    '${data.adminReports.where((r) => r.status == PlantStatus.pending).length} report(s) waiting'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => AdminPage(data: data))),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: Text(l.t('about')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => AboutPage(data: data))),
                ),
                ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: Text(l.t('developer')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => DeveloperPage(data: data))),
                ),
                ListTile(
                  leading: const Icon(Icons.description_outlined),
                  title: Text(l.t('license')),
                  subtitle:
                      const Text('PolyForm Noncommercial 1.0.0'),
                  onTap: () => showDialog<void>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: const Text('License'),
                      content: const Text(
                          'PolyForm Noncommercial License 1.0.0 — free for non-commercial use (personal, research, educational) keeping the Required Notice crediting Md Tayhid Hasan. Commercial use requires prior written permission.'),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.of(context).pop(),
                            child: const Text('Close')),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (data.isSignedIn)
            OutlinedButton.icon(
              onPressed: () async {
                await data.repo.signOut();
                data.onAuthChanged();
              },
              icon: const Icon(Icons.logout),
              label: Text(l.t('logout')),
            )
          else
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: kGreen700),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) =>
                      AuthPage(data: data, onDone: data.onAuthChanged))),
              icon: const Icon(Icons.login),
              label: Text(l.t('login')),
            ),
          const SizedBox(height: 70),
        ],
      ),
    );
  }
}

class AboutPage extends StatelessWidget {
  final AppData data;
  const AboutPage({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(data.l.t('about'))),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Image.asset('assets/icon/app_icon_1024.png',
                  width: 92, height: 92, fit: BoxFit.cover),
            ),
          ),
          const SizedBox(height: 12),
          const Text('Campus Flora Explorer',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          const Text('Government Edward College, Pabna',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.black54)),
          const SizedBox(height: 16),
          const Text(
              'A flora exploration map of Government Edward College, Pabna — search, browse and navigate to campus plants with verified botanical data. Students and staff contribute observations; the admin verifier approves them before they appear on the map, with contributor credit.'),
          const SizedBox(height: 18),
          const Text('Data sources & credits',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          _credit(context, 'GBIF',
              'Species name suggestions, taxonomy and family data.',
              'https://www.gbif.org'),
          _credit(context, 'iNaturalist',
              'Species photos and common names, with photographer attribution shown beside each photo.',
              'https://www.inaturalist.org'),
          _credit(context, 'Wikipedia',
              'Bangla/English species descriptions (CC BY-SA).',
              'https://www.wikipedia.org'),
          _credit(context, 'POWO — Plants of the World Online (Kew)',
              'Accepted names and native range reference links.',
              'https://powo.science.kew.org'),
          _credit(context, 'OpenStreetMap / Esri',
              'Map data © OpenStreetMap contributors; satellite imagery © Esri.',
              'https://www.openstreetmap.org'),
          const SizedBox(height: 14),
          const Text('Privacy & limits',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Text(
              'No ads, no analytics. Your profile is visible only to you (and the admin for review). Submitted plants, photos and contributor credit become public after admin approval. Limits: max 3 photos per observation (1 MB each after compression), submission rate limits to stop spam. Sample seed plants are labelled until replaced by field collection.'),
          const SizedBox(height: 14),
          const Text('License',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Text(
              'PolyForm Noncommercial License 1.0.0. Required Notice: Copyright 2026 Md Tayhid Hasan. Commercial use requires prior written permission.'),
        ],
      ),
    );
  }

  Widget _credit(
          BuildContext context, String name, String desc, String url) =>
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.link, color: kGreen700),
        title: Text(name, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(desc),
        onTap: () => openLink(context, url),
      );
}

class DeveloperPage extends StatelessWidget {
  final AppData data;
  const DeveloperPage({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(data.l.t('developer'))),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: Image.asset('assets/icon/app_icon_1024.png',
                  width: 96, height: 96, fit: BoxFit.cover),
            ),
          ),
          const SizedBox(height: 14),
          const Text('Md Tayhid Hasan',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Text(
            'Student developer from Bangladesh, combining Botany and Computer Science & Technology. Creator of GPS Camera Pro. Building Campus Flora Explorer to document the plant diversity of Government Edward College, Pabna — and to turn the campus into a living botanical classroom.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _social(context, Icons.code, 'GitHub',
                  'https://github.com/tayhidofficial'),
              _social(context, Icons.work, 'LinkedIn',
                  'https://www.linkedin.com/in/tayhidofficial'),
              _social(context, Icons.school, 'ORCID',
                  'https://orcid.org/0009-0000-3300-8736'),
            ],
          ),
          const SizedBox(height: 20),
          const Text('© 2026 Md Tayhid Hasan',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.black54)),
        ],
      ),
    );
  }

  Widget _social(
          BuildContext context, IconData icon, String label, String url) =>
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: IconButton.filled(
          style: IconButton.styleFrom(backgroundColor: kGreen700),
          icon: Icon(icon, color: Colors.white),
          tooltip: label,
          onPressed: () => openLink(context, url),
        ),
      );
}
