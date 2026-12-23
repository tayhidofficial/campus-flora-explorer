import 'dart:convert';

/// A taxon: the species-level record (names, family, seasons).
class Species {
  final String id;
  final String englishName;
  final String banglaName;
  final String scientificName;
  final String family;
  final String habit; // Tree | Shrub | Herb | Climber
  final List<int> floweringMonths; // 1-12
  final String fruiting;
  final bool native;
  final String description;
  final String uses;

  const Species({
    required this.id,
    required this.englishName,
    required this.banglaName,
    required this.scientificName,
    required this.family,
    required this.habit,
    required this.floweringMonths,
    required this.fruiting,
    required this.native,
    required this.description,
    required this.uses,
  });

  bool floweringIn(int month) => floweringMonths.contains(month);

  String get floweringLabel => monthRangeLabel(floweringMonths);

  /// "Mar – May, Dec" style: contiguous runs only, never a fake
  /// span across gaps (fix list 9 item 6).
  static String monthRangeLabel(List<int> months) {
    if (months.isEmpty) return '—';
    const names = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    final sorted = {...months.where((m) => m >= 1 && m <= 12)}.toList()
      ..sort();
    if (sorted.isEmpty) return '—';
    final runs = <String>[];
    var start = sorted.first, prev = sorted.first;
    for (final m in sorted.skip(1)) {
      if (m == prev + 1) { prev = m; continue; }
      runs.add(start == prev
          ? names[start - 1]
          : '${names[start - 1]} – ${names[prev - 1]}');
      start = prev = m;
    }
    runs.add(start == prev
        ? names[start - 1]
        : '${names[start - 1]} – ${names[prev - 1]}');
    return runs.join(', ');
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'englishName': englishName,
        'banglaName': banglaName,
        'scientificName': scientificName,
        'family': family,
        'habit': habit,
        'floweringMonths': floweringMonths,
        'fruiting': fruiting,
        'native': native,
        'description': description,
        'uses': uses,
      };

  factory Species.fromJson(Map<String, dynamic> j) => Species(
        id: j['id'] as String,
        englishName: j['englishName'] as String? ?? '',
        banglaName: j['banglaName'] as String? ?? '',
        scientificName: j['scientificName'] as String? ?? '',
        family: j['family'] as String? ?? '—',
        habit: j['habit'] as String? ?? 'Tree',
        floweringMonths: ((j['floweringMonths'] as List?) ?? const [])
            .map((e) => (e as num).toInt())
            .toList(),
        fruiting: j['fruiting'] as String? ?? '—',
        native: j['native'] as bool? ?? true,
        description: j['description'] as String? ?? '',
        uses: j['uses'] as String? ?? '',
      );

  /// Row shape of the Supabase `species` table (snake_case columns).
  Map<String, dynamic> toSupabaseRow() => {
        'id': id,
        'english_name': englishName,
        'bangla_name': banglaName,
        'scientific_name': scientificName,
        'family': family,
        'habit': habit,
        'flowering_months': floweringMonths,
        'fruiting': fruiting,
        'native': native,
        'description': description,
        'uses': uses,
      };

  factory Species.fromSupabaseRow(Map<String, dynamic> j) => Species(
        id: j['id'] as String,
        englishName: j['english_name'] as String? ?? '',
        banglaName: j['bangla_name'] as String? ?? '',
        scientificName: j['scientific_name'] as String? ?? '',
        family: j['family'] as String? ?? '—',
        habit: j['habit'] as String? ?? 'Tree',
        floweringMonths: ((j['flowering_months'] as List?) ?? const [])
            .map((e) => (e as num).toInt())
            .toList(),
        fruiting: j['fruiting'] as String? ?? '—',
        native: j['native'] as bool? ?? true,
        description: j['description'] as String? ?? '',
        uses: j['uses'] as String? ?? '',
      );
}

/// Approval state of a plant record.
///
/// Guest submissions start as [pending] and stay invisible on the map,
/// lists and statistics until the admin approves them. Admin-added and
/// seed records are [approved]. [rejected] records are kept for the
/// admin's reference only and are never shown to guests.
class PlantStatus {
  static const String pending = 'pending';
  static const String approved = 'approved';
  static const String rejected = 'rejected';
  static const String needAttention = 'need_attention';
  static const String hidden = 'hidden';
}

/// One real plant at one GPS point on campus, linked to a [Species].
/// This is what map markers and navigation point to.
class Plant {
  final String id;
  final String speciesId;
  final double lat;
  final double lng;
  final String landmark;
  final String notes;
  final bool sample; // true for seed/sample data, false for field records

