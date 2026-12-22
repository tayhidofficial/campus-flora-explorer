import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'models.dart';
import 'supabase_config.dart';

/// Where the plant data currently on screen came from, so the UI can
/// label it honestly instead of pretending stale data is live.
enum DataSource {
  /// Just loaded from the Supabase online database.
  online,

  /// Last successful online load, cached on this phone (offline now).
  cache,

  /// No online data and no cache yet — only the built-in sample seed
  /// dataset is on screen.
  sampleOnly,
}

/// One online load: approved plants + every species row (species are
/// public; a species only becomes visible in the app once an approved
/// plant uses it).
class RemoteData {
  final List<Plant> approvedPlants;
  final List<Species> species;
  const RemoteData(this.approvedPlants, this.species);
}

/// A submission waiting to be sent because the phone was offline.
/// Stored locally and synced automatically on a later app start /
/// refresh when the network is back.
class QueuedSubmission {
  final Plant plant;
  final Species species;

  /// Compressed photo files on this phone waiting to upload (max 3).
  final List<String> photoFiles;
  const QueuedSubmission(this.plant, this.species,
      {this.photoFiles = const []});

  Map<String, dynamic> toJson() => {
        'plant': plant.toJson(),
        'species': species.toJson(),
        'photoFiles': photoFiles,
      };

