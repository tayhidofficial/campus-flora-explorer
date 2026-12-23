import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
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
  final String ownerId;
  final int attempts;
  final String lastError;
  const QueuedSubmission(this.plant, this.species,
      {this.photoFiles = const [],
      this.ownerId = '',
      this.attempts = 0,
      this.lastError = ''});

  QueuedSubmission copyWith({List<String>? photoFiles, int? attempts, String? lastError}) =>
      QueuedSubmission(plant, species,
          photoFiles: photoFiles ?? this.photoFiles,
          ownerId: ownerId,
          attempts: attempts ?? this.attempts,
          lastError: lastError ?? this.lastError);

  Map<String, dynamic> toJson() => {
        'plant': plant.toJson(),
        'species': species.toJson(),
        'photoFiles': photoFiles,
        'ownerId': ownerId,
        'attempts': attempts,
        'lastError': lastError,
      };

  factory QueuedSubmission.fromJson(Map<String, dynamic> j) =>
      QueuedSubmission(
        Plant.fromJson(Map<String, dynamic>.from(j['plant'] as Map)),
        Species.fromJson(Map<String, dynamic>.from(j['species'] as Map)),
        photoFiles: ((j['photoFiles'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList(),
        ownerId: (j['ownerId'] ?? '').toString(),
        attempts: (j['attempts'] as num?)?.toInt() ?? 0,
        lastError: (j['lastError'] ?? '').toString(),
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
/// Outcome of a submission attempt. [queued] is true only for a
/// genuine network failure; server rejections (missing profile,
/// RLS, photo rule, bad data) are reported, never silently queued
/// as "offline" — that hid real errors and starved admin approval.
class SubmitResult {
  final bool ok;
  final bool queued;
  final String error;
  const SubmitResult(this.ok, {this.queued = false, this.error = ''});
}

class PlantRepository {
  static const _kCachePlants = 'cache_approved_plants';
  static const _kCacheSpecies = 'cache_species';
  static const _kCacheAt = 'cache_saved_at';
  static const _kQueue = 'submission_queue';

  SupabaseClient get _db => Supabase.instance.client;

  /// Public client for realtime channel subscription in the UI layer.
  SupabaseClient get client => _db;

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

  bool _isNetworkError(Object e) =>
      e is SocketException ||
      e is TimeoutException ||
      e is HttpException ||
      e.runtimeType.toString().contains('ClientException') ||
      e.runtimeType.toString().contains('AuthRetryableFetchException') ||
      e.toString().contains('Failed host lookup') ||
      e.toString().contains('Connection closed') ||
      e.toString().contains('Network is unreachable');

  String _errorText(Object e) {
    if (e is PostgrestException) return e.message;
    if (e is StorageException) return e.message;
    if (e is AuthException) return e.message;
    return e.toString().replaceFirst('Exception: ', '');
  }

  /// Sends one plant (and its species row if needed) to Supabase and
  /// READ-BACK VERIFIES the pending row, so "submitted" always means
  /// the admin queue really has it. Only genuine network failures
  /// queue offline; server rejections return their real error.
  Future<SubmitResult> submitPlantResult(Plant plant, Species species,
      {List<String> photoFiles = const []}) async {
    final uid = currentUserId;
    if (uid == null) {
      return const SubmitResult(false, error: 'not signed in');
    }
    try {
      // RLS requires a profile row for species/plant/photo inserts.
      // A signed-in account without a profile can never submit, so
      // fail loudly here instead of queueing forever as "offline".
      await refreshAdminStatus();
      // Admin is above the profile rules; everyone else gets a
      // profile row auto-created so submission can never be
      // blocked by a missing row (fix list 9 item 14).
      final profile = await ensureProfile();
      if (profile == null && !isAdminLoggedIn) {
        return const SubmitResult(false, error: 'profile_missing');
      }
      final ready = await _uploadPhotos(plant, photoFiles)
          .timeout(const Duration(seconds: 60));
      await _insertPlant(ready, species)
          .timeout(const Duration(seconds: 30));
      // Verify: the row must be readable back (owner/admin RLS).
      final back = await _db
          .from('plants')
          .select('id,status')
          .eq('id', plant.id)
          .maybeSingle()
          .timeout(const Duration(seconds: 15));
      if (back == null) {
        return const SubmitResult(false,
            error: 'server did not store the submission');
      }
      return const SubmitResult(true);
    } catch (e) {
      if (_isNetworkError(e)) {
        await _enqueue(QueuedSubmission(plant, species,
            photoFiles: photoFiles, ownerId: uid, lastError: _errorText(e)));
        return SubmitResult(false, queued: true, error: _errorText(e));
      }
      return SubmitResult(false, error: _errorText(e));
    }
  }

  Future<bool> submitPlant(Plant plant, Species species,
          {List<String> photoFiles = const []}) async =>
      (await submitPlantResult(plant, species, photoFiles: photoFiles)).ok;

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
      await _ensureSpecies(species);
      var ready = plant;
      if (photoFiles.isNotEmpty) {
        ready = await _uploadPhotos(plant, photoFiles);
      }
      final row = ready.toSupabaseRow()..remove('id');
      List<dynamic> updated;
      try {
        updated = await _db.from('plants').update(row).eq('id', plant.id).select('id');
      } on PostgrestException catch (e) {
        if (e.code != 'PGRST204' && !e.message.contains('height_m')) rethrow;
        row.remove('height_m');
        updated = await _db.from('plants').update(row).eq('id', plant.id).select('id');
      }
      return updated.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<void> _ensureSpecies(Species species) async {
    final existing = await _db
        .from('species')
        .select('id,scientific_name')
        .eq('id', species.id)
        .maybeSingle();
    if (existing != null) {
      final sci = (existing['scientific_name'] ?? '').toString();
      if (sci.isNotEmpty &&
          species.scientificName.isNotEmpty &&
          sci.toLowerCase() != species.scientificName.toLowerCase()) {
        throw StateError(
            'species id ${species.id} already used by $sci');
      }
      return;
    }
    // No swallow: if this fails the plant FK would fail anyway, and
    // the real reason (RLS/profile/rate limit) must reach the user.
    await _db.from('species').insert(species.toSupabaseRow());
  }

  Future<void> _insertPlant(Plant plant, Species species) async {
    await _ensureSpecies(species);
    try {
      await _db.from('plants').insert(plant.toSupabaseRow());
    } on PostgrestException catch (e) {
      if (e.code == '23505') return; // already stored (retry)
      if (e.code == 'PGRST204' || e.message.contains('height_m')) {
        final row = plant.toSupabaseRow()..remove('height_m');
        await _db.from('plants').insert(row);
      } else {
        rethrow;
      }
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
              return false; // never publish broken pending/ photos
            }
          } else {
            moved.add(path);
          }
        }
        photoPaths = moved;
      }
      final updated = await _db.from('plants').update({
        'status': status,
        'review_note': note,
        'reviewed_at': DateTime.now().toUtc().toIso8601String(),
        if (photoPaths.isNotEmpty) 'photo_paths': photoPaths,
        if (photoPaths.isNotEmpty) 'photo_path': photoPaths.first,
      }).eq('id', plantId).select('id,status');
      return updated.isNotEmpty &&
          updated.first['status'] == status;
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
        for (final key in ['lat', 'lng', 'height_m']) {
          if (s[key] is num) patch[key] = s[key];
        }
        if (s['quantity'] is num) {
          patch['quantity'] = (s['quantity'] as num).toInt();
        }
        if (s['quantity_uncountable'] is bool) {
          patch['quantity_uncountable'] = s['quantity_uncountable'];
        }
        // Suggested species-level edits update the species row.
        final speciesPatch = <String, dynamic>{};
        const speciesKeys = {
          'species_english_name': 'english_name',
          'species_bangla_name': 'bangla_name',
          'species_scientific_name': 'scientific_name',
          'species_family': 'family',
          'species_habit': 'habit',
        };
        speciesKeys.forEach((from, to) {
          if (s[from] is String && (s[from] as String).isNotEmpty) {
            speciesPatch[to] = s[from];
          }
        });
        if (speciesPatch.isNotEmpty) {
          final row = await _db
              .from('plants')
              .select('species_id')
              .eq('id', report.plantId)
              .maybeSingle();
          final speciesId = row?['species_id'];
          if (speciesId is String) {
            await _db.from('species').update(speciesPatch).eq('id', speciesId);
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
  String lastProfileError = '';

  Future<bool> saveProfile(UserProfile profile) async {
    lastProfileError = '';
    var row = profile.toSupabaseRow();
    // Fix list 9 (database first): the live profiles table was
    // missing columns the app writes, so EVERY save was rejected.
    // Now: on PGRST204 drop exactly the named missing column and
    // retry, until the row fits the real table. Migration fix9
    // adds the columns; this keeps saves working either way.
    for (var attempt = 0; attempt < 24; attempt++) {
      try {
        await _db.from('profiles').upsert(row)
            .select('id').single().timeout(const Duration(seconds: 10));
        break;
      } on PostgrestException catch (e) {
        lastProfileError = '${e.code}: ${e.message}';
        if (e.code == '23505' &&
            e.message.toLowerCase().contains('username') &&
            row.containsKey('username')) {
          row = Map<String, dynamic>.from(row);
          row['username'] =
              '${profile.username}${DateTime.now().millisecondsSinceEpoch % 1000}';
          continue;
        }
        if (e.code == 'PGRST204') {
          final m = RegExp(r"'([a-z_]+)' column").firstMatch(e.message);
          final col = m?.group(1);
          if (col != null && row.containsKey(col) &&
              col != 'id' && col != 'email') {
            row = Map<String, dynamic>.from(row)..remove(col);
            continue;
          }
          // Unknown missing column: core columns only.
          if (row.length > profile.toCoreRow().length) {
            row = profile.toCoreRow();
            continue;
          }
        }
        return false;
      } catch (e) {
        lastProfileError = '$e';
        return false;
      }
    }
    // Read-back verify: saved means the DATABASE has it (name too,
    // when a name was sent) — never trust the success response.
    final back = await fetchProfile();
    if (back == null || back.id != profile.id) return false;
    if (profile.fullName.trim().isNotEmpty &&
        back.fullName.trim() != profile.fullName.trim()) {
      lastProfileError = 'readback mismatch: name not stored';
      return false;
    }
    return true;
  }

  /// Guarantees a profiles row for the signed-in account (fix
  /// list 9): Google/OTP accounts with no row (and the admin)
  /// get a minimal row from auth metadata instead of being
  /// blocked by "complete your profile" forever. Returns the
  /// profile, or null only when signed out / truly unreachable.
  Future<UserProfile?> ensureProfile() async {
    final uid = currentUserId;
    if (uid == null) return null;
    final existing = await fetchProfile();
    if (existing != null) return existing;
    final user = _db.auth.currentUser;
    final meta = user?.userMetadata ?? const {};
    final name = ('${meta['full_name'] ?? meta['name'] ?? ''}').trim();
    final email = currentEmail ?? '';
    final seed = UserProfile(
      id: uid,
      email: email,
      fullName: name,
      username: email.contains('@')
          ? email.split('@').first.replaceAll(RegExp(r'[^a-z0-9._]'), '')
          : '',
    );
    if (await saveProfile(seed)) return (await fetchProfile()) ?? seed;
    return null;
  }

  /// True when a profile already exists for this email (signup
  /// caution, fix list 7 item 16). Server RPC, exact match only.
  Future<bool> emailHasAccount(String email) async {
    try {
      final r = await _db.rpc('email_has_account',
          params: {'p_email': email.trim().toLowerCase()});
      return r == true;
    } catch (_) {
      return false;
    }
  }

  /// Admin delete: plant row + its storage photos (RLS admin-only).
  /// Verified by read-back: row must be gone.
  Future<bool> deletePlant(Plant plant) async {
    try {
      // Row first (verified), then photos: if row delete is denied,
      // nothing is destroyed.
      final deleted = await _db
          .from('plants')
          .delete()
          .eq('id', plant.id)
          .select('id');
      if (deleted.isEmpty) return false;
      final back = await _db
          .from('plants')
          .select('id')
          .eq('id', plant.id)
          .maybeSingle();
      if (back != null) return false;
      final paths = plant.allPhotoPaths;
      if (paths.isNotEmpty) {
        try {
          await _db.storage.from('plant-photos').remove(paths);
        } catch (_) {
          // Orphan photos are private/unreachable once row is gone.
        }
      }
      return true;
    } catch (_) {
      return false;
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
  Future<({bool ok, String detail})> runBackupNowResult() async {
    try {
      final res = await _db.functions
          .invoke('backup-to-drive', body: {})
          .timeout(const Duration(seconds: 120));
      final data = res.data;
      if (data is Map && data['ok'] == true) {
        final errors = data['errors'];
        if (errors is List && errors.isNotEmpty) {
          return (ok: false, detail: 'partial: ${errors.join('; ')}');
        }
        return (
          ok: true,
          detail: '${data['generated_at'] ?? data['bundle'] ?? ''}'
        );
      }
      return (ok: false, detail: '$data');
    } catch (e) {
      return (ok: false, detail: _errorText(e));
    }
  }

  Future<bool> runBackupNow() async => (await runBackupNowResult()).ok;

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

  /// Copies queued photos out of the temp/cache dir (which Android
  /// can clear) into app documents, so an offline submission can
  /// still sync days later.
  Future<List<String>> _persistPhotos(
      String plantId, List<String> files) async {
    if (files.isEmpty) return files;
    try {
      final dir = await getApplicationDocumentsDirectory();
      final queueDir = Directory('${dir.path}/submission_queue');
      await queueDir.create(recursive: true);
      final out = <String>[];
      for (var i = 0; i < files.length; i++) {
        final src = File(files[i]);
        if (!await src.exists()) continue;
        final dest = '${queueDir.path}/$plantId-${i + 1}.jpg';
        await src.copy(dest);
        out.add(dest);
      }
      return out;
    } catch (_) {
      return files;
    }
  }

  Future<void> _enqueue(QueuedSubmission item) async {
    final persisted =
        await _persistPhotos(item.plant.id, item.photoFiles);
    final queue = await loadQueue();
    queue.removeWhere((q) => q.plant.id == item.plant.id);
    queue.add(item.copyWith(photoFiles: persisted));
    await _saveQueue(queue);
  }

  /// Tries to send every queued submission; keeps the ones that still
  /// fail. Returns how many were synced. A queued plant whose id the
  /// server already has (sent earlier, response lost) counts as
  /// synced instead of looping forever.
  bool _syncing = false;
  Future<int> syncQueue() async {
    if (_syncing) return 0;
    _syncing = true;
    try {
      return await _syncQueueInner();
    } finally {
      _syncing = false;
    }
  }

  Future<int> _syncQueueInner() async {
    final queue = await loadQueue();
    if (queue.isEmpty) return 0;
    final uid = currentUserId;
    if (uid == null) return 0;
    final remaining = <QueuedSubmission>[];
    var synced = 0;
    for (final item in queue) {
      // Never send another account's queued submission under this
      // login (owner/RLS would reject it and poison the queue).
      if (item.ownerId.isNotEmpty && item.ownerId != uid) {
        remaining.add(item);
        continue;
      }
      try {
        final profile = await fetchProfile();
        if (profile == null) {
          remaining.add(item.copyWith(
              attempts: item.attempts + 1, lastError: 'profile_missing'));
          continue;
        }
        // Drop photo files that no longer exist only if the plant
        // already has stored paths; otherwise keep for user retry.
        final existing = <String>[];
        for (final f in item.photoFiles) {
          if (await File(f).exists()) existing.add(f);
        }
        if (existing.isEmpty &&
            item.photoFiles.isNotEmpty &&
            item.plant.allPhotoPaths.isEmpty &&
            !isAdminLoggedIn) {
          remaining.add(item.copyWith(
              attempts: item.attempts + 1,
              lastError: 'photo file missing on phone'));
          continue;
        }
        final ready = await _uploadPhotos(item.plant, existing)
            .timeout(const Duration(seconds: 60));
        await _insertPlant(ready, item.species)
            .timeout(const Duration(seconds: 30));
        final back = await _db
            .from('plants')
            .select('id')
            .eq('id', item.plant.id)
            .maybeSingle();
        if (back == null) {
          remaining.add(item.copyWith(
              attempts: item.attempts + 1,
              lastError: 'server did not store the submission'));
        } else {
          synced++;
          for (final f in existing) {
            try { await File(f).delete(); } catch (_) {}
          }
        }
      } catch (e) {
        remaining.add(item.copyWith(
            attempts: item.attempts + 1, lastError: _errorText(e)));
      }
    }
    await _saveQueue(remaining);
    return synced;
  }
}