  /// One of [PlantStatus.pending], [PlantStatus.approved],
  /// [PlantStatus.rejected].
  final String status;

  /// Who submitted this plant (shown as credit once approved).
  final String contributorName;
  final String department;

  /// ISO-8601 submission time, empty for seed/legacy records.
  final String submittedAt;

  /// Path in the Supabase Storage `plant-photos` bucket, or null.
  /// Legacy single-photo path; new records use [photoPaths] (max 3).
  final String? photoPath;

  /// Owner auth user id (null for seed/legacy/admin rows).
  final String? ownerId;
  final int? quantity;
  final bool quantityUncountable;
  final String condition; // Healthy | Damaged | Diseased | Dead
  final String localName;
  final String threats;

  /// Up to 3 storage paths in the private plant-photos bucket.
  final List<String> photoPaths;

  /// Admin reject reason / need-attention guidance shown to owner.
  final String reviewNote;
  final String reviewedAt;
  final double? heightM; // approx height metres, pin size

  const Plant({
    required this.id,
    required this.speciesId,
    required this.lat,
    required this.lng,
    required this.landmark,
    this.notes = '',
    this.sample = false,
    this.status = PlantStatus.approved,
    this.contributorName = '',
    this.department = '',
    this.submittedAt = '',
    this.photoPath,
    this.ownerId,
    this.quantity,
    this.quantityUncountable = false,
    this.condition = 'Healthy',
    this.localName = '',
    this.threats = '',
    this.photoPaths = const [],
    this.reviewNote = '',
    this.reviewedAt = '',
    this.heightM,
  });

  bool get isApproved => status == PlantStatus.approved;
  bool get isPending => status == PlantStatus.pending;
  bool get isRejected => status == PlantStatus.rejected;
  bool get isNeedAttention => status == PlantStatus.needAttention;
  bool get isHidden => status == PlantStatus.hidden;

  List<String> get allPhotoPaths =>
      photoPaths.isNotEmpty ? photoPaths : (photoPath == null ? const [] : [photoPath!]);

  /// "Added by: <name>, <department>" credit, or empty when unknown
  /// (seed data and records migrated from the previous version).
  String get creditLabel {
    if (contributorName.isEmpty) return '';
    if (department.isEmpty) return 'Added by: $contributorName';
    return 'Added by: $contributorName, $department';
  }

  Plant copyWith({
    String? speciesId,
    double? lat,
    double? lng,
    String? landmark,
    String? notes,
    String? status,
    String? contributorName,
    String? department,
    int? quantity,
    bool? quantityUncountable,
    String? condition,
    String? localName,
    String? threats,
    List<String>? photoPaths,
    String? reviewNote,
    double? heightM,
  }) =>
      Plant(
        id: id,
        speciesId: speciesId ?? this.speciesId,
        lat: lat ?? this.lat,
        lng: lng ?? this.lng,
        landmark: landmark ?? this.landmark,
        notes: notes ?? this.notes,
        sample: sample,
        status: status ?? this.status,
        contributorName: contributorName ?? this.contributorName,
        department: department ?? this.department,
        submittedAt: submittedAt,
        photoPath: photoPath,
        ownerId: ownerId,
        quantity: quantity ?? this.quantity,
        quantityUncountable: quantityUncountable ?? this.quantityUncountable,
        condition: condition ?? this.condition,
        localName: localName ?? this.localName,
        threats: threats ?? this.threats,
        photoPaths: photoPaths ?? this.photoPaths,
        reviewNote: reviewNote ?? this.reviewNote,
        reviewedAt: reviewedAt,
        heightM: heightM ?? this.heightM,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'speciesId': speciesId,
        'lat': lat,
        'lng': lng,
        'landmark': landmark,
        'notes': notes,
        'sample': sample,
        'status': status,
        'contributorName': contributorName,
        'department': department,
        'submittedAt': submittedAt,
        'photoPath': photoPath,
        'ownerId': ownerId,
        'quantity': quantity,
        'quantityUncountable': quantityUncountable,
        'condition': condition,
        'localName': localName,
        'threats': threats,
        'photoPaths': photoPaths,
        'reviewNote': reviewNote,
        'reviewedAt': reviewedAt,
        'heightM': heightM,
      };