  factory QueuedSubmission.fromJson(Map<String, dynamic> j) =>
      QueuedSubmission(
        Plant.fromJson(Map<String, dynamic>.from(j['plant'] as Map)),
        Species.fromJson(Map<String, dynamic>.from(j['species'] as Map)),
        photoFiles: ((j['photoFiles'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList(),
      );
}

/// Data layer: Supabase online database + local cache + offline queue.
///
///  * Guests read approved plants only (RLS server-side).
///  * Signed-in users (email OTP) submit `pending` plants/reports and
///    see/edit their own; only the single admin approves/rejects.
///  * The last successful load is cached in shared_preferences and
///    shown offline, labelled as cached; with no cache the app falls
///    back to the clearly-marked sample seed data.
///  * Submissions made offline are queued locally and synced when the
///    network returns. Seed sample plants are never uploaded.
class PlantRepository {
  static const _kCachePlants = 'cache_approved_plants';
  static const _kCacheSpecies = 'cache_species';
  static const _kCacheAt = 'cache_saved_at';
  static const _kQueue = 'submission_queue';

  SupabaseClient get _db => Supabase.instance.client;

  // ---- Online reads -------------------------------------------------

  /// Approved plants + all species from Supabase. Throws on network /
  /// server error so the caller can fall back to cache.
  Future<RemoteData> fetchApproved() async {
    final plantRows = await _db
        .from('plants')
        .select()
        .eq('status', PlantStatus.approved)
        .order('submitted_at', ascending: false);
    final speciesRows = await _db.from('species').select();
    return RemoteData(
      plantRows.map((r) => Plant.fromSupabaseRow(r)).toList(),
      speciesRows.map((r) => Species.fromSupabaseRow(r)).toList(),
    );
  }

  /// Pending + rejected submissions. Only returns rows for the logged
  /// -in admin; RLS gives guests an empty result.
  Future<List<Plant>> fetchAdminQueue() async {
    final rows = await _db
        .from('plants')
        .select()
        .neq('status', PlantStatus.approved)
        .order('submitted_at', ascending: false);
    return rows.map((r) => Plant.fromSupabaseRow(r)).toList();
  }

  // ---- Submissions --------------------------------------------------

  /// Sends one plant (and its species row if needed) to Supabase.
  /// Returns true when the server accepted it; false when it could
  /// not be sent (offline / server error) and was queued locally for
  /// automatic sync later. Never throws.
  Future<bool> submitPlant(Plant plant, Species species,
      {List<String> photoFiles = const []}) async {
    try {
      final ready = await _uploadPhotos(plant, photoFiles);
      await _insertPlant(ready, species);
      return true;
    } catch (_) {
      await _enqueue(
          QueuedSubmission(plant, species, photoFiles: photoFiles));
      return false;
    }
  }

  /// Uploads compressed photos to pending/<user-id>/ and returns the
  /// plant with photoPaths filled. Admin photos also go to pending/
  /// first, then move to approved/ on publish (see reviewPlant).
  Future<Plant> _uploadPhotos(Plant plant, List<String> photoFiles) async {
    if (photoFiles.isEmpty) return plant;
    final uid = currentUserId;
    if (uid == null) throw StateError('not signed in');
    final paths = <String>[];
    for (var i = 0; i < photoFiles.length && i < 3; i++) {
      final bytes = await File(photoFiles[i]).readAsBytes();
      final path = 'pending/$uid/${plant.id}-${i + 1}.jpg';
      await _db.storage.from('plant-photos').uploadBinary(
            path,
            bytes,
            fileOptions:
                const FileOptions(contentType: 'image/jpeg', upsert: true),
          );
      paths.add(path);
    }
    return plant.copyWith(photoPaths: paths);
  }

  /// Signed URL for a private-bucket photo (owner pending / admin /
  /// approved). Returns null when not permitted or offline.
  Future<String?> photoUrl(String path) async {
    try {
      return await _db.storage
          .from('plant-photos')
          .createSignedUrl(path, 3600);
    } catch (_) {
      return null;
    }
  }

  /// Owner edit + resubmit (pending/need-attention -> pending), or
  /// admin edit. RLS decides who may do what.
  Future<bool> updatePlant(Plant plant, Species species,
      {List<String> photoFiles = const []}) async {
    try {
      try {
        await _db.from('species').insert(species.toSupabaseRow());
      } on PostgrestException {
        // Species row already exists.
      }
      var ready = plant;
      if (photoFiles.isNotEmpty) {
        ready = await _uploadPhotos(plant, photoFiles);
      }
      final row = ready.toSupabaseRow()..remove('id');
      try {
        await _db.from('plants').update(row).eq('id', plant.id);
      } on PostgrestException {
        row.remove('height_m');
        await _db.from('plants').update(row).eq('id', plant.id);
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _insertPlant(Plant plant, Species species) async {
    // The plant row references species(id), and seed species are not
    // pre-loaded in the database, so make sure the species row exists
    // first. Insert-only: if the row already exists the insert fails
    // with a duplicate-key error, which is fine and ignored. (An
    // upsert would need UPDATE permission, which guests rightly do
    // not have.) Only the species taxonomy row is created this way —
    // seed sample *plants* are never uploaded.
    try {
      await _db.from('species').insert(species.toSupabaseRow());
    } on PostgrestException {
      // Already exists (or not insertable) — the plant insert below
      // is the real test.
    }
    try {
      await _db.from('plants').insert(plant.toSupabaseRow());
    } on PostgrestException {
      final row = plant.toSupabaseRow()..remove('height_m');
      await _db.from('plants').insert(row);
    }
  }

  /// Admin-only (enforced by RLS): approve or reject a submission
  /// server-side. Returns false when offline / not permitted, so the
  /// UI can say so instead of faking success.
  Future<bool> setPlantStatus(String plantId, String status) =>
      reviewPlant(plantId, status);

  /// Admin review: approve / reject / need_attention / hidden, with
  /// the note the contributor sees in My Contributions (in-app
  /// notification). On approve, pending photos move to approved/.
  Future<bool> reviewPlant(String plantId, String status,
      {String note = '', Plant? plant}) async {
    try {
      var photoPaths = plant?.allPhotoPaths ?? const <String>[];
      if (status == PlantStatus.approved && photoPaths.isNotEmpty) {
        final moved = <String>[];
        for (final path in photoPaths) {
          if (path.startsWith('pending/')) {
            final dest = 'approved/${path.split('/').last}';
            try {
              await _db.storage.from('plant-photos').move(path, dest);
              moved.add(dest);
            } catch (_) {
              moved.add(path); // keep original path if move fails
            }
          } else {
            moved.add(path);
          }
        }
        photoPaths = moved;
      }
      await _db.from('plants').update({
        'status': status,
        'review_note': note,
        'reviewed_at': DateTime.now().toUtc().toIso8601String(),
        if (photoPaths.isNotEmpty) 'photo_paths': photoPaths,
        if (photoPaths.isNotEmpty) 'photo_path': photoPaths.first,
      }).eq('id', plantId);
      return true;
    } catch (_) {
      return false;
    }
  }

  // ---- My Contributions + reports -----------------------------------

  Future<List<Plant>> fetchMyPlants() async {
    final uid = currentUserId;
    if (uid == null) return [];
    final rows = await _db
        .from('plants')
        .select()
        .eq('owner_id', uid)
        .order('submitted_at', ascending: false);
    return rows.map((r) => Plant.fromSupabaseRow(r)).toList();
  }

  Future<List<PlantReport>> fetchMyReports() async {
    final uid = currentUserId;
    if (uid == null) return [];
    final rows = await _db
        .from('reports')
        .select()
        .eq('reporter_id', uid)
        .order('submitted_at', ascending: false);
    return rows.map((r) => PlantReport.fromSupabaseRow(r)).toList();
  }

  Future<List<PlantReport>> fetchAdminReports() async {
    final rows = await _db
        .from('reports')
        .select()
        .neq('status', PlantStatus.approved)
        .order('submitted_at', ascending: false);
    return rows.map((r) => PlantReport.fromSupabaseRow(r)).toList();
  }

  Future<bool> submitReport(PlantReport report) async {
    try {
      await _db.from('reports').insert(report.toSupabaseRow());
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> updateReport(PlantReport report) async {
    try {
      final row = report.toSupabaseRow()..remove('id');
      await _db.from('reports').update(row).eq('id', report.id);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Admin report review. Approving applies suggested edits to the
  /// plant when present; [hidePlant] also hides the plant from map.
  Future<bool> reviewReport(PlantReport report, String status,
      {String note = '', bool hidePlant = false}) async {
    try {
      if (status == PlantStatus.approved) {
        final s = report.suggested;
        final patch = <String, dynamic>{};
        for (final key in [
          'landmark', 'notes', 'local_name', 'threats', 'condition'
        ]) {
          if (s[key] is String && (s[key] as String).isNotEmpty) {
            patch[key] = s[key];
          }
        }
        if (hidePlant) patch['status'] = PlantStatus.hidden;
        if (patch.isNotEmpty) {
          await _db.from('plants').update(patch).eq('id', report.plantId);
        }
      }
      await _db.from('reports').update({
        'status': status,
        'review_note': note,
        'reviewed_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', report.id);
      return true;
    } catch (_) {
      return false;
    }
  }

  // ---- Auth: email code, with password as a generic alternative ----

  String? get currentUserId => _db.auth.currentUser?.id;
  String? get currentEmail => _db.auth.currentUser?.email;
  bool get isSignedIn => _db.auth.currentUser != null;

  /// Display name from the auth provider (e.g. Google), if any.
  String get currentUserName {
    final meta = _db.auth.currentUser?.userMetadata ?? const {};
    return (meta['full_name'] ?? meta['name'] ?? '').toString().trim();
  }

  /// Auth session changes (used to catch the OAuth deep-link return).
  Stream<AuthState> get authStateChanges => _db.auth.onAuthStateChange;

  /// Sign in with Google via Supabase OAuth. Opens the browser;
  /// the session returns through the campusflora://login-callback
  /// deep link (AndroidManifest intent filter in setup.sh) and
  /// arrives on [authStateChanges]. Requires the Google provider
  /// enabled in Supabase Auth with a Google OAuth client, and
  /// campusflora://login-callback in the Supabase redirect URLs.
  Future<bool> signInWithGoogle() async {
    try {
      _clearAdminCache();
      return await _db.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: 'campusflora://login-callback',
      );
    } catch (_) {
      return false;
    }
  }

  bool _adminCached = false;
  String? _adminCheckedUid;

  /// Cached result of the server-side privilege check. The server is
  /// the only authority; no account detail is stored in the app.
  bool get isAdminLoggedIn =>
      _adminCached && currentUserId != null && _adminCheckedUid == currentUserId;

  /// Asks the server whether the current session has privileged
  /// access and caches the answer for this session.
  Future<bool> refreshAdminStatus() async {
    final uid = currentUserId;
    if (uid == null) {
      _adminCached = false;
      _adminCheckedUid = null;
      return false;
    }
    try {
      final result = await _db.rpc('is_admin');
      _adminCached = result == true;
      _adminCheckedUid = uid;
    } catch (_) {
      _adminCached = false;
      _adminCheckedUid = uid;
    }
    return isAdminLoggedIn;
  }

  void _clearAdminCache() {
    _adminCached = false;
    _adminCheckedUid = null;
  }

  /// Sends a email email code. [createUser] true for signup,
  /// false for login of an existing account.
  Future<bool> sendEmailCode(String email,
      {required bool createUser}) async {
    try {
      await _db.auth.signInWithOtp(
        email: email.trim().toLowerCase(),
        shouldCreateUser: createUser,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> verifyEmailCode(String email, String code) async {
    try {
      final res = await _db.auth.verifyOTP(
        email: email.trim().toLowerCase(),
        token: code.trim(),
        type: OtpType.email,
      );
      if (res.user == null) return false;
      _clearAdminCache();
      await refreshAdminStatus();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<UserProfile?> fetchProfile() async {
    final uid = currentUserId;
    if (uid == null) return null;
    try {
      final row =
          await _db.from('profiles').select().eq('id', uid).maybeSingle();
      if (row == null) return null;
      return UserProfile.fromSupabaseRow(row);
    } catch (_) {
      return null;
    }
  }

  Future<bool?> usernameAvailable(String name) async {
    try {
      final r = await _db.rpc('username_available', params: {'p_username': name});
      return r == true;
    } catch (_) { return null; }
  }
  /// Fast single upsert (no extra verify fetch). Falls back to core
  /// columns only if optional columns are missing in the DB.
  Future<bool> saveProfile(UserProfile profile) async {
    try {
      await _db.from('profiles').upsert(profile.toSupabaseRow()).select('id').single().timeout(const Duration(seconds: 10));
      return true;
    } catch (_) {
      try {
        await _db.from('profiles').upsert(profile.toCoreRow()).select('id').single().timeout(const Duration(seconds: 10));
        return true;
      } catch (_) { return false; }
    }
  }
  /// Username -> account email via server RPC (migration fix4).
  Future<String?> emailForUsername(String username) async {
    try { final r = await _db.rpc('username_email', params: {'p_username': username.trim()});
      final e = (r ?? '').toString().trim(); return e.contains('@') ? e : null;
    } catch (_) { return null; }
  }

  /// Photo species ID via Supabase Edge Function `identify-plant`.
  /// The Pl@ntNet key lives only in the function secret; no key in
  /// app code. Returns [] gracefully when the function/key is not
  /// deployed yet, so manual search remains the fallback.
  Future<List<Map<String, dynamic>>> identifyPlantPhoto(
      List<int> jpegBytes) async {
    try {
      final res = await _db.functions.invoke('identify-plant',
          body: {'imageBase64': base64Encode(jpegBytes)});
      final data = res.data;
      if (data is Map && data['results'] is List) {
        return (data['results'] as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  /// Manual database backup to Google Drive (admin only, checked
  /// server-side in the backup-to-drive Edge Function).
  Future<bool> runBackupNow() async {
    try {
      final res = await _db.functions.invoke('backup-to-drive', body: {});
      return res.data is Map && res.data['ok'] == true;
    } catch (_) { return false; }
  }

  /// Generic password sign-in. Whether the account has any special
  /// access is decided by the server after sign-in.
  Future<bool> passwordLogin(String email, String password) async {
    try {
      _clearAdminCache();
      final res = await _db.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      if (res.user == null) return false;
      await refreshAdminStatus();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> signOut() async {
    _clearAdminCache();
    try {
      await _db.auth.signOut();
    } catch (_) {
      // Already signed out / offline.
    }
  }

  // ---- Local cache --------------------------------------------------

  Future<void> saveCache(RemoteData data) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _kCachePlants, Plant.encodeList(data.approvedPlants));
    await prefs.setString(_kCacheSpecies, encodeSpeciesList(data.species));
    await prefs.setString(_kCacheAt, DateTime.now().toIso8601String());
  }

  /// Cached approved data, or null when nothing was ever cached.
  Future<RemoteData?> loadCache() async {
    final prefs = await SharedPreferences.getInstance();
    final plantsRaw = prefs.getString(_kCachePlants);
    if (plantsRaw == null) return null;
    return RemoteData(
      Plant.decodeList(plantsRaw),
      decodeSpeciesList(prefs.getString(_kCacheSpecies)),
    );
  }

  // ---- Offline submission queue --------------------------------------

  Future<List<QueuedSubmission>> loadQueue() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kQueue);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map((e) =>
              QueuedSubmission.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveQueue(List<QueuedSubmission> queue) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _kQueue, jsonEncode(queue.map((q) => q.toJson()).toList()));
  }

  Future<void> _enqueue(QueuedSubmission item) async {
    final queue = await loadQueue();
    // Same plant queued twice (e.g. double-tap retry) — keep one.
    queue.removeWhere((q) => q.plant.id == item.plant.id);
    queue.add(item);
    await _saveQueue(queue);
  }

  /// Tries to send every queued submission; keeps the ones that still
  /// fail. Returns how many were synced. A queued plant whose id the
  /// server already has (sent earlier, response lost) counts as
  /// synced instead of looping forever.
  Future<int> syncQueue() async {
    final queue = await loadQueue();
    if (queue.isEmpty) return 0;
    final remaining = <QueuedSubmission>[];
    var synced = 0;
    for (final item in queue) {
      try {
        final ready = await _uploadPhotos(item.plant, item.photoFiles);
        await _insertPlant(ready, item.species);
        synced++;
      } on PostgrestException catch (e) {
        if (e.code == '23505') {
          synced++; // duplicate key: already on the server
        } else {
          remaining.add(item);
        }
      } catch (_) {
        remaining.add(item);
      }
    }
    await _saveQueue(remaining);
    return synced;
  }
}