  factory Plant.fromJson(Map<String, dynamic> j) => Plant(
        id: j['id'] as String,
        speciesId: j['speciesId'] as String,
        lat: (j['lat'] as num).toDouble(),
        lng: (j['lng'] as num).toDouble(),
        landmark: j['landmark'] as String? ?? '',
        notes: j['notes'] as String? ?? '',
        sample: j['sample'] as bool? ?? false,
        // Migration: records saved by the previous version have no
        // status/contributor fields. They were already visible, so
        // they stay approved, with no contributor credit.
        status: j['status'] as String? ?? PlantStatus.approved,
        contributorName: j['contributorName'] as String? ?? '',
        department: j['department'] as String? ?? '',
        submittedAt: j['submittedAt'] as String? ?? '',
        photoPath: j['photoPath'] as String?,
        ownerId: j['ownerId'] as String?,
        quantity: (j['quantity'] as num?)?.toInt(),
        quantityUncountable: j['quantityUncountable'] as bool? ?? false,
        condition: j['condition'] as String? ?? 'Healthy',
        localName: j['localName'] as String? ?? '',
        threats: j['threats'] as String? ?? '',
        photoPaths: ((j['photoPaths'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList(),
        reviewNote: j['reviewNote'] as String? ?? '',
        reviewedAt: j['reviewedAt'] as String? ?? '',
        heightM: (j['heightM'] as num?)?.toDouble(),
      );

  /// Row shape of the Supabase `plants` table (snake_case columns).
  /// `submitted_at` is set by the database default, so it is not sent.
  Map<String, dynamic> toSupabaseRow() => {
        'id': id,
        'species_id': speciesId,
        'lat': lat,
        'lng': lng,
        'landmark': landmark,
        'notes': notes,
        'sample': sample,
        'status': status,
        'contributor_name': contributorName,
        'department': department,
        'photo_path': allPhotoPaths.isEmpty ? null : allPhotoPaths.first,
        if (ownerId != null) 'owner_id': ownerId,
        'quantity': quantity,
        'quantity_uncountable': quantityUncountable,
        'condition': condition,
        'local_name': localName,
        'threats': threats,
        'photo_paths': photoPaths,
        if (heightM != null) 'height_m': heightM,
      };

  factory Plant.fromSupabaseRow(Map<String, dynamic> j) => Plant(
        id: j['id'] as String,
        speciesId: j['species_id'] as String,
        lat: (j['lat'] as num).toDouble(),
        lng: (j['lng'] as num).toDouble(),
        landmark: j['landmark'] as String? ?? '',
        notes: j['notes'] as String? ?? '',
        sample: j['sample'] as bool? ?? false,
        status: j['status'] as String? ?? PlantStatus.pending,
        contributorName: j['contributor_name'] as String? ?? '',
        department: j['department'] as String? ?? '',
        submittedAt: j['submitted_at'] as String? ?? '',
        photoPath: j['photo_path'] as String?,
        ownerId: j['owner_id'] as String?,
        quantity: (j['quantity'] as num?)?.toInt(),
        quantityUncountable: j['quantity_uncountable'] as bool? ?? false,
        condition: j['condition'] as String? ?? 'Healthy',
        localName: j['local_name'] as String? ?? '',
        threats: j['threats'] as String? ?? '',
        photoPaths: ((j['photo_paths'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList(),
        reviewNote: j['review_note'] as String? ?? '',
        reviewedAt: j['reviewed_at'] as String? ?? '',
        heightM: (j['height_m'] as num?)?.toDouble(),
      );

  static String encodeList(List<Plant> plants) =>
      jsonEncode(plants.map((p) => p.toJson()).toList());

  static List<Plant> decodeList(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map((e) => Plant.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return [];
    }
  }
}

String encodeSpeciesList(List<Species> species) =>
    jsonEncode(species.map((s) => s.toJson()).toList());

List<Species> decodeSpeciesList(String? raw) {
  if (raw == null || raw.isEmpty) return [];
  try {
    final list = jsonDecode(raw) as List;
    return list
        .map((e) => Species.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  } catch (_) {
    return [];
  }
}


/// Signed-in user's profile (profiles table, owner-only RLS).
class UserProfile {
  final String id;
  final String email;
  final String college;
  final String fullName;
  final String department;
  final String role;
  final String studentLevel;
  final String gender;
  final String avatar;
  final String username;
  final String registrationNo;
  final String session;
  final String residence;
  final String phone;
  final String bloodGroup;
  final String address;
  final String dateOfBirth;
  final String bio;
  final String favouritePlant;

  const UserProfile({
    required this.id,
    required this.email,
    this.college = 'Government Edward College',
    this.fullName = '',
    this.department = '',
    this.role = 'Student',
    this.studentLevel = '',
    this.gender = '',
    this.avatar = '🌱',
    this.username = '',
    this.registrationNo = '',
    this.session = '',
    this.residence = '',
    this.phone = '',
    this.bloodGroup = '',
    this.address = '',
    this.dateOfBirth = '',
    this.bio = '',
    this.favouritePlant = '',
  });

  Map<String, dynamic> toSupabaseRow() => {
        'id': id,
        'email': email,
        'college': college,
        'full_name': fullName,
        'department': department,
        'role': role,
        'student_level': studentLevel,
        'gender': gender,
        'avatar': avatar,
        'username': username,
        'registration_no': registrationNo,
        'session': session,
        'residence': residence,
        'phone': phone,
        'blood_group': bloodGroup,
        'address': address,
        'date_of_birth': dateOfBirth,
        'bio': bio,
        'favourite_plant': favouritePlant,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };

  /// Columns present in EVERY deployed profiles table (fix list 9:
  /// the live table lacked student_level/gender/avatar, so even the
  /// old core fallback failed with PGRST204 -> "Could not save").
  Map<String, dynamic> toCoreRow() => {
        'id': id, 'email': email, 'college': college,
        'full_name': fullName, 'department': department, 'role': role,
        'phone': phone,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };

  bool get isComplete =>
      fullName.trim().length >= 3 &&
      department.trim().length >= 2 &&
      role.isNotEmpty &&
      gender.isNotEmpty;

  factory UserProfile.fromSupabaseRow(Map<String, dynamic> j) => UserProfile(
        id: j['id'] as String,
        email: j['email'] as String? ?? '',
        college: j['college'] as String? ?? 'Government Edward College',
        fullName: j['full_name'] as String? ?? '',
        department: j['department'] as String? ?? '',
        role: j['role'] as String? ?? 'Student',
        studentLevel: j['student_level'] as String? ?? '',
        gender: j['gender'] as String? ?? '',
        avatar: j['avatar'] as String? ?? '🌱',
        username: j['username'] as String? ?? '',
        registrationNo: j['registration_no'] as String? ?? '',
        session: j['session'] as String? ?? '',
        residence: j['residence'] as String? ?? '',
        phone: j['phone'] as String? ?? '',
        bloodGroup: j['blood_group'] as String? ?? '',
        address: j['address'] as String? ?? '',
        dateOfBirth: j['date_of_birth'] as String? ?? '',
        bio: j['bio'] as String? ?? '',
        favouritePlant: j['favourite_plant'] as String? ?? '',
      );
}

/// Report / suggest-edit on an approved plant (reports table).
class PlantReport {
  final String id;
  final String plantId;
  final String plantName;
  final String? reporterId;
  final String reporterName;
  final String department;
  final String reportType;
  final String message;
  final Map<String, dynamic> suggested;
  final String status;
  final String reviewNote;
  final String submittedAt;

  const PlantReport({
    required this.id,
    required this.plantId,
    this.plantName = '',
    this.reporterId,
    this.reporterName = '',
    this.department = '',
    this.reportType = 'Suggest edit',
    this.message = '',
    this.suggested = const {},
    this.status = PlantStatus.pending,
    this.reviewNote = '',
    this.submittedAt = '',
  });

  Map<String, dynamic> toSupabaseRow() => {
        'id': id,
        'plant_id': plantId,
        'plant_name': plantName,
        if (reporterId != null) 'reporter_id': reporterId,
        'reporter_name': reporterName,
        'department': department,
        'report_type': reportType,
        'message': message,
        'suggested': suggested,
        'status': status,
      };

  factory PlantReport.fromSupabaseRow(Map<String, dynamic> j) => PlantReport(
        id: j['id'] as String,
        plantId: j['plant_id'] as String? ?? '',
        plantName: j['plant_name'] as String? ?? '',
        reporterId: j['reporter_id'] as String?,
        reporterName: j['reporter_name'] as String? ?? '',
        department: j['department'] as String? ?? '',
        reportType: j['report_type'] as String? ?? 'Suggest edit',
        message: j['message'] as String? ?? '',
        suggested: j['suggested'] is Map
            ? Map<String, dynamic>.from(j['suggested'] as Map)
            : const {},
        status: j['status'] as String? ?? PlantStatus.pending,
        reviewNote: j['review_note'] as String? ?? '',
        submittedAt: j['submitted_at'] as String? ?? '',
      );
}
