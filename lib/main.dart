import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/services.dart';

import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart' hide Path;
import 'package:sensors_plus/sensors_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'models.dart';
import 'plant_info_service.dart';
import 'plant_repository.dart';
import 'push_notifications.dart';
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
  initPushNotifications();
  loadSeenAttention();
  runApp(const FloraApp());
}

/// Single source for the in-app version. Keep in sync with the
/// pubspec.yaml version on every release, or the update check
/// will keep offering the installed release as an update.
const String kAppVersion = '1.10.0';
/// True while turn-by-turn navigation runs: shell hides bottom nav.
final ValueNotifier<bool> kNavigationActive = ValueNotifier<bool>(false);

/// CARTO basemap key placeholder. Empty = keyless fallback tiles
/// (OpenStreetMap / Esri reference labels) so no "API KEY REQUIRED"
/// watermark ever shows. Paste a free CARTO basemap key here to use
/// CARTO Voyager + labels; the key is a public tile key, quota only.
const String kCartoApiKey = 'cb1_5tu3_1_01a7404ffec502a9ad83d455';
String cartoTile(String style) => kCartoApiKey.isEmpty
    ? 'https://tile.openstreetmap.org/{z}/{x}/{y}.png'
    : 'https://{s}.basemaps.cartocdn.com/$style/{z}/{x}/{y}.png?key=$kCartoApiKey';
const String kLabelsTile =
    'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Reference_Overlay/MapServer/tile/{z}/{y}/{x}';
String get labelsTile => kCartoApiKey.isEmpty
    ? kLabelsTile
    : 'https://{s}.basemaps.cartocdn.com/light_only_labels/{z}/{x}/{y}.png?key=$kCartoApiKey';
String get mapAttribution => kCartoApiKey.isEmpty
    ? '© OpenStreetMap contributors · Esri'
    : '© OpenStreetMap contributors © CARTO';
Widget requiredLabel(String label) {
  if (!label.endsWith(' *')) return Text(label);
  return Text.rich(TextSpan(children: [
    TextSpan(text: label.substring(0, label.length - 2)),
    const TextSpan(text: ' *', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
  ]));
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
const List<String> kThreats = ['None','Branch broken','Disease / pest','May be cut','Construction damage','Water shortage','Litter / pollution','Animal damage','Other'];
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
  'Pond - Botany',
  'Pond - Economics',
  "Principal's Residence",
  'Shaheed Minar',
  'SM Hall',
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

/// Rejected contributions stay visible to their owner for 30 days
/// after review (falling back to submission time), then are hidden
/// client-side. Records with no usable date stay visible.
bool isRejectedExpired(Plant p) {
  if (!p.isRejected) return false;
  final when =
      DateTime.tryParse(p.reviewedAt) ?? DateTime.tryParse(p.submittedAt);
  if (when == null) return false;
  return DateTime.now().difference(when) > const Duration(days: 30);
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
    'optional': ['optional', 'ঐচ্ছিক'],
    'searchingPlants': ['Searching plants…', 'গাছ খোঁজা হচ্ছে…'],
    'noPlantSuggestions': ['No matching plant — keep typing or check spelling', 'মিলে এমন গাছ নেই — লিখতে থাকুন বা বানান যাচাই করুন'],
    'showPassword': ['Show password', 'পাসওয়ার্ড দেখান'],
    'hidePassword': ['Hide password', 'পাসওয়ার্ড লুকান'],
    'noPlantsYet': ['No approved plants yet — real field data will appear here', 'এখনো অনুমোদিত গাছ নেই — আসল মাঠের ডেটা এখানে আসবে'],
    'dobTooYoung': ['Date of birth must show age 12 or above (DD-MM-YYYY)', 'জন্মতারিখে বয়স কমপক্ষে ১২ বছর হতে হবে (DD-MM-YYYY)'],
    'emailAlreadyAccount': ['An account already exists with this email. Please log in.', 'এই ইমেইলে আগেই অ্যাকাউন্ট খোলা আছে। অনুগ্রহ করে লগইন করুন।'],
    'completeProfileFirst': ['Complete your profile first, then add plants', 'আগে প্রোফাইল সম্পূর্ণ করুন, তারপর গাছ যোগ করুন'],
    'submitFailed': ['Could not submit: {error}', 'জমা দেওয়া যায়নি: {error}'],
    'profileMissingError': ['Profile not found — complete your profile first', 'প্রোফাইল পাওয়া যায়নি — আগে প্রোফাইল সম্পূর্ণ করুন'],
    'weatherDashboard': ['Weather dashboard', 'আবহাওয়া ড্যাশবোর্ড'],
    'weatherHealthy': ['Healthy weather', 'স্বাস্থ্যকর আবহাওয়া'],
    'weatherModerate': ['Moderate air — sensitive people take care', 'মাঝারি বাতাস — সংবেদনশীলরা সতর্ক থাকুন'],
    'weatherUnhealthy': ['Unhealthy air — mask recommended', 'অস্বাস্থ্যকর বাতাস — মাস্ক ব্যবহার করুন'],
    'weatherVeryUnhealthy': ['Very unhealthy air — avoid outdoor work', 'খুব অস্বাস্থ্যকর বাতাস — বাইরের কাজ এড়িয়ে চলুন'],
    'weatherRain': ['Rain now — take an umbrella', 'এখন বৃষ্টি — ছাতা নিন'],
    'weatherHot': ['Very hot — drink water, stay in shade', 'খুব গরম — পানি পান করুন, ছায়ায় থাকুন'],
    'weatherLive': ['Live · updates automatically', 'লাইভ · নিজে নিজে আপডেট হয়'],
    'feelsLike': ['Feels like', 'অনুভূত তাপমাত্রা'],
    'dewPoint': ['Dew point', 'শিশিরাঙ্ক'],
    'pressure': ['Pressure', 'চাপ'],
    'cloudCover': ['Cloud cover', 'মেঘের পরিমাণ'],
    'precipitation': ['Precipitation', 'বৃষ্টিপাত'],
    'windGust': ['Wind gust', 'দমকা বাতাস'],
    'magneticField': ['Magnetic field', 'চৌম্বক ক্ষেত্র'],
    'notificationsSettings': ['Notification settings', 'বিজ্ঞপ্তির সেটিংস'],
    'refreshLimit': ['Manual refresh is once per 12 hours. Data updates automatically in real time.', 'ম্যানুয়াল রিফ্রেশ ১২ ঘণ্টায় একবার। ডেটা নিজে নিজে রিয়েল-টাইমে আপডেট হয়।'],
    'refreshAvailableIn': ['Next manual refresh in {time}', 'পরের ম্যানুয়াল রিফ্রেশ {time} পরে'],
    'dataSection': ['Data', 'ডাটা'],
    'notificationSettings': ['Notifications', 'নোটিফিকেশন'],
    'notificationSettingsSub': ['Notification preferences', 'নোটিফিকেশন পছন্দ'],
    'refreshWait': ['Data updates live. Manual refresh again in {hours}.', 'ডাটা লাইভ আপডেট হয়। {hours} পরে আবার ম্যানুয়াল রিফ্রেশ করা যাবে।'],
    'deletePlant': ['Delete plant', 'গাছ মুছে ফেলুন'],
    'deletePlantConfirm': ['Delete this plant from the database and its photos? This cannot be undone.', 'ডাটাবেস ও ছবিসহ এই গাছ মুছে ফেলবেন? এটি ফেরানো যাবে না।'],
    'plantDeleted': ['Plant deleted', 'গাছ মুছে ফেলা হয়েছে'],
    'delete': ['Delete', 'মুছুন'],
    'None': ['None', 'নেই'],
    'Branch broken': ['Branch broken', 'ডাল ভাঙা'],
    'Disease / pest': ['Disease / pest', 'রোগ / পোকা'],
    'May be cut': ['May be cut', 'কাটা হতে পারে'],
    'Construction damage': ['Construction damage', 'নির্মাণে ক্ষতি'],
    'Water shortage': ['Water shortage', 'পানির অভাব'],
    'Litter / pollution': ['Litter / pollution', 'ময়লা / দূষণ'],
    'Animal damage': ['Animal damage', 'প্রাণীর ক্ষতি'],
    'threatsManual': ['Write the threat manually', 'ঝুঁকিটি নিজে লিখুন'],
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
    'checkingUpdates': ['Checking for updates...', 'আপডেট চেক করা হচ্ছে...'],
    'latestVersion': ['You\'re on the latest version', 'আপনি সর্বশেষ সংস্করণ ব্যবহার করছেন'],
    'updateAvailable': ['Update available', 'আপডেট পাওয়া গেছে'],
    'updateAvailableVersion': ['Update available v{version}', 'আপডেট পাওয়া গেছে v{version}'],
    'updateAvailableBody': ['Campus Flora Explorer v{version} is available. Download it now?', 'Campus Flora Explorer v{version} পাওয়া যাচ্ছে। এখনই ডাউনলোড করবেন?'],
    'whatsNew': ['What\'s new', 'নতুন কী আছে'],
    'apkSize': ['APK size: {size} MB', 'APK-এর আকার: {size} MB'],
    'cancel': ['Cancel', 'বাতিল'],
    'update': ['Update', 'আপডেট'],
    'version': ['Version {version}', 'সংস্করণ {version}'],
    'versionColon': ['Version: {version}', 'সংস্করণ: {version}'],
    'freeSource': ['Free • Source Available • ', 'ফ্রি • সোর্স উন্মুক্ত • '],
    'noAds': ['No Ads', 'বিজ্ঞাপন নেই'],
    'welcomeTagline': ['Explore, learn and navigate to every campus plant', 'ক্যাম্পাসের প্রতিটি গাছ খুঁজুন, জানুন, পৌঁছান'],
    'applicationStatus': ['Application Status', 'অ্যাপ্লিকেশন স্ট্যাটাস'],
    'loadingPlants': ['Loading plants...', 'গাছ লোড হচ্ছে...'],
    'loadingPct': ['Loading... {pct}%', 'লোড হচ্ছে... {pct}%'],
    'developedBy': ['Developed by', 'ডেভেলপ করেছেন'],
    'loadingCampus': ['Loading your campus…', 'আপনার ক্যাম্পাস লোড হচ্ছে…'],
    'loadingSettings': ['Loading settings…', 'সেটিংস লোড হচ্ছে…'],
    'loadingPlantsEllipsis': ['Loading plants…', 'গাছ লোড হচ্ছে…'],
    'almostReady': ['Almost ready…', 'প্রায় প্রস্তুত…'],
    'couldNotOpenLink': ['Could not open link', 'লিংক খোলা যায়নি'],
    'unknownSpecies': ['Unknown species', 'অজানা প্রজাতি'],
    'selectCampusTagline': ['Explore, Learn, and Document\nCampus Plant Diversity', 'ক্যাম্পাসের উদ্ভিদ বৈচিত্র্য খুঁজুন, জানুন ও নথিভুক্ত করুন'],
    'selectYourCampus': ['Select Your Campus', 'আপনার ক্যাম্পাস নির্বাচন করুন'],
    'selectCampusNote': ['Shown only on first launch — your choice is remembered.', 'শুধু প্রথমবার দেখানো হয় — আপনার পছন্দ মনে রাখা হবে।'],
    'govtEdwardCollege': ['Government Edward College', 'সরকারি এডওয়ার্ড কলেজ'],
    'govtEdwardCollegePabna': ['Government Edward College, Pabna', 'সরকারি এডওয়ার্ড কলেজ, পাবনা'],
    'pabnaBangladesh': ['Pabna, Bangladesh', 'পাবনা, বাংলাদেশ'],
    'moreCampusesLater': ['More campuses coming later', 'আরও ক্যাম্পাস শীঘ্রই আসছে'],
    'continue': ['Continue →', 'এগিয়ে যান →'],
    'validEmail': ['Enter a valid email address', 'সঠিক ইমেইল ঠিকানা দিন'],
    'tempEmailNotAllowed': ['Temporary email is not allowed', 'অস্থায়ী ইমেইল অনুমোদিত নয়'],
    'allowedEmailDomains': ['Use a Gmail, Yahoo, .edu or .bd email to sign up', 'সাইন আপের জন্য Gmail, Yahoo, .edu বা .bd ইমেইল ব্যবহার করুন'],
    'emailContainsName': ['Email should contain part of your full name', 'ইমেইলে আপনার পুরো নামের অংশ থাকতে হবে'],
    'enterCollege': ['Enter your college name', 'আপনার কলেজের নাম দিন'],
    'enterFullName': ['Enter your full name', 'আপনার পুরো নাম দিন'],
    'enterDepartment': ['Enter your department', 'আপনার বিভাগের নাম দিন'],
    'collegeName': ['College name', 'কলেজের নাম'],
    'fullName': ['Full Name', 'পুরো নাম'],
    'fullNameHint': ['e.g. Md Karim Rahman', 'যেমন Md Karim Rahman'],
    'department': ['Department', 'বিভাগ'],
    'departmentOptional': ['Department (optional)', 'বিভাগ (ঐচ্ছিক)'],
    'departmentHint': ['e.g. Botany', 'যেমন উদ্ভিদবিজ্ঞান'],
    'role': ['Role · পরিচয়', 'পরিচয় · Role'],
    'level': ['Level', 'স্তর'],
    'gender': ['Gender', 'লিঙ্গ'],
    'email': ['Email', 'ইমেইল'],
    'chooseAvatar': ['Choose your avatar', 'আপনার অ্যাভাটার বেছে নিন'],
    'enterEmail': ['Enter your email', 'আপনার ইমেইল দিন'],
    'codeSentToEmail': ['Email code sent to {email}', '{email}-এ ইমেইল কোড পাঠানো হয়েছে'],
    'couldNotSendCode': ['Could not send code. Check email / try again later', 'কোড পাঠানো যায়নি। ইমেইল যাচাই করুন / পরে আবার চেষ্টা করুন'],
    'wrongExpiredCode': ['Wrong or expired code', 'ভুল বা মেয়াদোত্তীর্ণ কোড'],
    'enterEmailPassword': ['Enter your email and password', 'আপনার ইমেইল ও পাসওয়ার্ড দিন'],
    'signInFailed': ['Sign in failed. Check email and password', 'সাইন ইন ব্যর্থ হয়েছে। ইমেইল ও পাসওয়ার্ড যাচাই করুন'],
    'signupIntro': ['Create your profile to add plants and track your contributions. An email code will be emailed — no password needed.', 'গাছ যোগ করতে ও আপনার অবদান দেখতে প্রোফাইল তৈরি করুন। ইমেইলে একটি কোড পাঠানো হবে — পাসওয়ার্ড লাগবে না।'],
    'loginIntro': ['Login with an email code. Your profile and contributions will come back on any phone.', 'ইমেইল কোড দিয়ে লগইন করুন। যেকোনো ফোনে আপনার প্রোফাইল ও অবদান ফিরে আসবে।'],
    'useEmailCodeInstead': ['Use email code instead', 'পরিবর্তে ইমেইল কোড ব্যবহার করুন'],
    'usePasswordInstead': ['Use password instead', 'পরিবর্তে পাসওয়ার্ড ব্যবহার করুন'],
    'password': ['Password', 'পাসওয়ার্ড'],
    'pleaseWait': ['Please wait…', 'অনুগ্রহ করে অপেক্ষা করুন…'],
    'signIn': ['Sign in', 'সাইন ইন'],
    'sendEmailCode': ['Send email code', 'ইমেইল কোড পাঠান'],
    'codeSentTo': ['Code sent to {email}', '{email}-এ কোড পাঠানো হয়েছে'],
    'emailCode': ['Email code', 'ইমেইল কোড'],
    'verifyContinue': ['Verify & continue', 'যাচাই করে এগিয়ে যান'],
    'resendCode': ['Resend code', 'আবার কোড পাঠান'],
    'alreadyAccount': ['Already have an account? Login', 'আগে থেকেই অ্যাকাউন্ট আছে? লগইন করুন'],
    'newHere': ['New here? Create account', 'নতুন এসেছেন? অ্যাকাউন্ট তৈরি করুন'],
    'signInGoogle': ['Sign in with Google', 'Google দিয়ে সাইন ইন করুন'],
    'orDivider': ['or', 'অথবা'],
    'googleFailed': ['Google sign-in could not start. Try email code instead.', 'Google সাইন ইন শুরু করা যায়নি। ইমেইল কোড ব্যবহার করুন।'],
    'completeProfileIntro': ['Welcome! Complete your profile to add plants and track contributions.', 'স্বাগতম! গাছ যোগ করতে ও অবদান দেখতে প্রোফাইল সম্পূর্ণ করুন।'],
    'browseOnlySignup': ['browse only, signup needed to add plants', 'শুধু দেখতে পারবেন, গাছ যোগ করতে সাইন আপ লাগবে'],
    'loginToSeeProfile': ['Login to see your profile', 'প্রোফাইল দেখতে লগইন করুন'],
    'completeProfile': ['Complete profile', 'প্রোফাইল সম্পূর্ণ করুন'],
    'editProfile': ['Edit Profile', 'প্রোফাইল সম্পাদনা করুন'],
    'profileSaved': ['Profile saved', 'প্রোফাইল সংরক্ষিত হয়েছে'],
    'couldNotSave': ['Could not save', 'সংরক্ষণ করা যায়নি'],
    'saveProfile': ['Save profile', 'প্রোফাইল সংরক্ষণ করুন'],
    'liveData': ['Live data from the online database', 'অনলাইন ডাটাবেস থেকে সরাসরি ডেটা'],
    'offlineCached': ['Offline — showing last cached online data', 'অফলাইন — সর্বশেষ সংরক্ষিত অনলাইন ডেটা দেখানো হচ্ছে'],
    'sampleSeedComing': ['Sample seed data — field data coming', 'নমুনা ডেটা — মাঠের ডেটা আসছে'],
    'exploreGreenCampus': ['Explore your campus', 'আপনার ক্যাম্পাস ঘুরে দেখুন'],
    'govtEdwardShort': ['Govt. Edward College, Pabna', 'সরকারি এডওয়ার্ড কলেজ, পাবনা'],
    'mapSearchNavigate': ['Map, search and navigate to every plant', 'প্রতিটি গাছ মানচিত্রে খুঁজুন ও পৌঁছান'],
    'weatherTemp': ['Temperature', 'তাপমাত্রা'],
    'weatherWind': ['Wind speed', 'বাতাসের গতি'],
    'weatherHumidity': ['Humidity', 'আর্দ্রতা'],
    'weatherMagnetic': ['Magnetic field (μT)', 'চৌম্বক ক্ষেত্র (μT)'],
    'weatherUv': ['UV index', 'UV সূচক'],
    'weatherAqi': ['Air quality (US AQI)', 'বাতাসের মান (US AQI)'],
    'waitingToSync': ['{count} waiting to sync', '{count}টি সিঙ্কের অপেক্ষায়'],
    'locationPermissionNeeded': ['Location permission needed', 'অবস্থানের অনুমতি প্রয়োজন'],
    'couldNotGetGps': ['Could not get GPS location', 'GPS অবস্থান পাওয়া যায়নি'],
    'satellite': ['Satellite', 'স্যাটেলাইট'],
    'minWalk': ['min walk', 'মিনিট হাঁটা'],
    'min': ['min', 'মিনিট'],
    'straightLineGuide': ['Straight-line guide (walking route unavailable)', 'সরলরেখার নির্দেশনা (হাঁটার রুট পাওয়া যায়নি)'],
    'photoCredit': ['Photo: {credit} · iNaturalist', 'ছবি: {credit} · iNaturalist'],
    'localName': ['Local name', 'স্থানীয় নাম'],
    'condition': ['Condition', 'অবস্থা'],
    'quantity': ['Quantity', 'পরিমাণ'],
    'manyUncountable': ['Many (uncountable)', 'অনেক (গণনা করা যায় না)'],
    'notes': ['Notes', 'নোট'],
    'threats': ['Threats', 'ঝুঁকি'],
    'authenticSources': ['From authentic sources', 'নির্ভরযোগ্য সূত্র থেকে'],
    'onlineInfoFailed': ['Online information could not be loaded (offline?). Local data above still works.', 'অনলাইন তথ্য লোড করা যায়নি (অফলাইন?)। উপরের স্থানীয় ডেটা এখনো কাজ করবে।'],
    'inatCommonName': ['iNaturalist common name: {name}', 'iNaturalist-এর প্রচলিত নাম: {name}'],
    'gbifTaxonomy': ['GBIF taxonomy: family {family}', 'GBIF শ্রেণিবিন্যাস: পরিবার {family}'],
    'gbifGenus': [', genus {genus}', ', গণ {genus}'],
    'reportSubmitted': ['Report submitted for admin approval', 'অ্যাডমিনের অনুমোদনের জন্য রিপোর্ট জমা হয়েছে'],
    'type': ['Type', 'ধরন'],
    'whatWrong': ['What is wrong / what should change?', 'কী ভুল আছে / কী বদলানো উচিত?'],
    'reportHint': ['e.g. This is actually a Jarul, not Krishnachura…', 'যেমন এটি আসলে জারুল, কৃষ্ণচূড়া নয়…'],
    'suggestedLandmark': ['Suggested landmark (optional)', 'প্রস্তাবিত স্থান (ঐচ্ছিক)'],
    'suggestedNotes': ['Suggested notes (optional)', 'প্রস্তাবিত নোট (ঐচ্ছিক)'],
    'adminApprovalRequired': ['Admin approval is required before any change takes effect.', 'কোনো পরিবর্তন কার্যকর হওয়ার আগে অ্যাডমিনের অনুমোদন প্রয়োজন।'],
    'writeShortMessage': ['Write a short message', 'সংক্ষেপে বার্তা লিখুন'],
    'submit': ['Submit', 'জমা দিন'],
    'noPlantsFound': ['No plants found', 'কোনো গাছ পাওয়া যায়নি'],
    'campusCentreNote': ['Campus centre (tap GPS to use your location)', 'ক্যাম্পাসের কেন্দ্র (আপনার অবস্থান ব্যবহার করতে GPS চাপুন)'],
    'existingLocation': ['Existing location', 'বিদ্যমান অবস্থান'],
    'maxPhotos': ['Maximum 3 photos', 'সর্বোচ্চ ৩টি ছবি'],
    'camera': ['Camera', 'ক্যামেরা'],
    'galleryUpTo3': ['Gallery (up to 3)', 'গ্যালারি (সর্বোচ্চ ৩টি)'],
    'photoPickerFailed': ['Photo picker failed', 'ছবি বেছে নেওয়া যায়নি'],
    'gpsAccuracyNote': ['GPS ±{accuracy} m — check the point before saving', 'GPS ±{accuracy} মি. — সংরক্ষণের আগে বিন্দুটি যাচাই করুন'],
    'validLatLng': ['Enter valid latitude / longitude', 'সঠিক অক্ষাংশ / দ্রাঘিমাংশ দিন'],
    'newSpeciesNeedsNames': ['New species needs English + scientific name', 'নতুন প্রজাতির জন্য ইংরেজি ও বৈজ্ঞানিক নাম লাগবে'],
    'writeLandmarkName': ['Write the landmark name', 'স্থানের নাম লিখুন'],
    'savedResubmitted': ['Saved & resubmitted for approval', 'সংরক্ষিত ও অনুমোদনের জন্য আবার জমা হয়েছে'],
    'publishedToMap': ['Published to the map', 'মানচিত্রে প্রকাশিত হয়েছে'],
    'submittedPending': ['Submitted — pending admin approval', 'জমা হয়েছে — অ্যাডমিনের অনুমোদনের অপেক্ষায়'],
    'offlineSavedSync': ['Offline: saved on this phone, will sync automatically', 'অফলাইন: এই ফোনে সংরক্ষিত হয়েছে, স্বয়ংক্রিয়ভাবে সিঙ্ক হবে'],
    'adminPublishBanner': ['As admin, your plant publishes straight to the online map, credited to Md Tayhid Hasan, Admin.', 'অ্যাডমিন হিসেবে আপনার গাছ সরাসরি অনলাইন মানচিত্রে প্রকাশিত হবে, কৃতিত্বে Md Tayhid Hasan, Admin।'],
    'userApprovalBanner': ['Your plant goes to admin approval first. Approved plants appear on every phone with your name credit.', 'আপনার গাছ প্রথমে অ্যাডমিনের অনুমোদনের জন্য যাবে। অনুমোদিত গাছ আপনার নামের কৃতিত্বসহ সব ফোনে দেখা যাবে।'],
    'photosTitle': ['Photos (max 3: whole plant / leaf / flower-fruit)', 'ছবি (সর্বোচ্চ ৩টি: পুরো গাছ / পাতা / ফুল-ফল)'],
    'addPhoto': ['Add photo', 'ছবি যোগ করুন'],
    'newSpeciesNotInList': ['New species (not in list)', 'নতুন প্রজাতি (তালিকায় নেই)'],
    'englishName': ['English name', 'ইংরেজি নাম'],
    'englishNameHint': ['e.g. Krishnachura', 'যেমন Krishnachura'],
    'banglaName': ['Bangla name', 'বাংলা নাম'],
    'scientificNameGbif': ['Scientific name (GBIF check)', 'বৈজ্ঞানিক নাম (GBIF যাচাই)'],
    'scientificHint': ['Start typing, e.g. Delonix…', 'লিখতে শুরু করুন, যেমন Delonix…'],
    'familyAutoGbif': ['Auto-filled from GBIF', 'GBIF থেকে স্বয়ংক্রিয়ভাবে পূরণ হবে'],
    'latitude': ['Latitude', 'অক্ষাংশ'],
    'longitude': ['Longitude', 'দ্রাঘিমাংশ'],
    'landmark': ['Landmark', 'স্থান'],
    'landmarkName': ['Landmark name', 'স্থানের নাম'],
    'writePlaceName': ['Write the place name', 'জায়গার নাম লিখুন'],
    'howManyPlants': ['How many plants?', 'কয়টি গাছ?'],
    'localNameOptional': ['Local name (optional)', 'স্থানীয় নাম (ঐচ্ছিক)'],
    'localNameHint': ['Name used locally, if different', 'স্থানীয়ভাবে ব্যবহৃত নাম, ভিন্ন হলে'],
    'threatsOptional': ['Threats (optional)', 'ঝুঁকি (ঐচ্ছিক)'],
    'threatsHint': ['e.g. Branch broken, disease spots, may be cut for construction…', 'যেমন ডাল ভাঙা, রোগের দাগ, নির্মাণের জন্য কাটা হতে পারে…'],
    'notesHint': ['Flowering now? Fruit? Anything special…', 'এখন ফুল ফুটছে? ফল ধরেছে? বিশেষ কিছু…'],
    'saveResubmit': ['Save & resubmit', 'সংরক্ষণ করে আবার জমা দিন'],
    'savePlant': ['Save plant', 'গাছ সংরক্ষণ করুন'],
    'loginContributions': ['Login to add plants and see your submission status, approval notifications and admin feedback here.', 'গাছ যোগ করতে এবং এখানে জমার অবস্থা, অনুমোদনের বিজ্ঞপ্তি ও অ্যাডমিনের মতামত দেখতে লগইন করুন।'],
    'attentionItems': ['{count} item(s) need your attention', '{count}টি বিষয়ে আপনার মনোযোগ প্রয়োজন'],
    'adminFeedbackBelow': ['Admin feedback is shown below — edit and resubmit.', 'অ্যাডমিনের মতামত নিচে দেখানো হয়েছে — সম্পাদনা করে আবার জমা দিন।'],
    'myPlants': ['My plants', 'আমার গাছ'],
    'noSubmissions': ['No submissions yet. Tap + to add your first plant.', 'এখনো কোনো জমা নেই। প্রথম গাছ যোগ করতে + চাপুন।'],
    'myReports': ['My reports / suggestions', 'আমার রিপোর্ট / পরামর্শ'],
    'noReports': ['No reports yet.', 'এখনো কোনো রিপোর্ট নেই।'],
    'approvedOnMap': ['🎉 Approved — now on the campus map!', '🎉 অনুমোদিত — এখন ক্যাম্পাসের মানচিত্রে!'],
    'editResubmit': ['Edit & resubmit', 'সম্পাদনা করে আবার জমা দিন'],
    'adminIntro': ['Submissions come from signed-in users in the online database. Approving publishes the plant on every phone\'s map with the contributor\'s credit.', 'জমাগুলো অনলাইন ডাটাবেসে সাইন-ইন করা ব্যবহারকারীদের কাছ থেকে আসে। অনুমোদন করলে অবদানকারীর কৃতিত্বসহ গাছটি সব ফোনের মানচিত্রে প্রকাশিত হবে।'],
    'nothingWaiting': ['Nothing waiting for review', 'পর্যালোচনার অপেক্ষায় কিছু নেই'],
    'reportsSuggestions': ['Reports / suggestions', 'রিপোর্ট / পরামর্শ'],
    'rejectedHidden': ['Rejected / hidden', 'বাতিল / লুকানো'],
    'byReporter': ['By: {name} · {department}', 'জমা দিয়েছেন: {name} · {department}'],
    'suggested': ['Suggested: {value}', 'প্রস্তাবিত: {value}'],
    'hideAlso': ['Also hide this plant from map', 'এই গাছটিকে মানচিত্র থেকেও লুকান'],
    'noteToReporter': ['Note to reporter (reject / need attention)', 'রিপোর্টকারীকে নোট (বাতিল / মনোযোগ প্রয়োজন)'],
    'reportReviewed': ['Report reviewed', 'রিপোর্ট পর্যালোচনা হয়েছে'],
    'couldNotReview': ['Could not review (offline?)', 'পর্যালোচনা করা যায়নি (অফলাইন?)'],
    'whyRejected': ['Why rejected?', 'কেন বাতিল করা হলো?'],
    'whatNeeded': ['What is needed for approval?', 'অনুমোদনের জন্য কী প্রয়োজন?'],
    'rejectHint': ['e.g. Duplicate of existing plant / wrong location…', 'যেমন বিদ্যমান গাছের পুনরাবৃত্তি / ভুল অবস্থান…'],
    'attentionHint': ['e.g. Add a clear leaf photo and correct the name…', 'যেমন পাতার স্পষ্ট ছবি যোগ করুন ও নাম ঠিক করুন…'],
    'send': ['Send', 'পাঠান'],
    'writeNoteContributor': ['Write a note for the contributor', 'অবদানকারীর জন্য নোট লিখুন'],
    'doneContributor': ['Done — contributor will see it in My Contributions', 'সম্পন্ন — অবদানকারী আমার অবদান-এ এটি দেখতে পাবেন'],
    'couldNotSaveOffline': ['Could not save (offline?)', 'সংরক্ষণ করা যায়নি (অফলাইন?)'],
    'scientific': ['Scientific', 'বৈজ্ঞানিক'],
    'familyHabit': ['Family / Habit', 'পরিবার / প্রকৃতি'],
    'addedBy': ['Added by', 'যোগ করেছেন'],
    'photos': ['Photos', 'ছবি'],
    'submitted': ['Submitted', 'জমা দেওয়া হয়েছে'],
    'status': ['Status', 'অবস্থা'],
    'reviewNote': ['Review note', 'পর্যালোচনার নোট'],
    'noPhotosSubmitted': ['No photos submitted', 'কোনো ছবি জমা দেওয়া হয়নি'],
    'editObservation': ['Edit / fix this observation', 'এই পর্যবেক্ষণ সম্পাদনা / ঠিক করুন'],
    'hideFromMap': ['Hide from map', 'মানচিত্র থেকে লুকান'],
    'restore': ['Restore', 'ফিরিয়ে আনুন'],
    'hiddenAutoDelete': ['Hidden — restore within 30 days, after that it is removed automatically.', 'লুকানো — ৩০ দিনের মধ্যে ফিরিয়ে আনুন, তারপর নিজে নিজে মুছে যাবে।'],
    'changeStart': ['Change start', 'শুরুর জায়গা বদলান'],
    'pickStartOnMap': ['Pick start on map', 'মানচিত্রে শুরুর জায়গা বাছুন'],
    'startPreviewNote': ['Preview from the chosen start. Pressing Start navigates from your current location.', 'বাছা শুরুর জায়গা থেকে প্রিভিউ। Start চাপলে আপনার বর্তমান অবস্থান থেকে নেভিগেশন হবে।'],
    'selectThisSpecies': ['Select this species', 'এই প্রজাতি বাছুন'],
    'collegeInfo': ['College information', 'কলেজের তথ্য'],
    'developerInfo': ['Developer information', 'ডেভেলপারের তথ্য'],
    'sourceWikipedia': ['Source: Wikipedia', 'উৎস: উইকিপিডিয়া'],
    'loadingInfo': ['Loading information…', 'তথ্য লোড হচ্ছে…'],
    'couldNotLoadInfo': ['Could not load information. Check your connection and try again.', 'তথ্য লোড হয়নি। সংযোগ দেখে আবার চেষ্টা করুন।'],
    'guest': ['Guest', 'অতিথি'],
    'browseOnlyLogin': ['Browse only — login to contribute', 'শুধু দেখতে পারবেন — অবদান রাখতে লগইন করুন'],
    'waitingSyncSub': ['{count} submission(s) waiting to sync', '{count}টি জমা সিঙ্কের অপেক্ষায়'],
    'refreshed': ['Refreshed', 'রিফ্রেশ হয়েছে'],
    'changeCampus': ['Change campus', 'ক্যাম্পাস বদলান'],
    'adminCounts': ['{plants} plant(s), {reports} report(s) waiting', '{plants}টি গাছ, {reports}টি রিপোর্ট অপেক্ষমাণ'],
    'licenseSummary': ['PolyForm Noncommercial License 1.0.0 — free for non-commercial use (personal, research, educational) keeping the Required Notice crediting Md Tayhid Hasan. Commercial use requires prior written permission.', 'PolyForm Noncommercial License 1.0.0 — Md Tayhid Hasan-কে কৃতিত্ব দেওয়া Required Notice রেখে অ-বাণিজ্যিক ব্যবহারের (ব্যক্তিগত, গবেষণা, শিক্ষামূলক) জন্য ফ্রি। বাণিজ্যিক ব্যবহারে আগে লিখিত অনুমতি লাগবে।'],
    'close': ['Close', 'বন্ধ করুন'],
    'aboutBody': ['A flora exploration map of Government Edward College, Pabna — search, browse and navigate to campus plants with verified botanical data. Students and staff contribute observations; the admin verifier approves them before they appear on the map, with contributor credit.', 'সরকারি এডওয়ার্ড কলেজ, পাবনার উদ্ভিদ অনুসন্ধানের মানচিত্র — যাচাই করা উদ্ভিদতাত্ত্বিক ডেটা দিয়ে ক্যাম্পাসের গাছ খুঁজুন, দেখুন ও পৌঁছান। শিক্ষার্থী ও কর্মীরা পর্যবেক্ষণ যোগ করেন; মানচিত্রে আসার আগে অ্যাডমিন যাচাইকারী অবদানকারীর কৃতিত্বসহ সেগুলো অনুমোদন করেন।'],
    'dataSourcesCredits': ['Data sources & credits', 'ডেটার সূত্র ও কৃতিত্ব'],
    'gbifDesc': ['Species name suggestions, taxonomy and family data.', 'প্রজাতির নামের পরামর্শ, শ্রেণিবিন্যাস ও পরিবারের ডেটা।'],
    'inatDesc': ['Species photos and common names, with photographer attribution shown beside each photo.', 'প্রজাতির ছবি ও প্রচলিত নাম, প্রতিটি ছবির পাশে আলোকচিত্রীর কৃতিত্বসহ।'],
    'wikiDesc': ['Bangla/English species descriptions (CC BY-SA).', 'বাংলা/ইংরেজি প্রজাতির বর্ণনা (CC BY-SA)।'],
    'powoDesc': ['Accepted names and native range reference links.', 'গৃহীত নাম ও আদি বিস্তারের রেফারেন্স লিংক।'],
    'osmDesc': ['Map data © OpenStreetMap contributors; satellite imagery © Esri.', 'মানচিত্রের ডেটা © OpenStreetMap অবদানকারী; স্যাটেলাইট ছবি © Esri।'],
    'cartoDesc': ['Map tiles and place labels © CARTO, based on OpenStreetMap data.', 'মানচিত্র টাইল ও জায়গার নাম © CARTO, OpenStreetMap ডেটার ভিত্তিতে।'],
    'openMeteoDesc': ['Weather, UV and air quality (AQI) data by Open-Meteo.com (CC BY 4.0).', 'আবহাওয়া, UV ও বায়ুর মান (AQI) ডেটা Open-Meteo.com (CC BY 4.0)।'],
    'noaaDesc': ['Geomagnetic Kp index by NOAA Space Weather Prediction Center.', 'ভূচৌম্বক Kp সূচক NOAA Space Weather Prediction Center থেকে।'],
    'plantnetDesc': ['Photo-based species identification suggestions by Pl@ntNet.', 'ছবি থেকে প্রজাতি শনাক্তের পরামর্শ Pl@ntNet থেকে।'],
    'osrmDesc': ['Walking routes by OSRM, using OpenStreetMap data.', 'হাঁটার পথ OSRM থেকে, OpenStreetMap ডেটা ব্যবহার করে।'],
    'privacyLimits': ['Privacy & limits', 'গোপনীয়তা ও সীমা'],
    'privacyBody': ['No ads, no analytics. Your profile is visible only to you (and the admin for review). Submitted plants, photos and contributor credit become public after admin approval. Limits: max 3 photos per observation (1 MB each after compression), submission rate limits to stop spam. Sample seed plants are labelled until replaced by field collection.', 'বিজ্ঞাপন নেই, অ্যানালিটিক্স নেই। আপনার প্রোফাইল শুধু আপনি (ও পর্যালোচনার জন্য অ্যাডমিন) দেখতে পান। জমা দেওয়া গাছ, ছবি ও অবদানকারীর কৃতিত্ব অ্যাডমিনের অনুমোদনের পর প্রকাশ্য হয়। সীমা: প্রতি পর্যবেক্ষণে সর্বোচ্চ ৩টি ছবি (কমপ্রেশনের পর প্রতিটি ১ MB), স্প্যাম ঠেকাতে জমার হার সীমিত। মাঠ থেকে সংগ্রহের মাধ্যমে বদলানো না হওয়া পর্যন্ত নমুনা গাছগুলো চিহ্নিত থাকবে।'],
    'licenseBody': ['PolyForm Noncommercial License 1.0.0. Required Notice: Copyright 2026 Md Tayhid Hasan. Commercial use requires prior written permission.', 'PolyForm Noncommercial License 1.0.0। Required Notice: Copyright 2026 Md Tayhid Hasan। বাণিজ্যিক ব্যবহারে আগে লিখিত অনুমতি লাগবে।'],
    'developerBio': ['Developer from Bangladesh, combining Botany and Computer Science & Technology. Creator of GPS Camera Pro. Building Campus Flora Explorer to document the plant diversity of Government Edward College, Pabna — and to turn the campus into a living botanical classroom.', 'বাংলাদেশের ডেভেলপার, উদ্ভিদবিজ্ঞান ও কম্পিউটার সায়েন্স অ্যান্ড টেকনোলজির সমন্বয়ে কাজ করেন। GPS Camera Pro-এর নির্মাতা। সরকারি এডওয়ার্ড কলেজ, পাবনার উদ্ভিদ বৈচিত্র্য নথিভুক্ত করতে এবং ক্যাম্পাসকে জীবন্ত উদ্ভিদবিজ্ঞানের শ্রেণিকক্ষে পরিণত করতে Campus Flora Explorer তৈরি করছেন।'],
    'Student': ['Student', 'শিক্ষার্থী'],
    'Faculty Member': ['Faculty Member', 'শিক্ষক'],
    'Administrative Officer': ['Administrative Officer', 'প্রশাসনিক কর্মকর্তা'],
    'Office Staff': ['Office Staff', 'অফিস কর্মী'],
    'Security Staff': ['Security Staff', 'নিরাপত্তা কর্মী'],
    'Alumni': ['Alumni', 'প্রাক্তন শিক্ষার্থী'],
    'Visitor': ['Visitor', 'দর্শনার্থী'],
    'Intermediate': ['Intermediate', 'উচ্চমাধ্যমিক'],
    'Honours': ['Honours', 'অনার্স'],
    'Degree': ['Degree', 'ডিগ্রি'],
    'Masters': ['Masters', 'মাস্টার্স'],
    'Male': ['Male', 'পুরুষ'],
    'Female': ['Female', 'নারী'],
    'Hijra (Third Gender)': ['Hijra (Third Gender)', 'হিজড়া (তৃতীয় লিঙ্গ)'],
    'Healthy': ['Healthy', 'সুস্থ'],
    'Damaged': ['Damaged', 'ক্ষতিগ্রস্ত'],
    'Diseased': ['Diseased', 'রোগাক্রান্ত'],
    'Dead': ['Dead', 'মৃত'],
    'Tree': ['Tree', 'গাছ'],
    'Shrub': ['Shrub', 'গুল্ম'],
    'Herb': ['Herb', 'ভেষজ'],
    'Climber': ['Climber', 'লতা'],
    'Grass': ['Grass', 'ঘাস'],
    'Suggest edit': ['Suggest edit', 'সংশোধনের পরামর্শ'],
    'Wrong location': ['Wrong location', 'ভুল অবস্থান'],
    'Wrong identification': ['Wrong identification', 'ভুল শনাক্তকরণ'],
    'Plant removed': ['Plant removed', 'গাছ সরানো হয়েছে'],
    'Plant damaged': ['Plant damaged', 'গাছ ক্ষতিগ্রস্ত'],
    'Other': ['Other', 'অন্যান্য'],
    'Administrative Building': ['Administrative Building', 'প্রশাসনিক ভবন'],
    'Bijoy 24 Hall': ['Bijoy 24 Hall', 'বিজয় ২৪ হল'],
    'Bijoy 24 Hall Playground': ['Bijoy 24 Hall Playground', 'বিজয় ২৪ হল খেলার মাঠ'],
    'BNCC Playground': ['BNCC Playground', 'বিএনসিসি খেলার মাঠ'],
    'Botanical Garden': ['Botanical Garden', 'উদ্ভিদ উদ্যান'],
    'Cafeteria': ['Cafeteria', 'ক্যাফেটেরিয়া'],
    'Central Library': ['Central Library', 'কেন্দ্রীয় গ্রন্থাগার'],
    'Degree Gate': ['Degree Gate', 'ডিগ্রি গেট'],
    'Department of Bangla': ['Department of Bangla', 'বাংলা বিভাগ'],
    'Department of Botany': ['Department of Botany', 'উদ্ভিদবিজ্ঞান বিভাগ'],
    'Department of Chemistry': ['Department of Chemistry', 'রসায়ন বিভাগ'],
    'Department of Economics': ['Department of Economics', 'অর্থনীতি বিভাগ'],
    'Department of Physics': ['Department of Physics', 'পদার্থবিজ্ঞান বিভাগ'],
    'Department of Zoology': ['Department of Zoology', 'প্রাণিবিজ্ঞান বিভাগ'],
    'Dormitory': ['Dormitory', 'ছাত্রাবাস'],
    'Gymnasium': ['Gymnasium', 'জিমনেসিয়াম'],
    'July 36 Hall': ['July 36 Hall', 'জুলাই ৩৬ হল'],
    'Kamal Uddin Hall': ['Kamal Uddin Hall', 'কামাল উদ্দিন হল'],
    'Kamal Uddin Math': ['Kamal Uddin Math', 'কামাল উদ্দিন মাঠ'],
    'Main Campus': ['Main Campus', 'মূল ক্যাম্পাস'],
    'Main Gate': ['Main Gate', 'প্রধান ফটক'],
    'Principal\'s Residence': ['Principal\'s Residence', 'অধ্যক্ষের বাসভবন'],
    'Shaheed Minar': ['Shaheed Minar', 'শহীদ মিনার'],
    'Others': ['Others', 'অন্যান্য'],
    'approved': ['Approved', 'অনুমোদিত'],
    'pending': ['Pending', 'অপেক্ষমাণ'],
    'contributionsShort': ['Contributions', 'অবদান'],
    'memberSince': ['Member since {date}', '{date} থেকে সদস্য'],
    'profileInfo': ['Profile information', 'প্রোফাইলের তথ্য'],
    'collegeLabel': ['College', 'কলেজ'],
    'emailLabel': ['Email', 'ইমেইল'],
    'registrationLabel': ['Registration number', 'রেজিস্ট্রেশন নম্বর'],
    'sessionLabel': ['Session', 'সেশন'],
    'residenceLabel': ['Hall / Residence', 'হল / বাসস্থান'],
    'phoneLabel': ['Phone', 'ফোন'],
    'bloodLabel': ['Blood group', 'রক্তের গ্রুপ'],
    'addressLabel': ['Address', 'ঠিকানা'],
    'dobLabel': ['Date of birth', 'জন্মতারিখ'],
    'bioLabel': ['Bio', 'নিজের সম্পর্কে'],
    'favouriteLabel': ['Favourite plant', 'প্রিয় গাছ'],
    'memberSinceLabel': ['Member since', 'সদস্য হয়েছেন'],
    'departmentOf': ['Department of {dept}', '{dept} বিভাগ'],
    'studentDeveloperBangladesh': ['Developer • Bangladesh', 'ডেভেলপার • বাংলাদেশ'],
    'developerBioShort': ['Developer from Bangladesh, combining Botany and Computer Science & Technology to document campus plant diversity and turn the campus into a living botanical classroom.', 'বাংলাদেশের ডেভেলপার — উদ্ভিদবিজ্ঞান ও কম্পিউটার সায়েন্স অ্যান্ড টেকনোলজির সমন্বয়ে ক্যাম্পাসের উদ্ভিদ বৈচিত্র্য নথিভুক্ত করে ক্যাম্পাসকে জীবন্ত উদ্ভিদবিজ্ঞানের শ্রেণিকক্ষে পরিণত করছেন।'],
    'explore': ['Explore', 'অন্বেষণ'],
    'preferences': ['Preferences', 'পছন্দসমূহ'],
    'appInfo': ['App', 'অ্যাপ'],
    'refreshSub': ['Sync the latest plants', 'সর্বশেষ গাছ সিঙ্ক করুন'],
    'nothingHereYet': ['Nothing here yet', 'এখানে এখনো কিছু নেই'],
    'speciesCount': ['{count} species', '{count}টি প্রজাতি'],
    'plantsCount': ['{count} mapped plants', '{count}টি ম্যাপ করা গাছ'],
    'nearestPlant': ['Navigate to nearest plant', 'নিকটতম গাছে পথ দেখান'],
    'viewProfile': ['View profile', 'প্রোফাইল দেখুন'],
    'Admin': ['Admin', 'অ্যাডমিন'],
    'mapType': ['Map type', 'মানচিত্রের ধরন'],
    'defaultMap': ['Default', 'সাধারণ'],
    'terrain': ['Terrain', 'ভূখণ্ড'],
    'labels': ['Labels', 'লেবেল'],
    'labelsDesc': ['Place and road names on satellite / terrain', 'স্যাটেলাইট / ভূখণ্ডে জায়গা ও রাস্তার নাম'],
    'mapCredits': ['© OpenStreetMap contributors · Imagery © Esri · Terrain © OpenTopoMap (CC-BY-SA) · Labels © CARTO', '© OpenStreetMap অবদানকারী · ছবি © Esri · ভূখণ্ড © OpenTopoMap (CC-BY-SA) · লেবেল © CARTO'],
    'yourLocation': ['Your location', 'আপনার অবস্থান'],
    'campusCentre': ['Campus centre', 'ক্যাম্পাসের কেন্দ্র'],
    'bestRoute': ['Best route', 'সেরা রুট'],
    'walkingRoute': ['Walking route', 'হাঁটার রুট'],
    'calculatingRoute': ['Calculating walking route…', 'হাঁটার রুট হিসাব করা হচ্ছে…'],
    'start': ['Start', 'শুরু করুন'],
    'stopNavigation': ['Stop', 'থামান'],
    'remaining': ['{distance} remaining · about {minutes} min', 'আর {distance} বাকি · প্রায় {minutes} মিনিট'],
    'arrivedTitle': ['You have arrived', 'আপনি পৌঁছে গেছেন'],
    'arrivedBody': ['You are within 5 m of {name}. Navigation finished.', 'আপনি {name}-এর ৫ মিটারের মধ্যে আছেন। নেভিগেশন শেষ হয়েছে।'],
    'finished': ['Finished', 'শেষ'],
    'taxonomy': ['Taxonomy', 'শ্রেণিবিন্যাস'],
    'taxonomySource': ['Classification from GBIF', 'GBIF থেকে শ্রেণিবিন্যাস'],
    'kingdom': ['Kingdom', 'জগৎ'],
    'phylum': ['Phylum', 'পর্ব'],
    'classRank': ['Class', 'শ্রেণি'],
    'orderRank': ['Order', 'বর্গ'],
    'genus': ['Genus', 'গণ'],
    'aboutPlant': ['About', 'পরিচিতি'],
    'usesSpecial': ['Uses & Special Features', 'ব্যবহার ও বিশেষ বৈশিষ্ট্য'],
    'specialFeatures': ['Special features', 'বিশেষ বৈশিষ্ট্য'],
    'sourceLinks': ['Source links', 'তথ্যসূত্রের লিংক'],
    'contributorPhoto': ['Contributor photo', 'অবদানকারীর ছবি'],
    'referencePhoto': ['iNaturalist reference', 'iNaturalist রেফারেন্স'],
    'noContributorPhoto': ['No contributor photo yet', 'এখনো অবদানকারীর ছবি নেই'],
    'noReferencePhoto': ['No reference photo found', 'রেফারেন্স ছবি পাওয়া যায়নি'],
    'origin': ['Origin', 'উৎপত্তি'],
    'done': ['Done', 'সম্পন্ন'],
    'cropPhoto': ['Crop photo (4:3)', 'ছবি ক্রপ করুন (4:3)'],
    'cropCancelled': ['Crop cancelled — photo not added', 'ক্রপ বাতিল — ছবি যোগ করা হয়নি'],
    'photoTooLarge': ['Photo is still over 1 MB and was not added', 'ছবিটি এখনো ১ MB-এর বেশি, যোগ করা হয়নি'],
    'rejectionReason': ['Rejection reason', 'বাতিলের কারণ'],
    'noReasonGiven': ['No reason was given by the admin.', 'অ্যাডমিন কোনো কারণ দেননি।'],
    'rejectedHiddenNote': ['Rejected items are shown for 30 days, then hidden.', 'বাতিল আইটেম ৩০ দিন দেখানো হয়, তারপর লুকানো হয়।'],
    'viewDetails': ['View details', 'বিস্তারিত দেখুন'],
    'moreApps': ['More Apps / Websites', 'আরও অ্যাপ / ওয়েবসাইট'],
    'moreAppsSub': ['All GitHub projects by Md Tayhid Hasan', 'Md Tayhid Hasan-এর সব GitHub প্রজেক্ট'],
    'distribution': ['Distribution', 'বিস্তার'],
    'distributionSub': ['Observation map · iNaturalist', 'পর্যবেক্ষণের মানচিত্র · iNaturalist'],
    'statistics': ['Statistics', 'পরিসংখ্যান'],
    'seasonality': ['Seasonality', 'ঋতুভিত্তিক'],
    'statsSource': ['Source: iNaturalist observations', 'সূত্র: iNaturalist পর্যবেক্ষণ'],
    'Alive': ['Alive', 'জীবিত'],
    'Cannot Be Determined': ['Cannot Be Determined', 'নির্ধারণ করা যায়নি'],
    'Organism': ['Organism', 'জীব'], 'Track': ['Track', 'পায়ের ছাপ'],
    'Bone': ['Bone', 'হাড়'], 'Scat': ['Scat', 'মল'],
    'Adult': ['Adult', 'প্রাপ্তবয়স্ক'], 'Juvenile': ['Juvenile', 'কিশোর'],
    'Female2': ['Female', 'স্ত্রী'], 'Male2': ['Male', 'পুরুষ'],
    'Flowers': ['Flowers', 'ফুল'], 'Fruits or Seeds': ['Fruits or Seeds', 'ফল বা বীজ'],
    'Flower Buds': ['Flower Buds', 'ফুলের কুঁড়ি'],
    'No Flowers or Fruits': ['No Flowers or Fruits', 'ফুল বা ফল নেই'],
    'Breaking Leaf Buds': ['Breaking Leaf Buds', 'পাতার কুঁড়ি ফুটছে'],
    'Green Leaves': ['Green Leaves', 'সবুজ পাতা'],
    'Colored Leaves': ['Colored Leaves', 'রঙিন পাতা'],
    'No Live Leaves': ['No Live Leaves', 'জীবিত পাতা নেই'],
    'username': ['Username', 'ব্যবহারকারীর নাম'],
    'usernameHint': ['Auto from your name — you can edit', 'নাম থেকে স্বয়ংক্রিয় — বদলাতে পারবেন'],
    'usernameMatch': ['Username: 3-30 letters, numbers, dot or underscore', 'ব্যবহারকারীর নাম: ৩-৩০ অক্ষর, সংখ্যা, ডট বা আন্ডারস্কোর'],
    'usernameAvailable': ['Username available', 'ব্যবহারকারীর নাম পাওয়া যাচ্ছে'],
    'usernameTaken': ['Username unavailable', 'ব্যবহারকারীর নাম পাওয়া যাচ্ছে না'],
    'photoRequired': ['Add at least one photo to submit', 'জমা দিতে অন্তত একটি ছবি যোগ করুন'],
    'privacyPolicy': ['Privacy Policy', 'গোপনীয়তা নীতি'],
    'copyCredit': ['Copy credit text', 'কৃতিত্বের লেখা কপি করুন'],
    'creditCopied': ['Credit text copied', 'কৃতিত্বের লেখা কপি হয়েছে'],
    'updateCheckUnavailable': ['Update check unavailable', 'আপডেট চেক করা যায়নি'],
    'registrationNo': ['Registration number (optional)', 'রেজিস্ট্রেশন নম্বর (ঐচ্ছিক)'],
    'session': ['Session (optional)', 'সেশন (ঐচ্ছিক)'],
    'sessionHint': ['e.g. 2022-23', 'যেমন ২০২২-২৩'],
    'residence': ['Hall / Residence (optional)', 'হল / বাসস্থান (ঐচ্ছিক)'],
    'phone': ['Phone (optional)', 'ফোন (ঐচ্ছিক)'],
    'bloodGroup': ['Blood group (optional)', 'রক্তের গ্রুপ (ঐচ্ছিক)'],
    'address': ['Address (optional)', 'ঠিকানা (ঐচ্ছিক)'],
    'addressHint': ['Write your address', 'আপনার ঠিকানা লিখুন'],
    'dateOfBirth': ['Date of birth (optional)', 'জন্মতারিখ (ঐচ্ছিক)'],
    'bio': ['Bio (optional)', 'নিজের সম্পর্কে (ঐচ্ছিক)'],
    'favouritePlant': ['Favourite plant (optional)', 'প্রিয় গাছ (ঐচ্ছিক)'],
    'optionalInfo': ['Optional information', 'ঐচ্ছিক তথ্য'],
    'requiredMark': ['* required', '* আবশ্যক'],
    'searchSpecies': ['Search species name', 'প্রজাতির নাম খুঁজুন'],
    'searchSpeciesHint': ['Type English / Bangla / scientific name…', 'ইংরেজি / বাংলা / বৈজ্ঞানিক নাম লিখুন…'],
    'photoSuggestions': ['Suggestions from your photo', 'আপনার ছবি থেকে পরামর্শ'],
    'identifying': ['Identifying from photo…', 'ছবি থেকে শনাক্ত করা হচ্ছে…'],
    'photoIdUnavailable': ['Photo identification is not available yet — search the name manually', 'ছবি থেকে শনাক্তকরণ এখনো চালু হয়নি — নাম লিখে খুঁজুন'],
    'selectedSpecies': ['Selected species', 'নির্বাচিত প্রজাতি'],
    'pickOnMap': ['Pick on map', 'মানচিত্রে বেছে নিন'],
    'tapMapPoint': ['Tap the plant location on the map', 'মানচিত্রে গাছের অবস্থানে চাপ দিন'],
    'useThisPoint': ['Use this point', 'এই বিন্দু ব্যবহার করুন'],
    'photoLocation': ['Location & time from photo', 'ছবি থেকে অবস্থান ও সময়'],
    'observedAt': ['Observed at (editable)', 'পর্যবেক্ষণের সময় (সম্পাদনাযোগ্য)'],
    'heightApprox': ['Approx. height', 'আনুমানিক উচ্চতা'],
    'heightSmall': ['Small (under 1 m)', 'ছোট (১ মিটারের কম)'],
    'heightMedium': ['Medium (1–5 m)', 'মাঝারি (১–৫ মিটার)'],
    'heightLarge': ['Large tree (over 5 m)', 'বড় গাছ (৫ মিটারের বেশি)'],
    'required': ['Required', 'আবশ্যক'],
    'updateApp': ['Update app', 'অ্যাপ আপডেট'],
    'backupNow': ['Backup now', 'এখন ব্যাকআপ'],
    'backupNowSub': ['Database backup to Google Drive', 'Google Drive-এ ডাটাবেস ব্যাকআপ'],
    'backupDone': ['Backup done', 'ব্যাকআপ হয়েছে'],
    'backupFailed': ['Backup failed', 'ব্যাকআপ হয়নি'],
    'backupRunning': ['Backing up…', 'ব্যাকআপ হচ্ছে…'],
    'backupHistory': ['Backup history', 'ব্যাকআপ ইতিহাস'],
    'noBackupHistory': ['No backups yet from this device.', 'এই ডিভাইস থেকে এখনো ব্যাকআপ হয়নি।'],
    'noUpdateAvailable': ['No update available', 'কোনো আপডেট নেই'],
    'youHaveLatest': ['You have the latest version', 'আপনার কাছে সর্বশেষ সংস্করণ আছে'],
    'appFeatures': ['Application features', 'অ্যাপের বৈশিষ্ট্য'],
    'checkAgain': ['Check again', 'আবার চেক করুন'],
    'emailOrUsername': ['Email or username', 'ইমেইল বা ব্যবহারকারীর নাম'],
    'usernameNotFound': ['Username not found', 'ব্যবহারকারীর নাম পাওয়া যায়নি'],
    'codeSentToAccountEmail': ['Code sent to your account email', 'আপনার অ্যাকাউন্টের ইমেইলে কোড পাঠানো হয়েছে'],
    'cropRatio': ['Crop ratio', 'ক্রপ অনুপাত'],
    'select': ['Select', 'নির্বাচন করুন'],
    'pleaseSelect': ['Please select all required options', 'অনুগ্রহ করে প্রয়োজনীয় সব অপশন নির্বাচন করুন'],
    'distributionExplain': ['Orange squares show where this species has been observed worldwide (iNaturalist observations). Darker = more observations.', 'কমলা বর্গগুলো দেখায় বিশ্বে কোথায় এই প্রজাতি দেখা গেছে (iNaturalist পর্যবেক্ষণ)। গাঢ় মানে বেশি পর্যবেক্ষণ।'],
    'statsExplain': ['Monthly iNaturalist observations of this species. Tap or drag on the chart to see a month\'s data.', 'এই প্রজাতির মাসিক iNaturalist পর্যবেক্ষণ। কোনো মাসের ডেটা দেখতে চার্টে ট্যাপ বা ড্র্যাগ করুন।'],
    'match': ['match', 'মিল'],
    'verifiable': ['Verifiable', 'যাচাইযোগ্য'],
    'researchGrade': ['Research Grade', 'গবেষণা মান'],
    'heading': ['Heading', 'দিক'],
    'notifications': ['Notifications', 'বিজ্ঞপ্তি'],
    'newPlantAdded': ['New plant added', 'নতুন গাছ যোগ হয়েছে'],
    'floweringSeasonStarted': ['Flowering season started', 'ফুল ফোটার মৌসুম শুরু হয়েছে'],
    'noNotifications': ['No notifications yet', 'এখনো কোনো বিজ্ঞপ্তি নেই'],
    'noNotificationsNote': ['New plants and flowering season starts will appear here.', 'নতুন গাছ ও ফুল ফোটার মৌসুম শুরুর খবর এখানে আসবে।'],
    'markAllSeen': ['Mark all seen', 'সব দেখা হয়েছে'],
    'allNotifications': ['All notifications', 'সব বিজ্ঞপ্তি'],
    'newPlantNotifications': ['New plant notifications', 'নতুন গাছের বিজ্ঞপ্তি'],
    'floweringNotifications': ['Flowering season notifications', 'ফুল ফোটার মৌসুমের বিজ্ঞপ্তি'],
    'newLabel': ['New', 'নতুন'],
    'justNow': ['Just now', 'এইমাত্র'],
    'minutesAgo': ['{n} min ago', '{n} মিনিট আগে'],
    'hoursAgo': ['{n} hr ago', '{n} ঘণ্টা আগে'],
    'daysAgo': ['{n} days ago', '{n} দিন আগে'],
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
/// Attention items the user has already viewed (persisted), so
/// the banner/badge clear after viewing. Keyed with reviewedAt
/// so a NEW admin decision on the same plant counts again.
final Set<String> seenAttentionIds = {};
Future<void> loadSeenAttention() async {
  final prefs = await SharedPreferences.getInstance();
  seenAttentionIds
    ..clear()
    ..addAll(prefs.getStringList('attention_seen_ids') ?? []);
}
Future<void> markAttentionSeen(String key) async {
  seenAttentionIds.add(key);
  final prefs = await SharedPreferences.getInstance();
  await prefs.setStringList(
      'attention_seen_ids', seenAttentionIds.toList().take(300).toList());
}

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
  AppData copyWithLang(int newLang) => AppData(
      lang: newLang, plants: plants, species: species,
      speciesOf: speciesOf, favorites: favorites, profile: profile,
      isSignedIn: isSignedIn, isAdmin: isAdmin, dataSource: dataSource,
      queuedCount: queuedCount, myPlants: myPlants, myReports: myReports,
      adminPlants: adminPlants, adminReports: adminReports, repo: repo,
      onLangChange: onLangChange, onToggleFavorite: onToggleFavorite,
      onRefresh: onRefresh, onAuthChanged: onAuthChanged,
      onResetCampus: onResetCampus);
  int get attentionCount =>
      myPlants
          .where((p) =>
              (p.isNeedAttention ||
                  (p.isRejected && !isRejectedExpired(p))) &&
              !seenAttentionIds.contains('plant_${p.id}_${p.reviewedAt}'))
          .length +
      myReports
          .where((r) =>
              (r.status == PlantStatus.needAttention ||
                  r.status == PlantStatus.rejected) &&
              !seenAttentionIds.contains('report_${r.id}'))
          .length;
}

void snack(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));
}

Future<void> openLink(BuildContext context, String url,
    {int lang = 0}) async {
  final uri = Uri.tryParse(url);
  if (uri == null) return;
  final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) snack(context, L(lang).t('couldNotOpenLink'));
}

/// Every pushed page uses this route: 420 ms fade + slide + slight
/// scale in, 320 ms out, so page changes never feel like a jump.
class _SmoothRoute<T> extends MaterialPageRoute<T> {
  _SmoothRoute({required super.builder, super.settings});
  @override
  Duration get transitionDuration => const Duration(milliseconds: 420);
  @override
  Duration get reverseTransitionDuration =>
      const Duration(milliseconds: 320);
}

/// Smooth fade + slide + scale for every pushed page.
class _FadeSlidePageTransitionsBuilder extends PageTransitionsBuilder {
  const _FadeSlidePageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0.06, 0.02),
          end: Offset.zero,
        ).animate(curved),
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.985, end: 1).animate(curved),
          child: child,
        ),
      ),
    );
  }
}

class FloraApp extends StatefulWidget {
  const FloraApp({super.key});
  @override
  State<FloraApp> createState() => _FloraAppState();
}

enum _UpdateState { checking, latest, available, unknown }

class _UpdateInfo {
  final String version;
  final String downloadUrl;
  final String notes;
  final int? sizeBytes;
  const _UpdateInfo(this.version, this.downloadUrl,
      {this.notes = '', this.sizeBytes});

  String? get sizeMb => sizeBytes == null
      ? null
      : (sizeBytes! / (1024 * 1024)).toStringAsFixed(1);
}

bool _isNewer(String candidate, String current) {
  List<int> parts(String v) => v.split(RegExp(r'[-+]')).first.split('.').map((e) => int.tryParse(e) ?? 0).toList();
  final a = parts(candidate), b = parts(current);
  for (var i = 0; i < 3; i++) { final av = i < a.length ? a[i] : 0, bv = i < b.length ? b[i] : 0; if (av != bv) return av > bv; }
  return false;
}
Future<({_UpdateState state, _UpdateInfo? info})> checkForAppUpdate() async {
  const unknown = (state: _UpdateState.unknown, info: null);
  // 1) Static version.json on GitHub Pages first: no API rate limit,
  // fast CDN. Cache-bust so a fresh release is seen immediately.
  try {
    final bust = DateTime.now().millisecondsSinceEpoch;
    final response = await http.get(
      Uri.parse('https://tayhidofficial.github.io/campus-flora-explorer/version.json?t=$bust'),
      headers: const {'Accept': 'application/json', 'User-Agent': 'CampusFloraExplorer', 'Cache-Control': 'no-cache'},
    ).timeout(const Duration(seconds: 12));
    if (response.statusCode == 200) {
      final json = jsonDecode(response.body);
      if (json is Map<String, dynamic>) {
        final version = ((json['version'] as String?) ?? '').trim().replaceFirst(RegExp(r'^[vV]'), '');
        final downloadUrl = ((json['download_url'] as String?) ?? '').trim();
        if (version.isNotEmpty && downloadUrl.isNotEmpty) {
          if (!_isNewer(version, kAppVersion)) {
            return (state: _UpdateState.latest, info: null);
          }
          final size = json['size_bytes'];
          return (
            state: _UpdateState.available,
            info: _UpdateInfo(version, downloadUrl,
                notes: ((json['notes'] as String?) ?? '').trim(),
                sizeBytes: size is int ? size : null)
          );
        }
      }
    }
  } catch (_) {}
  // 2) GitHub API fallback (rate-limited unauthenticated, hence second).
  for (var attempt = 0; attempt < 2; attempt++) {
    try {
      final response = await http.get(Uri.parse('https://api.github.com/repos/tayhidofficial/campus-flora-explorer/releases/latest'),
        headers: const {'Accept': 'application/vnd.github+json', 'User-Agent': 'CampusFloraExplorer'}).timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) continue;
      final json = jsonDecode(response.body);
      if (json is! Map<String, dynamic>) continue;
      final version = ((json['tag_name'] as String?) ?? '').trim().replaceFirst(RegExp(r'^[vV]'), '');
      if (version.isEmpty) continue;
      if (!_isNewer(version, kAppVersion)) return (state: _UpdateState.latest, info: null);
      String? downloadUrl; int? sizeBytes;
      final assets = json['assets'];
      if (assets is List) for (final asset in assets) {
        if (asset is! Map<String, dynamic>) continue;
        final name = asset['name'] as String? ?? '';
        if (name == 'CampusFloraExplorer.apk' || (downloadUrl == null && name.toLowerCase().endsWith('.apk'))) {
          downloadUrl = asset['browser_download_url'] as String?;
          if (asset['size'] is int) sizeBytes = asset['size'] as int;
          if (name == 'CampusFloraExplorer.apk') break;
        }
      }
      downloadUrl ??= json['html_url'] as String?;
      if (downloadUrl == null || downloadUrl.isEmpty) continue;
      return (state: _UpdateState.available, info: _UpdateInfo(version, downloadUrl, notes: (json['body'] as String? ?? '').trim(), sizeBytes: sizeBytes));
    } catch (_) {}
  }
  return unknown;
}

class _FloraAppState extends State<FloraApp> {
  final PlantRepository _repo = PlantRepository();
  final GlobalKey<NavigatorState> _navKey = GlobalKey<NavigatorState>();
  bool _loading = true;
  bool _splash = true;
  String _loadStatus = 'loadingCampus';
  _UpdateState _updateState = _UpdateState.checking;
  _UpdateInfo? _updateInfo;
  bool _campusSelected = false;
  int _returnTab = 0;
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
  dynamic _realtimeChannel;
  Timer? _realtimeDebounce;

  bool get _isAdmin => _repo.isAdminLoggedIn;
  bool get _isSignedIn => _repo.isSignedIn;

  List<Species> get _allSpecies => [
        ..._remoteSpecies,
        ..._queue.map((q) => q.species)
            .where((s) => !_remoteSpecies.any((r) => r.id == s.id)),
        ..._myPlants
            .map((p) => _remoteSpecies.where((s) => s.id == p.speciesId))
            .expand((e) => e),
      ];

  List<Plant> get _plants {
    final seen = <String>{};
    return [
      ..._remotePlants.where((p) => p.isApproved && !p.sample),
      ..._queue.map((q) => q.plant).where((p) => p.isApproved),
    ].where((p) => seen.add(p.id)).toList();
  }

  List<Species> get _species {
    final approvedIds = _plants.map((p) => p.speciesId).toSet();
    final seen = <String>{};
    return _allSpecies
        .where((s) => approvedIds.contains(s.id))
        .where((s) => seen.add(s.id))
        .toList();
  }

  Species speciesOf(Plant p) => _allSpecies.firstWhere(
        (s) => s.id == p.speciesId,
        orElse: () => Species(
          id: p.speciesId,
          englishName: L(_lang).t('unknownSpecies'),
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
    _subscribeRealtime();
    // Splash logo scale-up (item 10), then welcome preload page.
    Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _splash = false);
    });
  }

  @override
  void dispose() {
    _realtimeDebounce?.cancel();
    try {
      _repo.client.removeChannel(_realtimeChannel);
    } catch (_) {}
    super.dispose();
  }

  /// Live database updates: any plant/report change (new pending
  /// submission, approval, rejection) refreshes the app within
  /// seconds — admin approval panel never needs manual refresh.
  void _subscribeRealtime() {
    try {
      _realtimeChannel = _repo.client
          .channel('campus-flora-live')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'plants',
            callback: (_) => _realtimeRefresh(),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'reports',
            callback: (_) => _realtimeRefresh(),
          )
          .subscribe();
    } catch (_) {}
  }

  void _realtimeRefresh() {
    _realtimeDebounce?.cancel();
    _realtimeDebounce =
        Timer(const Duration(milliseconds: 800), () {
      if (mounted && !_loading) _refresh();
    });
  }

  Future<void> _load() async {
    final started = DateTime.now();
    // Update check runs in parallel with the welcome preload; any
    // failure (offline, rate limit, bad payload) is silent.
    final updateFuture = checkForAppUpdate();
    updateFuture.then((result) {
      if (mounted && _loading) {
        setState(() {
          _updateState = result.state;
          _updateInfo = result.info;
        });
      }
    });
    void stage(String text) {
      if (mounted) {
        setState(() => _loadStatus = text);
      }
    }

    stage('loadingSettings');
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
    stage('loadingPlantsEllipsis');
    try {
      await _refresh().timeout(const Duration(seconds: 8));
    } catch (_) {
      // Cache/sample fallback already in state.
    }
    stage('almostReady');
    final elapsed = DateTime.now().difference(started);
    const minimum = Duration(milliseconds: 2200);
    if (elapsed < minimum) {
      await Future<void>.delayed(minimum - elapsed);
    }
    // Popup after the welcome preload, before entering the app.
    // Cancel (or dismissing via Cancel) simply enters the app;
    // Update downloads the APK asset directly.
    _UpdateInfo? update;
    try {
      final result =
          await updateFuture.timeout(const Duration(seconds: 12));
      update = result.info;
      if (mounted) {
        setState(() {
          _updateState = result.state;
          _updateInfo = result.info;
        });
      }
    } catch (_) {
      // Timed out: hide the welcome update chip, enter the app.
      update = null;
      if (mounted) setState(() => _updateState = _UpdateState.unknown);
    }
    if (!mounted) return;
    if (update != null) {
      final navContext = _navKey.currentContext;
      if (navContext != null && navContext.mounted) {
        final l = L(_lang);
        final info = update;
        final notes = info.notes.trim();
        final goUpdate = await showDialog<bool>(
          context: navContext,
          barrierDismissible: false,
          builder: (dialogContext) => AlertDialog(
            title: Text(l.t('updateAvailable')),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l
                      .t('updateAvailableBody')
                      .replaceAll('{version}', info.version)),
                  if (info.sizeMb != null) ...[
                    const SizedBox(height: 8),
                    Text(l
                        .t('apkSize')
                        .replaceAll('{size}', info.sizeMb!)),
                  ],
                  if (notes.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(l.t('whatsNew'),
                        style: const TextStyle(
                            fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    Text(notes.length > 600
                        ? '${notes.substring(0, 600)}…'
                        : notes),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(l.t('cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(l.t('update')),
              ),
            ],
          ),
        );
        if (goUpdate == true) {
          final uri = Uri.tryParse(info.downloadUrl);
          if (uri != null) {
            try {
              await launchUrl(uri, mode: LaunchMode.externalApplication);
            } catch (_) {}
          }
        }
      }
    }
    if (!mounted) return;
    setState(() => _loading = false);
  }

  /// Latest GitHub release vs [kAppVersion]. State is [latest]
  /// when up to date, [available] with info when a newer release
  /// exists, and [unknown] on any failure (offline, rate limit,
  /// bad payload) so the welcome chip can hide instead of lying.
  Future<({_UpdateState state, _UpdateInfo? info})>
      _checkForUpdate() async {
    const unknown = (state: _UpdateState.unknown, info: null);
    try {
      final response = await http.get(
        Uri.parse(
            'https://api.github.com/repos/tayhidofficial/campus-flora-explorer/releases/latest'),
        headers: const {'Accept': 'application/vnd.github+json', 'User-Agent': 'CampusFloraExplorer'},
      ).timeout(const Duration(seconds: 6));
      if (response.statusCode != 200) return unknown;
      final json = jsonDecode(response.body);
      if (json is! Map<String, dynamic>) return unknown;
      final tag = (json['tag_name'] as String? ?? '').trim();
      final version = tag.replaceFirst(RegExp(r'^[vV]'), '');
      if (version.isEmpty) return unknown;
      if (!_isNewerVersion(version, kAppVersion)) {
        return (state: _UpdateState.latest, info: null);
      }
      String? downloadUrl;
      int? sizeBytes;
      final assets = json['assets'];
      if (assets is List) {
        Map<String, dynamic>? apk;
        for (final asset in assets) {
          if (asset is! Map<String, dynamic>) continue;
          final name = asset['name'] as String? ?? '';
          if (name == 'CampusFloraExplorer.apk') {
            apk = asset;
            break;
          }
          if (apk == null && name.toLowerCase().endsWith('.apk')) {
            apk = asset;
          }
        }
        if (apk != null) {
          downloadUrl = apk['browser_download_url'] as String?;
          final size = apk['size'];
          if (size is int) sizeBytes = size;
        }
      }
      downloadUrl ??= json['html_url'] as String?;
      if (downloadUrl == null || downloadUrl.isEmpty) return unknown;
      return (
        state: _UpdateState.available,
        info: _UpdateInfo(
          version,
          downloadUrl,
          notes: (json['body'] as String? ?? '').trim(),
          sizeBytes: sizeBytes,
        ),
      );
    } catch (_) {
      return unknown;
    }
  }

  bool _isNewerVersion(String candidate, String current) {
    List<int> parts(String v) => v
        .split(RegExp(r'[-+]'))
        .first
        .split('.')
        .map((e) => int.tryParse(e) ?? 0)
        .toList();
    final a = parts(candidate);
    final b = parts(current);
    for (var i = 0; i < 3; i++) {
      final av = i < a.length ? a[i] : 0;
      final bv = i < b.length ? b[i] : 0;
      if (av != bv) return av > bv;
    }
    return false;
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
          // From Settings (More tab): after choosing, return to
          // the Settings/More tab, not Home (fix list 7 item 15).
          setState(() { _campusSelected = false; _returnTab = 3; });
          _save();
        },
      );

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navKey,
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
        pageTransitionsTheme: const PageTransitionsTheme(
          builders: {
            TargetPlatform.android: _FadeSlidePageTransitionsBuilder(),
            TargetPlatform.iOS: _FadeSlidePageTransitionsBuilder(),
            TargetPlatform.linux: _FadeSlidePageTransitionsBuilder(),
            TargetPlatform.macOS: _FadeSlidePageTransitionsBuilder(),
            TargetPlatform.windows: _FadeSlidePageTransitionsBuilder(),
          },
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: kGreen800,
          foregroundColor: Colors.white,
        ),
      ),
      home: AnimatedSwitcher(
        duration: const Duration(milliseconds: 350),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.02),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        ),
        child: _splash
            ? const KeyedSubtree(
                key: ValueKey('splash'), child: SplashPage())
            : _loading
            ? KeyedSubtree(
                key: const ValueKey('welcome'),
                child: WelcomePage(
                  status: _loadStatus,
                  lang: _lang,
                  updateState: _updateState,
                  updateVersion: _updateInfo?.version,
                ),
              )
            : !_campusSelected
                ? KeyedSubtree(
                    key: const ValueKey('campus'),
                    child: SelectCampusPage(
                      lang: _lang,
                      onSelect: () {
                        setState(() => _campusSelected = true);
                        _save();
                      },
                    ),
                  )
                : (!_isSignedIn && !_authSkipped)
                    ? KeyedSubtree(
                        key: const ValueKey('auth'),
                        child: AuthPage(
                          data: _data,
                          onSkip: () {
                            setState(() => _authSkipped = true);
                            _save();
                          },
                          onDone: () {
                            setState(() {});
                            _refresh();
                          },
                        ),
                      )
                    : KeyedSubtree(
                        key: const ValueKey('main'),
                        child: MainShell(data: _data, initialTab: _returnTab),
                      ),
      ),
    );
  }
}


/// First screen (fix list 9 item 10): supplied logo LARGE, smooth
/// scale-up, deep-green background — no white box, no rough edge.
class SplashPage extends StatefulWidget {
  const SplashPage({super.key});
  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1300))
    ..forward();
  @override
  void dispose() { _c.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final scale = Tween<double>(begin: 0.72, end: 1.0).animate(
        CurvedAnimation(parent: _c, curve: Curves.easeOutCubic));
    final fade = CurvedAnimation(parent: _c, curve: Curves.easeOut);
    return Scaffold(
      backgroundColor: const Color(0xFF04150D),
      body: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, -0.15), radius: 1.1,
            colors: [Color(0xFF14532D), Color(0xFF04150D)],
          ),
        ),
        child: Center(
          child: FadeTransition(
            opacity: fade,
            child: ScaleTransition(
              scale: scale,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Image.asset('assets/icon/app_icon_1024.png',
                    width: 300, height: 300, fit: BoxFit.contain,
                    filterQuality: FilterQuality.high),
                const Text.rich(TextSpan(children: [
                  TextSpan(text: 'CAMPUS ',
                      style: TextStyle(color: Color(0xFFFBBF24))),
                  TextSpan(text: 'FLORA',
                      style: TextStyle(color: Color(0xFF4ADE80))),
                ]), style: TextStyle(
                    fontSize: 30, fontWeight: FontWeight.w800,
                    letterSpacing: 1.5)),
                const SizedBox(height: 6),
                const Text('EXPLORE YOUR CAMPUS',
                    style: TextStyle(color: Colors.white70,
                        fontSize: 11, letterSpacing: 4)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Welcome page v25 shown on every app start while settings, cache,
/// live plants and the profile/session preload behind it.
class WelcomePage extends StatelessWidget {
  const WelcomePage({
    super.key,
    required this.status,
    required this.lang,
    this.updateState = _UpdateState.checking,
    this.updateVersion,
  });

  /// L key for the current load stage.
  final String status;
  final int lang;
  final _UpdateState updateState;
  final String? updateVersion;

  static const _lime = Color(0xFFB6FF7A);
  static const _shadow = [
    Shadow(color: Color(0xCC000000), blurRadius: 10, offset: Offset(0, 2)),
    Shadow(color: Color(0x66000000), blurRadius: 22, offset: Offset(0, 4)),
  ];

  double get _progress {
    if (status == 'almostReady') return 0.92;
    if (status == 'loadingPlantsEllipsis') return 0.67;
    if (status == 'loadingSettings') return 0.33;
    return 0.15;
  }

  Widget _glass({required Widget child, double radius = 28}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 5, sigmaY: 5),
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF0A3C23).withValues(alpha: 0.28),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(
                color: Colors.white.withValues(alpha: 0.45), width: 1.5),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.white.withValues(alpha: 0.16),
                Colors.white.withValues(alpha: 0.04),
              ],
            ),
          ),
          child: child,
        ),
      ),
    );
  }

  Widget _chip(String text, {bool spinning = true, IconData? icon}) {
    return _glass(
      radius: 999,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (spinning)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                    color: Color(0xFFA7F3D0), strokeWidth: 2.2),
              )
            else
              Icon(icon ?? Icons.check_circle,
                  color: const Color(0xFFA7F3D0), size: 18),
            const SizedBox(width: 9),
            Text(text,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    shadows: _shadow)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = L(lang);
    final pct = (_progress * 100).round();
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          Container(color: const Color(0xFF06301B)),
          Opacity(
            opacity: 0.70,
            child: Image.asset('assets/images/welcome_bg.webp',
                fit: BoxFit.cover),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 8),
              child: Column(
                children: [
                  const Spacer(flex: 1),
                  Image.asset(
                    'assets/icon/app_icon_1024.png',
                    width: 132,
                    height: 132,
                    fit: BoxFit.contain,
                  ),
                  const SizedBox(height: 14),
                  RichText(
                    textAlign: TextAlign.center,
                    text: const TextSpan(
                      style: TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w900,
                        height: 1.1,
                        shadows: _shadow,
                      ),
                      children: [
                        TextSpan(
                            text: 'Campus ',
                            style: TextStyle(color: Colors.white)),
                        TextSpan(
                            text: 'Flora ', style: TextStyle(color: _lime)),
                        TextSpan(
                            text: 'Explorer',
                            style: TextStyle(color: Colors.white)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  _glass(
                    radius: 999,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 22, vertical: 8),
                      child: Text(
                        l
                            .t('version')
                            .replaceAll('{version}', kAppVersion),
                        style: const TextStyle(
                            color: _lime,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            shadows: _shadow),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  RichText(
                    textAlign: TextAlign.center,
                    text: TextSpan(
                      style: const TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                        shadows: _shadow,
                      ),
                      children: [
                        TextSpan(
                            text: l.t('freeSource'),
                            style: const TextStyle(color: Colors.white)),
                        TextSpan(
                            text: l.t('noAds'),
                            style: const TextStyle(color: _lime)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l.t('welcomeTagline'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        shadows: _shadow),
                  ),
                  const Spacer(flex: 1),
                  _glass(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const SizedBox(
                                width: 26,
                                height: 26,
                                child: CircularProgressIndicator(
                                    color: Color(0xFF67E8F9),
                                    strokeWidth: 3),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      l.t('applicationStatus'),
                                      style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 19.5,
                                          fontWeight: FontWeight.w900,
                                          shadows: _shadow),
                                    ),
                                    Text(
                                      l
                                          .t('versionColon')
                                          .replaceAll(
                                              '{version}', kAppVersion),
                                      style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          shadows: _shadow),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          AnimatedSwitcher(
                            duration:
                                const Duration(milliseconds: 300),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            transitionBuilder: (child, animation) =>
                                FadeTransition(
                                    opacity: animation, child: child),
                            child: switch (updateState) {
                              _UpdateState.checking => KeyedSubtree(
                                  key: const ValueKey('checking'),
                                  child: _chip(l.t('checkingUpdates')),
                                ),
                              _UpdateState.latest => KeyedSubtree(
                                  key: const ValueKey('latest'),
                                  child: _chip(l.t('latestVersion'),
                                      spinning: false),
                                ),
                              _UpdateState.available => KeyedSubtree(
                                  key: const ValueKey('available'),
                                  child: _chip(
                                    l.t('updateAvailableVersion')
                                        .replaceAll('{version}',
                                            updateVersion ?? ''),
                                    spinning: false,
                                    icon: Icons.system_update,
                                  ),
                                ),
                              _UpdateState.unknown => KeyedSubtree(
                                  key: const ValueKey('unknown'),
                                  child: _chip(l.t('updateCheckUnavailable'),
                                      spinning: false,
                                      icon: Icons.cloud_off_outlined),
                                ),
                            },
                          ),
                          const SizedBox(height: 10),
                          _chip(l.t(status) == l.t('loadingCampus')
                              ? l.t('loadingPlants')
                              : l.t(status)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween<double>(begin: 0, end: _progress),
                      duration: const Duration(milliseconds: 450),
                      curve: Curves.easeOutCubic,
                      builder: (context, value, _) =>
                          LinearProgressIndicator(
                        value: value,
                        minHeight: 5,
                        backgroundColor:
                            Colors.white.withValues(alpha: 0.35),
                        valueColor:
                            const AlwaysStoppedAnimation<Color>(_lime),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    l.t('loadingPct').replaceAll('{pct}', '$pct'),
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        shadows: _shadow),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    l.t('developedBy'),
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        shadows: _shadow),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Image.asset(
                        'assets/logos/developer.png',
                        width: 48,
                        height: 48,
                        fit: BoxFit.contain,
                      ),
                      const SizedBox(width: 12),
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Md Tayhid Hasan',
                            style: TextStyle(
                                color: Colors.white,
                                fontSize: 17.5,
                                fontWeight: FontWeight.w900,
                                shadows: _shadow),
                          ),
                          Text(
                            '@tayhidofficial',
                            style: TextStyle(
                                color: _lime,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                shadows: _shadow),
                          ),
                        ],
                      ),
                    ],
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

class SelectCampusPage extends StatelessWidget {
  final VoidCallback onSelect;
  final int lang;
  const SelectCampusPage(
      {super.key, required this.onSelect, this.lang = 0});

  @override
  Widget build(BuildContext context) {
    final l = L(lang);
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
                Text(l.t('selectCampusTagline'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: Colors.white70, fontSize: 15)),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l.t('selectYourCampus'),
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(l.t('selectCampusNote'),
                      style: const TextStyle(color: Colors.black54)),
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
                      title: Text(l.t('govtEdwardCollege'),
                          style: const TextStyle(
                              fontWeight: FontWeight.bold)),
                      subtitle: Text(
                          '${l.t('pabnaBangladesh')} · ${L(lang == 1 ? 0 : 1).t('govtEdwardCollege')}'),
                      trailing: const CircleAvatar(
                        radius: 13,
                        backgroundColor: kGreen700,
                        child: Icon(Icons.check, size: 16, color: Colors.white),
                      ),
                      onTap: onSelect,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Center(
                    child: Text(l.t('moreCampusesLater'),
                        style: const TextStyle(
                            color: Colors.black45, fontSize: 13)),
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
                      child: Text(l.t('continue'),
                          style: const TextStyle(fontSize: 16)),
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
String? validateSignupEmail(String email, String fullName,
    {int lang = 0}) {
  final l = L(lang);
  final e = email.trim().toLowerCase();
  final parts = e.split('@');
  if (parts.length != 2 || parts[0].isEmpty || !parts[1].contains('.')) {
    return l.t('validEmail');
  }
  final domain = parts[1];
  const temp = [
    'tempmail', 'temp-mail', 'mailinator', '10minutemail', 'guerrillamail',
    'yopmail', 'throwaway', 'fakeinbox', 'sharklasers', 'getnada'
  ];
  if (temp.any(domain.contains)) return l.t('tempEmailNotAllowed');
  final allowed = domain == 'gmail.com' ||
      domain == 'yahoo.com' ||
      domain.startsWith('yahoo.') ||
      domain.endsWith('.edu') ||
      domain.endsWith('.bd');
  if (!allowed) {
    return l.t('allowedEmailDomains');
  }
  final local = parts[0].replaceAll(RegExp(r'[^a-z]'), '');
  final nameParts = fullName
      .toLowerCase()
      .split(RegExp(r'[^a-z]+'))
      .where((p) => p.length >= 3)
      .toList();
  if (nameParts.isNotEmpty && !nameParts.any(local.contains)) {
    return l.t('emailContainsName');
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
  final int lang;
  final List<Species> species;
  const ProfileForm({
    super.key,
    this.initial,
    this.email = '',
    this.emailLocked = false,
    this.lang = 0,
    this.species = const [],
  });
  @override
  State<ProfileForm> createState() => ProfileFormState();
}

class ProfileFormState extends State<ProfileForm> {
  late final TextEditingController college;
  late final TextEditingController fullName;
  late final TextEditingController department;
  late final TextEditingController email;
  late final TextEditingController username;
  late final TextEditingController registrationNo;
  late final TextEditingController session;
  late final TextEditingController phone;
  late final TextEditingController address;
  late final TextEditingController dateOfBirth;
  late final TextEditingController bio;
  String residence = '';
  String bloodGroup = '';
  String favouritePlant = '';
  bool _usernameEdited = false;
  bool? _usernameAvailable;
  Timer? _usernameTimer;
  final _favSearch = TextEditingController();
  final ValueNotifier<bool> _favLoading = ValueNotifier<bool>(false);
  int _favQueryToken = 0;
  String role = '';
  String studentLevel = '';
  String gender = '';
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
    username = TextEditingController(text: i?.username ?? '');
    registrationNo = TextEditingController(text: i?.registrationNo ?? '');
    session = TextEditingController(text: i?.session ?? '');
    phone = TextEditingController(text: i?.phone ?? '');
    address = TextEditingController(text: i?.address ?? '');
    dateOfBirth = TextEditingController(
        text: () {
      final raw = i?.dateOfBirth ?? '';
      final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(raw);
      return m == null ? raw : '${m.group(3)}-${m.group(2)}-${m.group(1)}';
    }());
    bio = TextEditingController(text: i?.bio ?? '');
    residence = i?.residence ?? '';
    bloodGroup = i?.bloodGroup ?? '';
    favouritePlant = i?.favouritePlant ?? '';
    _usernameEdited = (i?.username ?? '').isNotEmpty;
    email.addListener(_autoUsername);
    _autoUsername();
    _favSearch.text = favouritePlant;
    if (i != null) {
      role = i.role;
      studentLevel = i.studentLevel;
      gender = i.gender;
      avatar = i.avatar;
    }
  }

  @override
  void dispose() {
    college.dispose();
    fullName.dispose();
    department.dispose();
    email.dispose();
    _usernameTimer?.cancel();
    _favSearch.dispose();
    _favLoading.dispose();
    for (final c in [username, registrationNo, session, phone, address, dateOfBirth, bio]) {
      c.dispose();
    }
    super.dispose();
  }

  void _autoUsername() {
    if (_usernameEdited) return;
    // Fix list 7 item 17: username = email part before '@',
    // sanitised to the allowed username characters.
    final raw = email.text.trim().toLowerCase().split('@').first;
    final prefix = raw.replaceAll(RegExp(r'[^a-z0-9._]'), '');
    if (prefix.length < 3) return;
    if (username.text == prefix) return;
    username.text = prefix;
    _checkUsername();
  }
  void _checkUsername() {
    _usernameTimer?.cancel();
    final name = username.text.trim().toLowerCase();
    if (name.length < 3) { if (mounted) setState(() => _usernameAvailable = null); return; }
    _usernameTimer = Timer(const Duration(milliseconds: 500), () async {
      final ok = await PlantRepository().usernameAvailable(name);
      if (!mounted || username.text.trim().toLowerCase() != name) return;
      if (ok == false && !_usernameEdited) {
        // Same prefix on another domain: keep the prefix, add the
        // smallest free numeric suffix so signup is not blocked.
        for (var i = 2; i <= 99; i++) {
          final candidate = '$name$i';
          if (await PlantRepository().usernameAvailable(candidate) == true) {
            if (mounted && !_usernameEdited) {
              username.text = candidate;
              setState(() => _usernameAvailable = true);
            }
            return;
          }
        }
      }
      if (mounted) setState(() => _usernameAvailable = ok);
    });
  }

  String? validate({required bool checkEmail}) {
    final l = L(widget.lang);
    if (college.text.trim().length < 3) return l.t('enterCollege');
    if (fullName.text.trim().length < 3) return l.t('enterFullName');
    if (role.isEmpty || gender.isEmpty || (role == 'Student' && studentLevel.isEmpty)) return l.t('pleaseSelect');
    if (departmentRequired(role) && department.text.trim().length < 2) {
      return l.t('enterDepartment');
    }
    final dobText = dateOfBirth.text.trim();
    if (dobText.isNotEmpty) {
      final m = RegExp(r'^(\d{2})-(\d{2})-(\d{4})$').firstMatch(dobText);
      DateTime? dob;
      if (m != null) {
        dob = DateTime(int.parse(m.group(3)!), int.parse(m.group(2)!),
            int.parse(m.group(1)!));
        // Reject overflow dates like 31-02-2010.
        if (dob.day != int.parse(m.group(1)!) ||
            dob.month != int.parse(m.group(2)!)) {
          dob = null;
        }
      }
      final now = DateTime.now();
      final minDob = DateTime(now.year - 12, now.month, now.day);
      if (dob == null || dob.isAfter(minDob)) return l.t('dobTooYoung');
    }
    _autoUsername();
    final uname = username.text.trim().toLowerCase();
    if (!RegExp(r'^[a-z0-9._]{3,30}$').hasMatch(uname)) return l.t('usernameMatch');
    if (_usernameAvailable == false) return l.t('usernameTaken');
    if (checkEmail) {
      return validateSignupEmail(email.text, fullName.text,
          lang: widget.lang);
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
        username: username.text.trim().toLowerCase(),
        registrationNo: registrationNo.text.trim(),
        session: session.text.trim(),
        residence: residence,
        phone: phone.text.trim(),
        bloodGroup: bloodGroup,
        address: address.text.trim(),
        dateOfBirth: dateOfBirth.text.trim(),
        bio: bio.text.trim(),
        favouritePlant: favouritePlant,
      );

  InputDecoration _dec(String label, {String? hint, Widget? suffix}) => InputDecoration(
        label: requiredLabel(label),
        hintText: hint,
        suffixIcon: suffix,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      );

  @override
  Widget build(BuildContext context) {
    final l = L(widget.lang);
    final avatars = avatarsForRole(role);
    if (!avatars.contains(avatar)) avatar = avatars.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
            controller: college,
            decoration: _dec('${l.t('collegeName')} *',
                hint: l.t('govtEdwardCollege'))),
        const SizedBox(height: 12),
        TextField(
            controller: fullName,
            decoration: _dec('${l.t('fullName')} *', hint: l.t('fullNameHint'))),
        const SizedBox(height: 12),
        TextField(
          controller: username,
          onChanged: (_) { _usernameEdited = true; _checkUsername(); },
          decoration: _dec('${l.t('username')} *', hint: l.t('usernameHint'),
              suffix: _usernameAvailable == null ? null : Icon(_usernameAvailable! ? Icons.check_circle : Icons.cancel, color: _usernameAvailable! ? Colors.green : Colors.red)),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: department,
          decoration: _dec('${l.t('department')} *', hint: l.t('departmentHint')),
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                value: role,
                decoration: _dec('${l.t('role')} *'),
                items: ['', ...kRoles]
                    .map((r) =>
                        DropdownMenuItem(value: r, child: Text(r.isEmpty ? l.t('select') : l.t(r))))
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
                  decoration: _dec('${l.t('level')} *'),
                  items: ['', ...kStudentLevels]
                      .map((r) => DropdownMenuItem(
                          value: r, child: Text(r.isEmpty ? l.t('select') : l.t(r))))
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
          decoration: _dec('${l.t('gender')} *'),
          items: ['', ...kGenders]
              .map((r) =>
                  DropdownMenuItem(value: r, child: Text(r.isEmpty ? l.t('select') : l.t(r))))
              .toList(),
          onChanged: (v) => setState(() => gender = v ?? gender),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: email,
          enabled: !widget.emailLocked,
          keyboardType: TextInputType.emailAddress,
          decoration: _dec('${l.t('email')} *',
              hint: 'Gmail / Yahoo / .edu / .bd'),
        ),
        const SizedBox(height: 20),
        Text(l.t('optionalInfo'),
            style: const TextStyle(
                fontSize: 16, fontWeight: FontWeight.bold, color: kGreen800)),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
              child: TextField(
                  controller: registrationNo,
                  decoration: _dec(l.t('registrationNo')))),
          const SizedBox(width: 10),
          Expanded(
              child: TextField(
                  controller: session,
                  decoration:
                      _dec(l.t('session'), hint: l.t('sessionHint')))),
        ]),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          value: residence,
          decoration: _dec(l.t('residence')),
          items: const [
            '', 'Bijoy 24 Hall', 'July 36 Hall', 'Kamal Uddin Hall',
            'Dormitory', 'Mess', 'Home', 'Other'
          ]
              .map((r) => DropdownMenuItem(
                  value: r,
                  child: Text(r.isEmpty ? l.t('select') : r == 'Mess'
                      ? (widget.lang == 1 ? 'মেস' : 'Mess')
                      : r == 'Home'
                          ? (widget.lang == 1 ? 'বাসা' : 'Home')
                          : l.t(r))))
              .toList(),
          onChanged: (v) => setState(() => residence = v ?? ''),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
              child: TextField(
                  controller: phone,
                  keyboardType: TextInputType.phone,
                  decoration: _dec(l.t('phone')))),
          const SizedBox(width: 10),
          Expanded(
            child: DropdownButtonFormField<String>(
              value: bloodGroup,
              decoration: _dec(l.t('bloodGroup')),
              items: const ['', 'A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-']
                  .map((r) => DropdownMenuItem(value: r, child: Text(r.isEmpty ? l.t('select') : r)))
                  .toList(),
              onChanged: (v) => setState(() => bloodGroup = v ?? ''),
            ),
          ),
        ]),
        const SizedBox(height: 12),
        TextField(
            controller: address,
            maxLines: 2,
            decoration: _dec(l.t('address'), hint: l.t('addressHint'))),
        const SizedBox(height: 12),
        TextField(
            controller: dateOfBirth,
            readOnly: true,
            onTap: () async {
              final now = DateTime.now();
              final maxDob = DateTime(now.year - 12, now.month, now.day);
              var initial = DateTime(now.year - 18, now.month, now.day);
              final m = RegExp(r'^(\d{2})-(\d{2})-(\d{4})$')
                  .firstMatch(dateOfBirth.text.trim());
              if (m != null) {
                initial = DateTime(int.parse(m.group(3)!),
                    int.parse(m.group(2)!), int.parse(m.group(1)!));
                if (initial.isAfter(maxDob)) initial = maxDob;
              }
              final picked = await showDatePicker(
                context: context,
                initialDate: initial,
                firstDate: DateTime(1900),
                lastDate: maxDob,
                helpText: l.t('dateOfBirth'),
              );
              if (picked != null && mounted) {
                setState(() => dateOfBirth.text =
                    '${picked.day.toString().padLeft(2, '0')}-'
                    '${picked.month.toString().padLeft(2, '0')}-'
                    '${picked.year}');
              }
            },
            decoration: _dec(l.t('dateOfBirth'),
                hint: 'DD-MM-YYYY',
                suffix: const Icon(Icons.calendar_month_outlined))),
        const SizedBox(height: 12),
        TextField(
            controller: bio, maxLines: 2, decoration: _dec(l.t('bio'))),
        const SizedBox(height: 12),
        Autocomplete<String>(
          initialValue: TextEditingValue(text: favouritePlant),
          // Item 7: realtime suggestions — campus species instantly,
          // then GBIF species search (typing "Artocarp" suggests
          // Artocarpus heterophyllus etc. even if not on campus).
          optionsBuilder: (v) async {
            final q = v.text.trim().toLowerCase();
            if (q.isEmpty) return const Iterable<String>.empty();
            // v1.9 item 1: only prefix matches (a name, or any word in
            // a name, starting with the typed text) — typing "h" must
            // never suggest a plant that merely contains "h" somewhere.
            // Campus species first, then GBIF; alphabetical within each.
            bool prefixMatch(String name) => name
                .toLowerCase()
                .split(RegExp(r'[\s\-]+'))
                .any((word) => word.startsWith(q));
            // Name-start prefix matches rank before word-prefix
            // matches; alphabetical within each rank.
            int rank(String name) =>
                name.toLowerCase().startsWith(q) ? 0 : 1;
            int byName(String a, String b) {
              final r = rank(a).compareTo(rank(b));
              return r != 0 ? r : a.toLowerCase().compareTo(b.toLowerCase());
            }
            final local = widget.species
                .where((sp) =>
                    prefixMatch(sp.scientificName) ||
                    prefixMatch(sp.englishName) ||
                    prefixMatch(sp.banglaName))
                .map((sp) => sp.scientificName)
                .toSet()
                .toList()
              ..sort(byName);
            if (q.length < 2) return local.take(10);
            // Debounce: only the latest keystroke hits GBIF;
            // superseded queries return local results only.
            final token = ++_favQueryToken;
            _favLoading.value = true;
            await Future<void>.delayed(const Duration(milliseconds: 250));
            if (token != _favQueryToken) return local.take(10);
            try {
              final remote =
                  await PlantInfoService().gbifSuggest(v.text.trim());
              final seen = local.map((e) => e.toLowerCase()).toSet();
              final extra = <String>[];
              for (final r in remote) {
                if (prefixMatch(r.scientificName) &&
                    seen.add(r.scientificName.toLowerCase())) {
                  extra.add(r.scientificName);
                }
              }
              extra.sort(byName);
              local.addAll(extra);
            } catch (_) {
              // Empty/failed remote result: local suggestions stay,
              // next keystroke retries (failures are not cached).
            } finally {
              if (token == _favQueryToken) _favLoading.value = false;
            }
            return local.take(15);
          },
          onSelected: (v) => setState(() => favouritePlant = v),
          optionsViewBuilder: (context, onSelected, options) => Align(
            alignment: Alignment.topLeft,
            child: Material(
              elevation: 4,
              borderRadius: BorderRadius.circular(12),
              child: ConstrainedBox(
                constraints:
                    const BoxConstraints(maxWidth: 340, maxHeight: 320),
                child: ValueListenableBuilder<bool>(
                  valueListenable: _favLoading,
                  builder: (context, loading, _) => ListView(
                    padding: EdgeInsets.zero,
                    shrinkWrap: true,
                    children: [
                      if (loading)
                        ListTile(
                          dense: true,
                          leading: const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2)),
                          title: Text(l.t('searchingPlants')),
                        ),
                      if (!loading && options.isEmpty)
                        ListTile(
                          dense: true,
                          title: Text(l.t('noPlantSuggestions')),
                        ),
                      for (final option in options)
                        ListTile(
                          dense: true,
                          title: Text(option),
                          onTap: () => onSelected(option),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          fieldViewBuilder: (context, controller, focus, _) => TextField(
              controller: controller,
              focusNode: focus,
              decoration: _dec(l.t('favouritePlant'),
                  hint: l.t('searchHint'),
                  suffix: ValueListenableBuilder<bool>(
                    valueListenable: _favLoading,
                    builder: (context, loading, _) => loading
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2)))
                        : const Icon(Icons.search),
                  )),
              onChanged: (v) => favouritePlant = v.trim()),
        ),
        const SizedBox(height: 16),
        Text(l.t('chooseAvatar'),
            style: const TextStyle(fontWeight: FontWeight.bold)),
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

/// Multicolour Google "G" drawn with paths (no asset needed).
class _GoogleGIcon extends StatelessWidget {
  const _GoogleGIcon();
  @override
  Widget build(BuildContext context) =>
      const SizedBox(width: 20, height: 20, child: CustomPaint(painter: _GoogleGPainter()));
}

class _GoogleGPainter extends CustomPainter {
  const _GoogleGPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    final rect = Rect.fromCircle(center: Offset(r, r), radius: r - 1.5);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.22;
    // Arc segments in Google colours (red top, yellow left,
    // green bottom, blue right) + the blue crossbar.
    paint.color = const Color(0xFFEA4335);
    canvas.drawArc(rect, -1.25, 1.7, false, paint);
    paint.color = const Color(0xFFFBBC05);
    canvas.drawArc(rect, 2.25, 1.55, false, paint);
    paint.color = const Color(0xFF34A853);
    canvas.drawArc(rect, 0.65, 1.6, false, paint);
    paint.color = const Color(0xFF4285F4);
    canvas.drawArc(rect, -0.35, 1.0, false, paint);
    final bar = Paint()..color = const Color(0xFF4285F4);
    canvas.drawRect(
        Rect.fromLTWH(r, r - size.width * 0.11, r, size.width * 0.22), bar);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Signup (profile -> email code) and login (email code by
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
  // First entry is Login; Sign up opens the signup form.
  bool _signupMode = false;
  bool _codeSent = false;
  bool _usePassword = false;
  bool _showPassword = false;
  bool _busy = false;
  String _pendingEmail = '';
  // Google OAuth: waiting for the deep-link session return, then
  // profile completion when the Google account has no profile yet.
  bool _googlePending = false;
  bool _completeProfile = false;
  StreamSubscription<AuthState>? _authSub;

  @override
  void initState() {
    super.initState();
    _authSub = widget.data.repo.authStateChanges.listen((state) {
      if (!_googlePending) return;
      if (state.event == AuthChangeEvent.signedIn &&
          state.session?.user != null) {
        _googlePending = false;
        _afterGoogleLogin();
      }
    });
  }

  @override
  void dispose() {
    _authSub?.cancel();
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
      if (await widget.data.repo.emailHasAccount(email)) {
        if (mounted) {
          snack(context, widget.data.l.t('emailAlreadyAccount'));
          setState(() => _signupMode = false);
        }
        return;
      }
    } else {
      email = _loginEmail.text.trim().toLowerCase();
      if (!email.contains('@')) {
        final resolved = await widget.data.repo.emailForUsername(email);
        if (!mounted) return;
        if (resolved == null) { snack(context, widget.data.l.t('usernameNotFound')); return; }
        email = resolved;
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
            ? widget.data.l
                .t('codeSentToEmail')
                .replaceAll('{email}', _signupMode ? email : '•••')
            : widget.data.l.t('couldNotSendCode'));
  }

  Future<void> _verify() async {
    setState(() => _busy = true);
    final ok =
        await widget.data.repo.verifyEmailCode(_pendingEmail, _code.text);
    if (!ok) {
      if (mounted) {
        setState(() => _busy = false);
        snack(context, widget.data.l.t('wrongExpiredCode'));
      }
      return;
    }
    // Save profile right after signup verification.
    if (_signupMode && _formKey.currentState != null) {
      final uid = widget.data.repo.currentUserId;
      final saved = uid != null &&
          await widget.data.repo.saveProfile(
              _formKey.currentState!.buildProfile(uid, _pendingEmail));
      if (!saved) {
        if (mounted) {
          setState(() {
            _busy = false;
            _completeProfile = true;
            _codeSent = false;
          });
          snack(context, widget.data.l.t('couldNotSave'));
        }
        return;
      }
    }
    if (!mounted) return;
    setState(() => _busy = false);
    widget.onDone();
    if (Navigator.of(context).canPop()) Navigator.of(context).pop();
  }

  Future<void> _googleLogin() async {
    setState(() {
      _busy = true;
      _googlePending = true;
    });
    final ok = await widget.data.repo.signInWithGoogle();
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) {
      _googlePending = false;
      snack(context, widget.data.l.t('googleFailed'));
    }
    // On success the browser is open; the session returns via the
    // campusflora://login-callback deep link -> authStateChanges.
  }

  Future<void> _afterGoogleLogin() async {
    await widget.data.repo.refreshAdminStatus();
    // Admin is above all profile rules (item 13): login alone
    // opens the app with the admin panel, never a profile gate.
    if (widget.data.repo.isAdminLoggedIn) {
      await widget.data.repo.ensureProfile();
      if (!mounted) return;
      widget.onDone();
      if (Navigator.of(context).canPop()) Navigator.of(context).pop();
      return;
    }
    final profile = await widget.data.repo.ensureProfile();
    if (!mounted) return;
    if (profile != null && profile.isComplete) {
      widget.onDone();
      if (Navigator.of(context).canPop()) Navigator.of(context).pop();
    } else {
      setState(() => _completeProfile = true);
    }
  }

  Future<void> _saveCompletedProfile() async {
    final err = _formKey.currentState?.validate(checkEmail: false);
    if (err != null) {
      snack(context, err);
      return;
    }
    final uid = widget.data.repo.currentUserId;
    final email = widget.data.repo.currentEmail ?? '';
    if (uid == null) return;
    setState(() => _busy = true);
    final ok = await widget.data.repo
        .saveProfile(_formKey.currentState!.buildProfile(uid, email));
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      widget.onDone();
      if (Navigator.of(context).canPop()) Navigator.of(context).pop();
    } else {
      snack(context, widget.data.l.t('couldNotSave'));
    }
  }

  Future<void> _passwordLogin() async {
    if (_loginEmail.text.trim().isEmpty || _password.text.isEmpty) {
      snack(context, widget.data.l.t('enterEmailPassword'));
      return;
    }
    setState(() => _busy = true);
    var loginId = _loginEmail.text.trim();
    if (!loginId.contains('@')) loginId = await widget.data.repo.emailForUsername(loginId) ?? loginId;
    final ok = await widget.data.repo.passwordLogin(loginId, _password.text);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      widget.onDone();
      if (Navigator.of(context).canPop()) Navigator.of(context).pop();
    } else {
      snack(context, widget.data.l.t('signInFailed'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.data.l;
    return Scaffold(
      appBar: AppBar(
        leading: (_signupMode && !_completeProfile)
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                tooltip: l.t('login'),
                onPressed: () => setState(() {
                  _signupMode = false;
                  _codeSent = false;
                }),
              )
            : null,
        title: Text(_completeProfile ? l.t('completeProfile') : _signupMode ? l.t('signup') : l.t('login')),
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
            _completeProfile ? l.t('completeProfileIntro') : _signupMode ? l.t('signupIntro') : l.t('loginIntro'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.black54),
          ),
          const SizedBox(height: 18),
          if (_completeProfile) ...[
            ProfileForm(
              key: _formKey,
              lang: widget.data.lang,
              species: widget.data.species,
              email: widget.data.repo.currentEmail ?? '',
              emailLocked: true,
              initial: UserProfile(
                id: widget.data.repo.currentUserId ?? '',
                email: widget.data.repo.currentEmail ?? '',
                fullName: widget.data.repo.currentUserName,
                role: '',
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: kGreen700,
                    padding: const EdgeInsets.symmetric(vertical: 15)),
                onPressed: _busy ? null : _saveCompletedProfile,
                child: Text(_busy ? l.t('pleaseWait') : l.t('saveProfile')),
              ),
            ),
          ] else if (!_codeSent) ...[
            if (_signupMode)
              ProfileForm(key: _formKey, lang: widget.data.lang, species: widget.data.species)
            else ...[
              TextField(
                controller: _loginEmail,
                keyboardType: TextInputType.emailAddress,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  label: requiredLabel('${l.t('emailOrUsername')} *'),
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
                      ? l.t('useEmailCodeInstead')
                      : l.t('usePasswordInstead')),
                ),
              ),
              if (_usePassword) ...[
                TextField(
                  controller: _password,
                  obscureText: !_showPassword,
                  decoration: InputDecoration(
                    label: requiredLabel('${l.t('password')} *'),
                    suffixIcon: IconButton(
                      icon: Icon(_showPassword
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined),
                      tooltip: l.t(_showPassword
                          ? 'hidePassword'
                          : 'showPassword'),
                      onPressed: () =>
                          setState(() => _showPassword = !_showPassword),
                    ),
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
                    ? l.t('pleaseWait')
                    : (!_signupMode && _usePassword
                        ? l.t('signIn')
                        : l.t('sendEmailCode'))),
              ),
            ),
            if (!_signupMode) ...[
              const SizedBox(height: 14),
              Row(children: [
                const Expanded(child: Divider()),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(l.t('orDivider'),
                      style: const TextStyle(color: Colors.black54)),
                ),
                const Expanded(child: Divider()),
              ]),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.black87,
                      side: const BorderSide(color: Colors.black26),
                      padding: const EdgeInsets.symmetric(vertical: 14)),
                  onPressed: _busy ? null : _googleLogin,
                  icon: const _GoogleGIcon(),
                  label: Text(l.t('signInGoogle'),
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
              ),
            ],
          ] else ...[
            Text(
                l.t('codeSentToAccountEmail'),
                style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            TextField(
              controller: _code,
              keyboardType: TextInputType.number,
              maxLength: 8,
              decoration: InputDecoration(
                label: requiredLabel('${l.t('emailCode')} *'),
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
                child: Text(_busy ? l.t('pleaseWait') : l.t('verifyContinue')),
              ),
            ),
            TextButton(
              onPressed: _busy ? null : _sendCode,
              child: Text(l.t('resendCode')),
            ),
          ],
          const SizedBox(height: 12),
          if (!_signupMode && !_completeProfile)
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                    foregroundColor: kGreen700,
                    side: const BorderSide(color: kGreen700),
                    padding: const EdgeInsets.symmetric(vertical: 14)),
                onPressed: () => setState(() {
                  _signupMode = true;
                  _codeSent = false;
                }),
                icon: const Icon(Icons.person_add_alt_1_outlined),
                label: Text(l.t('newHere')),
              ),
            )
          else if (!_completeProfile)
            TextButton(
              onPressed: () => setState(() {
                _signupMode = false;
                _codeSent = false;
              }),
              child: Text(l.t('alreadyAccount')),
            ),
          if (widget.onSkip != null && !_completeProfile)
            TextButton(
              onPressed: widget.onSkip,
              child:
                  Text('${l.t('skip')} — ${l.t('browseOnlySignup')}'),
            ),
        ],
      ),
    );
  }
}


/// Species profile image from iNaturalist (via PlantInfoService,
/// which also checks Wikipedia/GBIF and caches on-device).
/// Futures are cached in memory per species, so lists never
/// refetch the same species. While loading only a shimmer/icon
/// shows — never a demo leaf placeholder.
class SpeciesImage extends StatefulWidget {
  final Species species;
  final int lang;
  final double? width;
  final double? height;
  final BorderRadius borderRadius;
  final BoxFit fit;
  const SpeciesImage({
    super.key,
    required this.species,
    required this.lang,
    this.width,
    this.height,
    this.borderRadius = const BorderRadius.all(Radius.circular(14)),
    this.fit = BoxFit.cover,
  });

  static final Map<String, Future<String>> _cache = {};

  static Future<String> imageUrl(Species s, int lang) {
    final key = s.scientificName.trim().toLowerCase();
    return _cache.putIfAbsent(key, () async {
      try {
        final info = await PlantInfoService().fetchInfo(
          scientificName: s.scientificName,
          englishName: s.englishName,
          banglaName: s.banglaName,
          lang: lang,
        );
        return info.inatPhotoUrl;
      } catch (_) {
        return '';
      }
    });
  }

  @override
  State<SpeciesImage> createState() => _SpeciesImageState();
}

class _SpeciesImageState extends State<SpeciesImage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shimmer;
  late Future<String> _future;

  @override
  void initState() {
    super.initState();
    _future = SpeciesImage.imageUrl(widget.species, widget.lang);
    _shimmer = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1200))
      ..repeat();
  }

  @override
  void didUpdateWidget(SpeciesImage old) {
    super.didUpdateWidget(old);
    if (old.species.id != widget.species.id) {
      _future = SpeciesImage.imageUrl(widget.species, widget.lang);
    }
  }

  @override
  void dispose() {
    _shimmer.dispose();
    super.dispose();
  }

  Widget _shimmerBox() => AnimatedBuilder(
        animation: _shimmer,
        builder: (context, _) => Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment(-1 + 2 * _shimmer.value, -0.3),
              end: Alignment(1 + 2 * _shimmer.value, 0.3),
              colors: const [kGreen100, Colors.white, kGreen100],
            ),
          ),
          child: const Center(
              child: Icon(Icons.eco_outlined, color: kGreen700, size: 26)),
        ),
      );

  Widget _fallback() => Container(
        width: widget.width,
        height: widget.height,
        color: kGreen100,
        child: const Center(
            child: Icon(Icons.photo_outlined, color: kGreen700, size: 26)),
      );

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: widget.borderRadius,
      child: SizedBox(
        width: widget.width,
        height: widget.height,
        child: FutureBuilder<String>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return _shimmerBox();
            }
            final url = snap.data ?? '';
            if (url.isEmpty) return _fallback();
            return Image.network(
              url,
              width: widget.width,
              height: widget.height,
              fit: widget.fit,
              loadingBuilder: (context, child, progress) =>
                  progress == null ? child : _shimmerBox(),
              errorBuilder: (_, __, ___) => _fallback(),
            );
          },
        ),
      ),
    );
  }
}

/// Profile header photo that rotates daily: seeded by day-of-year,
/// picked from approved plant observation photos first, then
/// species API images. Falls back to the welcome background.
class _DailyProfileHeader extends StatefulWidget {
  final AppData data;
  const _DailyProfileHeader({required this.data});
  @override
  State<_DailyProfileHeader> createState() => _DailyProfileHeaderState();
}

class _DailyProfileHeaderState extends State<_DailyProfileHeader> {
  late final Future<String?> _future;

  @override
  void initState() {
    super.initState();
    _future = _resolve();
  }

  Future<String?> _resolve() async {
    final data = widget.data;
    // Favourite plant: fixed header photo, never random.
    final favRaw = (data.profile?.favouritePlant ?? '').trim();
    final fav = favRaw.toLowerCase();
    if (fav.isNotEmpty) {
      for (final sp in data.species) {
        if (sp.scientificName.toLowerCase() == fav ||
            sp.englishName.toLowerCase() == fav ||
            sp.banglaName.toLowerCase() == fav ||
            fav.contains(sp.scientificName.toLowerCase()) ||
            fav.contains(sp.englishName.toLowerCase())) {
          // Campus observation photo first, then species photo.
          for (final plant in data.plants.where((plant) =>
              plant.isApproved &&
              plant.speciesId == sp.id &&
              plant.allPhotoPaths.isNotEmpty)) {
            final url =
                await data.repo.photoUrl(plant.allPhotoPaths.first);
            if (url != null && url.isNotEmpty) return url;
          }
          final url = await SpeciesImage.imageUrl(sp, data.lang);
          if (url.isNotEmpty) return url;
        }
      }
      // Not a campus species: fetch a photo by name (GBIF /
      // iNaturalist via PlantInfo), cached on device so the cover
      // does not reload on every visit. Any failure falls through
      // to the existing daily cover below.
      try {
        final prefs = await SharedPreferences.getInstance();
        final cacheKey = 'fav_cover_${fav.replaceAll(' ', '_')}';
        final cached = prefs.getString(cacheKey) ?? '';
        if (cached.isNotEmpty) return cached;
        final info = await PlantInfoService().fetchInfo(
          scientificName: favRaw,
          englishName: favRaw,
          banglaName: '',
          lang: data.lang,
        );
        if (info.inatPhotoUrl.isNotEmpty) {
          await prefs.setString(cacheKey, info.inatPhotoUrl);
          return info.inatPhotoUrl;
        }
      } catch (_) {}
    }
    final photoPlants = data.plants
        .where((p) => p.isApproved && p.allPhotoPaths.isNotEmpty)
        .toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    final species = [...data.species]
      ..sort((a, b) => a.englishName.compareTo(b.englishName));
    final total = photoPlants.length + species.length;
    if (total == 0) return null;
    final now = DateTime.now();
    final dayOfYear = now.difference(DateTime(now.year)).inDays;
    final idx = dayOfYear % total;
    try {
      if (idx < photoPlants.length) {
        return await data.repo
            .photoUrl(photoPlants[idx].allPhotoPaths.first);
      }
      final url = await SpeciesImage.imageUrl(
          species[idx - photoPlants.length], data.lang);
      return url.isEmpty ? null : url;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String?>(
      future: _future,
      builder: (context, snap) {
        final url = snap.data;
        return Stack(
          fit: StackFit.expand,
          children: [
            if (url != null && url.isNotEmpty)
              Image.network(url,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Image.asset(
                      'assets/images/welcome_bg.webp',
                      fit: BoxFit.cover))
            else
              Image.asset('assets/images/welcome_bg.webp',
                  fit: BoxFit.cover),
            // Green overlay 50% (profile-v10).
            Container(color: kGreen900.withOpacity(0.5)),
          ],
        );
      },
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
  int? _langOverride;

  // This page was pushed with a data snapshot, so keep the language
  // locally too: toggling must re-render every label on the page
  // immediately, not only after leaving and re-entering.
  AppData get _data => _langOverride == null
      ? widget.data
      : widget.data.copyWithLang(_langOverride!);

  void _onLang(int lang) {
    setState(() => _langOverride = lang);
    widget.data.onLangChange(lang);
  }

  Future<void> _save() async {
    final data = _data;
    final err = _formKey.currentState?.validate(checkEmail: false);
    if (err != null) {
      snack(context, err);
      return;
    }
    setState(() => _busy = true);
    final uid = data.repo.currentUserId!;
    final ok = await data.repo.saveProfile(
        _formKey.currentState!.buildProfile(uid, data.repo.currentEmail ?? ''));
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (ok) _editing = false;
    });
    snack(context, ok ? data.l.t('profileSaved') : data.l.t('couldNotSave'));
    if (ok) data.onAuthChanged();
  }

  String _collegeText(AppData data) {
    final college = data.profile?.college.trim() ?? '';
    if (college.isEmpty || college.contains('Edward')) {
      return data.l.t('govtEdwardCollegePabna');
    }
    return college;
  }

  String _departmentText(AppData data) {
    final dept = data.profile?.department.trim() ?? '';
    if (dept.isEmpty) return '';
    if (dept.contains('Department') || dept.contains('বিভাগ')) return dept;
    return data.l.t('departmentOf').replaceAll('{dept}', dept);
  }

  String _badgeText(AppData data) {
    final p = data.profile;
    if (p == null) return '';
    final detail = p.studentLevel.isNotEmpty
        ? data.l.t(p.studentLevel)
        : _departmentText(data);
    return detail.isEmpty
        ? data.l.t(p.role)
        : '${data.l.t(p.role)} • $detail';
  }

  String? _memberSince(AppData data) {
    DateTime? joined;
    try {
      final created =
          Supabase.instance.client.auth.currentUser?.createdAt;
      if (created != null) joined = DateTime.tryParse(created);
    } catch (_) {
      // Backend not ready: fall through to earliest submission.
    }
    if (joined == null && data.myPlants.isNotEmpty) {
      final dates = data.myPlants
          .map((p) => DateTime.tryParse(p.submittedAt))
          .whereType<DateTime>()
          .toList()
        ..sort();
      if (dates.isNotEmpty) joined = dates.first;
    }
    if (joined == null) return null;
    const monthsEn = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    const monthsBn = [
      'জানুয়ারি', 'ফেব্রুয়ারি', 'মার্চ', 'এপ্রিল', 'মে', 'জুন',
      'জুলাই', 'আগস্ট', 'সেপ্টেম্বর', 'অক্টোবর', 'নভেম্বর', 'ডিসেম্বর'
    ];
    final month =
        (data.lang == 1 ? monthsBn : monthsEn)[joined.month - 1];
    return data.l
        .t('memberSince')
        .replaceAll('{date}', '$month ${joined.year}');
  }

  Widget _statCard(BuildContext context, int value, String label,
          String? filter) =>
      Expanded(
        child: Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          elevation: 3,
          shadowColor: Colors.black26,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => Navigator.of(context).push(_SmoothRoute(
                builder: (_) => ContributionsPage(
                    data: _data, statusFilter: filter))),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFDCE8DC)),
              ),
              child: Column(
                children: [
                  Text('$value',
                      style: const TextStyle(
                          fontSize: 23,
                          fontWeight: FontWeight.bold,
                          color: kGreen700)),
                  const SizedBox(height: 2),
                  Text(label,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 13, color: Colors.black54)),
                ],
              ),
            ),
          ),
        ),
      );

  Widget _infoCard(IconData icon, String label, String value, Color tint) =>
      Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFDCE8DC)),
          boxShadow: const [
            BoxShadow(color: Color(0x0D000000), blurRadius: 6, offset: Offset(0, 2))
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40, height: 40,
              decoration: BoxDecoration(
                  color: tint.withOpacity(0.14),
                  borderRadius: BorderRadius.circular(12)),
              child: Icon(icon, color: tint, size: 21),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.black45)),
                  const SizedBox(height: 2),
                  Text(value,
                      style: const TextStyle(
                          fontSize: 15.5, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final p = data.profile;
    if (!data.isSignedIn) {
      return Scaffold(
        appBar: AppBar(
          title: Text(data.l.t('profile')),
          actions: [LangToggle(lang: data.lang, onChanged: _onLang)],
        ),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(data.l.t('loginToSeeProfile')),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => Navigator.of(context).push(
                  _SmoothRoute(
                    builder: (_) =>
                        AuthPage(data: data, onDone: data.onAuthChanged),
                  ),
                ),
                child: Text(data.l.t('login')),
              ),
            ],
          ),
        ),
      );
    }
    if (_editing) {
      return Scaffold(
        appBar: AppBar(
          title: Text(data.l.t('editProfile')),
          actions: [LangToggle(lang: data.lang, onChanged: _onLang)],
        ),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            ProfileForm(
              key: _formKey,
              lang: data.lang,
              species: data.species,
              initial: p,
              email: data.repo.currentEmail ?? '',
              emailLocked: true,
            ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: Text(data.l.t('saveProfile')),
            ),
          ],
        ),
      );
    }
    final approved =
        data.myPlants.where((plant) => plant.isApproved).length;
    final pending = data.myPlants.where((plant) => plant.isPending).length;
    final memberSince = _memberSince(data);
    final genderLevel = (p != null && p.gender.isNotEmpty) ? data.l.t(p.gender) : '';
    return Scaffold(
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          // Header (profile-v10): daily observation photo, green
          // overlay 50%, emoji avatar, name, role • level badge,
          // stat cards overlapping the header bottom.
          Stack(
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 30),
                child: SizedBox(
                  height: 300,
                  width: double.infinity,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _DailyProfileHeader(data: data),
                      SafeArea(
                        bottom: false,
                        child: Column(
                          children: [
                            Row(
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.arrow_back,
                                      color: Colors.white),
                                  onPressed: () =>
                                      Navigator.of(context).maybePop(),
                                ),
                                const Spacer(),
                                LangToggle(
                                    lang: data.lang,
                                    onChanged: _onLang),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white,
                                boxShadow: [
                                  BoxShadow(
                                      color: Colors.black.withOpacity(0.25),
                                      blurRadius: 10)
                                ],
                              ),
                              child: CircleAvatar(
                                radius: 42,
                                backgroundColor: const Color(0xFFE7F6E9),
                                child: Text(p?.avatar ?? '🌱',
                                    style: const TextStyle(fontSize: 42)),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 24),
                              child: Text(
                                p?.fullName.isNotEmpty == true
                                    ? p!.fullName
                                    : (data.repo.currentEmail ?? ''),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 26,
                                    fontWeight: FontWeight.bold,
                                    shadows: [
                                      Shadow(
                                          color: Colors.black45,
                                          blurRadius: 6)
                                    ]),
                              ),
                            ),
                            const SizedBox(height: 8),
                            if (_badgeText(data).isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 4),
                                decoration: BoxDecoration(
                                  color: kGreen900.withOpacity(0.65),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(_badgeText(data),
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600)),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                left: 16,
                right: 16,
                bottom: 0,
                child: Row(
                  children: [
                    _statCard(context, data.myPlants.length,
                        data.l.t('contributionsShort'), null),
                    const SizedBox(width: 12),
                    _statCard(
                        context, approved, data.l.t('approved'), 'approved'),
                    const SizedBox(width: 12),
                    _statCard(
                        context, pending, data.l.t('pending'), 'pending'),
                  ],
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 12),
                  child: Text(data.l.t('profileInfo'),
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.bold)),
                ),
                _infoCard(Icons.school, data.l.t('collegeLabel'),
                    _collegeText(data), kGreen700),
                if (_departmentText(data).isNotEmpty)
                  _infoCard(Icons.menu_book, data.l.t('department'),
                      _departmentText(data), const Color(0xFF2E7D9F)),
                if ((data.repo.currentEmail ?? '').isNotEmpty)
                  _infoCard(Icons.mail_outline, data.l.t('emailLabel'),
                      data.repo.currentEmail!, const Color(0xFF7A4FA3)),
                if (p != null && p.username.trim().isNotEmpty)
                  _infoCard(Icons.alternate_email, data.l.t('username'),
                      '@${p.username.trim()}', const Color(0xFFB26A00)),
                if (_badgeText(data).isNotEmpty)
                  _infoCard(Icons.badge_outlined, data.l.t('role'),
                      _badgeText(data), const Color(0xFF00897B)),
                if (genderLevel.isNotEmpty)
                  _infoCard(Icons.person_outline, data.l.t('gender'),
                      genderLevel, const Color(0xFFC2185B)),
                if (p != null && p.registrationNo.trim().isNotEmpty)
                  _infoCard(Icons.numbers, data.l.t('registrationLabel'),
                      p.registrationNo.trim(), const Color(0xFF455A64)),
                if (p != null && p.session.trim().isNotEmpty)
                  _infoCard(Icons.calendar_month_outlined,
                      data.l.t('sessionLabel'), p.session.trim(),
                      const Color(0xFF5E35B1)),
                if (p != null && p.residence.trim().isNotEmpty)
                  _infoCard(Icons.home_outlined, data.l.t('residenceLabel'),
                      data.l.t(p.residence.trim()),
                      const Color(0xFF6D4C41)),
                if (p != null && p.phone.trim().isNotEmpty)
                  _infoCard(Icons.phone_outlined, data.l.t('phoneLabel'),
                      p.phone.trim(), const Color(0xFF0277BD)),
                if (p != null && p.bloodGroup.trim().isNotEmpty)
                  _infoCard(Icons.bloodtype_outlined, data.l.t('bloodLabel'),
                      p.bloodGroup.trim(), const Color(0xFFC62828)),
                if (p != null && p.address.trim().isNotEmpty)
                  _infoCard(Icons.location_on_outlined,
                      data.l.t('addressLabel'), p.address.trim(),
                      const Color(0xFFAD1457)),
                if (p != null && p.dateOfBirth.trim().isNotEmpty)
                  _infoCard(Icons.cake_outlined, data.l.t('dobLabel'),
                      p.dateOfBirth.trim(), const Color(0xFFEF6C00)),
                if (p != null && p.bio.trim().isNotEmpty)
                  _infoCard(Icons.format_quote_outlined, data.l.t('bioLabel'),
                      p.bio.trim(), const Color(0xFF33691E)),
                if (p != null && p.favouritePlant.trim().isNotEmpty)
                  _infoCard(Icons.local_florist_outlined,
                      data.l.t('favouriteLabel'), p.favouritePlant.trim(),
                      const Color(0xFF2E7D32)),
                if (memberSince != null)
                  _infoCard(Icons.eco_outlined, data.l.t('memberSinceLabel'),
                      memberSince, kGreen700),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 18, 24, 0),
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: kGreen700,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999)),
                textStyle: const TextStyle(
                    fontSize: 17, fontWeight: FontWeight.bold),
              ),
              onPressed: () => setState(() => _editing = true),
              child: Text(p == null
                  ? data.l.t('completeProfile')
                  : data.l.t('editProfile')),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999)),
              ),
              onPressed: () async {
                await data.repo.signOut();
                data.onAuthChanged();
                if (context.mounted) Navigator.of(context).pop();
              },
              icon: const Icon(Icons.logout),
              label: Text(data.l.t('logout')),
            ),
          ),
        ],
      ),
    );
  }
}


/// Free in-app notifications (no push service): newly approved
/// plants since the user last opened the notifications page.
/// "Last seen" lives in SharedPreferences on this device only.
const String _kNotifLastSeenKey = 'notifications_last_seen_ms';
const String _kNotifReadIdsKey = 'notifications_read_ids';
const String _kNotifAllKey = 'notifications_all_enabled';
const String _kNotifNewPlantKey = 'notifications_new_plant_enabled';
const String _kNotifFloweringKey = 'notifications_flowering_enabled';

Future<({bool all, bool newPlant, bool flowering})>
    notificationSettings() async {
  final prefs = await SharedPreferences.getInstance();
  return (
    all: prefs.getBool(_kNotifAllKey) ?? true,
    newPlant: prefs.getBool(_kNotifNewPlantKey) ?? true,
    flowering: prefs.getBool(_kNotifFloweringKey) ?? true,
  );
}

DateTime? plantApprovedAt(Plant p) =>
    DateTime.tryParse(p.reviewedAt) ?? DateTime.tryParse(p.submittedAt);

/// Approved, real (non-sample) plants, newest first.
List<Plant> notificationPlants(AppData data) {
  final plants = data.plants
      .where((p) => p.isApproved && !p.sample && plantApprovedAt(p) != null)
      .toList()
    ..sort((a, b) => plantApprovedAt(b)!.compareTo(plantApprovedAt(a)!));
  return plants.take(50).toList();
}

/// One notification row: a newly approved plant, or a mapped
/// species whose flowering season starts this month.
class AppNotification {
  final Plant plant;
  final bool floweringStart;
  final DateTime when;
  const AppNotification(this.plant, this.floweringStart, this.when);
  String get id =>
      '${floweringStart ? 'flowering' : 'plant'}_${plant.id}_'
      '${when.year}_${when.month}';
}

/// Flowering-season-start notifications: one per mapped species
/// (first mapped plant carries its name/landmark/picture) whose
/// iNaturalist Flowers data starts this month. Cached in the
/// service per month, so repeat opens are instant/offline-safe.
Future<List<AppNotification>> floweringNotifications(AppData data) async {
  final bySpecies = <String, Plant>{};
  for (final p in data.plants.where((p) => p.isApproved)) {
    bySpecies.putIfAbsent(p.speciesId, () => p);
  }
  final entries = bySpecies.entries.toList();
  final now = DateTime.now();
  final monthStart = DateTime(now.year, now.month, 1);
  final out = <AppNotification>[];
  for (var i = 0; i < entries.length; i += 6) {
    final batch = entries.skip(i).take(6).toList();
    final results = await Future.wait(batch.map((e) =>
        PlantInfoService().floweringSeasonStartedThisMonth(
            data.speciesOf(e.value).scientificName)));
    for (var j = 0; j < batch.length; j++) {
      if (results[j] == true) {
        out.add(AppNotification(batch[j].value, true, monthStart));
      }
    }
  }
  return out;
}

Future<List<AppNotification>> allNotifications(AppData data) async {
  final settings = await notificationSettings();
  if (!settings.all) return const [];
  final items = <AppNotification>[
    if (settings.newPlant)
      for (final p in notificationPlants(data))
        AppNotification(p, false, plantApprovedAt(p)!),
    if (settings.flowering) ...await floweringNotifications(data),
  ]..sort((a, b) => b.when.compareTo(a.when));
  return items.take(50).toList();
}

Future<int> unreadNotificationCount(AppData data) async {
  final prefs = await SharedPreferences.getInstance();
  final readIds = (prefs.getStringList(_kNotifReadIdsKey) ?? []).toSet();
  final lastSeen = prefs.getInt(_kNotifLastSeenKey);
  final items = await allNotifications(data);
  return items
      .where((n) =>
          !readIds.contains(n.id) &&
          (lastSeen == null ||
              n.when.millisecondsSinceEpoch > lastSeen))
      .length;
}

String notificationTimeLabel(DateTime when, L l) {
  final diff = DateTime.now().difference(when.toLocal());
  if (diff.inMinutes < 1) return l.t('justNow');
  if (diff.inMinutes < 60) {
    return l.t('minutesAgo').replaceAll('{n}', '${diff.inMinutes}');
  }
  if (diff.inHours < 24) {
    return l.t('hoursAgo').replaceAll('{n}', '${diff.inHours}');
  }
  if (diff.inDays < 30) {
    return l.t('daysAgo').replaceAll('{n}', '${diff.inDays}');
  }
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
  ];
  final d = when.toLocal();
  return '${d.day} ${months[d.month - 1]} ${d.year}';
}

/// Bell with unread badge for the Home app bar.
class NotificationBell extends StatefulWidget {
  final AppData data;
  const NotificationBell({super.key, required this.data});
  @override
  State<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends State<NotificationBell> {
  int _unread = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(NotificationBell old) {
    super.didUpdateWidget(old);
    _load(); // plants or notification settings may have changed
  }

  Future<void> _load() async {
    final count = await unreadNotificationCount(widget.data);
    if (mounted) setState(() => _unread = count);
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: widget.data.l.t('notifications'),
      icon: Badge(
        isLabelVisible: _unread > 0,
        label: Text(_unread > 99 ? '99+' : '$_unread'),
        child: const Icon(Icons.notifications_outlined, color: Colors.white),
      ),
      onPressed: () async {
        await Navigator.of(context).push(_SmoothRoute(
            builder: (_) => NotificationsPage(data: widget.data)));
        _load(); // page marked everything seen
      },
    );
  }
}

class NotificationsPage extends StatefulWidget {
  final AppData data;
  const NotificationsPage({super.key, required this.data});
  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  Set<String> _unreadIds = {};
  List<AppNotification>? _items;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Load new-plant + flowering-start items, capture which are
  /// new, then mark all seen so the bell badge clears. New
  /// items stay highlighted this visit.
  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final lastSeen = prefs.getInt(_kNotifLastSeenKey);
    final items = await allNotifications(widget.data);
    final readIds = (prefs.getStringList(_kNotifReadIdsKey) ?? []).toSet();
    final unread = items
        .where((n) =>
            !readIds.contains(n.id) &&
            (lastSeen == null ||
                n.when.millisecondsSinceEpoch > lastSeen))
        .map((n) => n.id)
        .toSet();
    // Persist read state by ID so it survives logout/login and
    // clock/timezone differences in approval timestamps.
    readIds.addAll(items.map((n) => n.id));
    await prefs.setStringList(
        _kNotifReadIdsKey, readIds.toList().take(300).toList());
    await prefs.setInt(
        _kNotifLastSeenKey, DateTime.now().millisecondsSinceEpoch);
    if (mounted) {
      setState(() { _items = items; _unreadIds = unread; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final l = data.l;
    final items = _items;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.t('notifications')),
        actions: [
          if (_unreadIds.isNotEmpty)
            IconButton(
              tooltip: l.t('markAllSeen'),
              icon: const Icon(Icons.done_all),
              onPressed: () => setState(() => _unreadIds = {}),
            ),
          LangToggle(lang: data.lang, onChanged: data.onLangChange),
        ],
      ),
      body: items == null
          ? const Center(child: CircularProgressIndicator())
          : items.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.notifications_none,
                        size: 56, color: kGreen700),
                    const SizedBox(height: 12),
                    Text(l.t('noNotifications'),
                        style: const TextStyle(
                            fontSize: 17, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    Text(l.t('noNotificationsNote'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.black54)),
                  ],
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, i) {
                final n = items[i];
                final p = n.plant;
                final s = data.speciesOf(p);
                final unread = _unreadIds.contains(n.id);
                final name = data.lang == 1 && s.banglaName.isNotEmpty
                    ? s.banglaName
                    : s.englishName;
                return Card(
                  color: unread ? kGreen100 : Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                        color: unread ? kGreen700 : Colors.black12,
                        width: unread ? 1.4 : 1),
                  ),
                  child: ListTile(
                    contentPadding: const EdgeInsets.all(10),
                    leading: p.allPhotoPaths.isNotEmpty
                        ? PlantUserPhoto(
                            data: data, plant: p, width: 56, height: 56)
                        : SpeciesImage(
                            species: s, lang: data.lang,
                            width: 56, height: 56),
                    title: Row(
                      children: [
                        Expanded(
                          child: Text(name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold)),
                        ),
                        if (unread)
                          Chip(
                            label: Text(l.t('newLabel'),
                                style: const TextStyle(
                                    fontSize: 11, color: Colors.white)),
                            backgroundColor: kGreen700,
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                          ),
                      ],
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                                n.floweringStart
                                    ? Icons.local_florist
                                    : Icons.eco,
                                size: 15, color: kGreen800),
                            const SizedBox(width: 3),
                            Expanded(
                              child: Text(
                                  l.t(n.floweringStart
                                      ? 'floweringSeasonStarted'
                                      : 'newPlantAdded'),
                                  style: const TextStyle(
                                      color: kGreen800,
                                      fontWeight: FontWeight.w600)),
                            ),
                          ],
                        ),
                        Row(
                          children: [
                            const Icon(Icons.place_outlined,
                                size: 15, color: Colors.black54),
                            const SizedBox(width: 3),
                            Expanded(
                              child: Text(l.t(p.landmark),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis),
                            ),
                          ],
                        ),
                        Text(
                          notificationTimeLabel(n.when, l),
                          style: const TextStyle(
                              fontSize: 12, color: Colors.black54),
                        ),
                      ],
                    ),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(
            icon: const Icon(Icons.navigation, color: kGreen700),
            tooltip: widget.data.l.t('navigate'),
            onPressed: () => Navigator.of(context).push(_SmoothRoute(
                builder: (_) => MapPage(
                    data: widget.data, initialTarget: p, exactTarget: true))),
          ),
          const Icon(Icons.chevron_right),
        ]),
                    onTap: () => Navigator.of(context).push(_SmoothRoute(
                        builder: (_) =>
                            PlantDetailsPage(data: data, plant: p))),
                  ),
                );
              },
            ),
    );
  }
}

class MainShell extends StatefulWidget {
  final AppData data;
  final int initialTab;
  const MainShell({super.key, required this.data, this.initialTab = 0});
  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  late int _tab = widget.initialTab;

  Future<void> _addPlant() async {
    final data = widget.data;
    if (!data.isSignedIn) {
      await Navigator.of(context).push(_SmoothRoute(
        builder: (_) => AuthPage(data: data, onDone: data.onAuthChanged),
      ));
      return;
    }
    if (data.profile == null && !data.isAdmin) {
      await data.onRefresh();
      if (!mounted) return;
      if (widget.data.profile == null) {
        snack(context, data.l.t('completeProfileFirst'));
        await Navigator.of(context).push(_SmoothRoute(
          builder: (_) => ProfilePage(data: widget.data),
        ));
        await data.onRefresh();
        return;
      }
    }
    await Navigator.of(context).push(_SmoothRoute(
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
      // IndexedStack keeps every tab's state (map position, scroll)
      // alive; switching cross-fades smoothly instead of rebuilding.
      body: Stack(
        children: [
          for (var i = 0; i < pages.length; i++)
            IgnorePointer(
              ignoring: i != _tab,
              child: AnimatedSlide(
                offset: i == _tab
                    ? Offset.zero
                    : Offset(i < _tab ? -0.04 : 0.04, 0),
                duration: const Duration(milliseconds: 380),
                curve: Curves.easeOutCubic,
                child: AnimatedOpacity(
                  opacity: i == _tab ? 1 : 0,
                  duration: const Duration(milliseconds: 320),
                  curve: Curves.easeOutCubic,
                  child: pages[i],
                ),
              ),
            ),
        ],
      ),
      floatingActionButton: ValueListenableBuilder<bool>(valueListenable: kNavigationActive, builder: (_, nav, __) => nav ? const SizedBox.shrink() : FloatingActionButton(
        backgroundColor: kGreen700,
        foregroundColor: Colors.white,
        onPressed: _addPlant,
        child: const Icon(Icons.add, size: 30),
      )),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      bottomNavigationBar: ValueListenableBuilder<bool>(valueListenable: kNavigationActive, builder: (_, nav, __) => nav ? const SizedBox.shrink() : BottomAppBar(
        shape: const CircularNotchedRectangle(),
        notchMargin: 8,
        // Equal Expanded slots either side of the centred +
        // button, so Home-Map spacing == Contributions-More.
        child: Row(
          children: [
            Expanded(child: _navItem(0, Icons.home, l.t('home'))),
            Expanded(child: _navItem(1, Icons.map, l.t('map'))),
            const SizedBox(width: 56),
            Expanded(
                child: _navItem(2, Icons.eco, l.t('contributionsShort'),
                    badge: data.attentionCount)),
            Expanded(child: _navItem(3, Icons.more_horiz, l.t('more'))),
          ],
        ),
      )),
    );
  }

  Widget _navItem(int index, IconData icon, String label, {int badge = 0}) {
    final selected = _tab == index;
    final color = selected ? kGreen700 : Colors.black54;
    return InkWell(
      onTap: () => setState(() => _tab = index),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Badge(
              isLabelVisible: badge > 0,
              label: Text('$badge'),
              child: Icon(icon, color: color),
            ),
            const SizedBox(height: 2),
            Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: color,
                    fontSize: 10.5,
                    fontWeight:
                        selected ? FontWeight.bold : FontWeight.normal)),
          ],
        ),
      ),
    );
  }
}
/// Live weather for the hero + dashboard (fix list 7 items 7-9).
/// Open-Meteo forecast + air quality (free, no key), refreshed every
/// 5 minutes and on location change; magnetic field in μT comes
/// from the phone magnetometer in real time (device sensor, so it
/// changes as the phone moves — that is the real local value).
class _WeatherData {
  final Map<String, num> v;
  final DateTime at;
  final List<(String, num, num)> hourly; // label, temp, code
  final List<(String, num, num, num)> daily; // day, code, low, high
  const _WeatherData(this.v, this.at,
      [this.hourly = const [], this.daily = const []]);
}

IconData weatherIcon(num? code) {
  final c = code?.toInt() ?? 3;
  if (c == 0) return Icons.wb_sunny;
  if (c <= 2) return Icons.wb_cloudy;
  if (c == 3) return Icons.cloud;
  if (c == 45 || c == 48) return Icons.foggy;
  if (c >= 95) return Icons.thunderstorm;
  if (c >= 71 && c <= 77) return Icons.ac_unit;
  return Icons.umbrella;
}

Future<_WeatherData?> fetchWeather(LatLng coords) async {
  final lat = coords.latitude;
  final lng = coords.longitude;
  try {
    final results = await Future.wait([
      http
          .get(Uri.parse(
              'https://api.open-meteo.com/v1/forecast?latitude=$lat'
              '&longitude=$lng&current=temperature_2m,relative_humidity_2m,'
              'apparent_temperature,dew_point_2m,pressure_msl,cloud_cover,'
              'precipitation,rain,weather_code,wind_speed_10m,'
              'wind_direction_10m,wind_gusts_10m'
              '&hourly=uv_index,temperature_2m,weather_code''&daily=weather_code,temperature_2m_max,temperature_2m_min''&forecast_days=7&timezone=auto'))
          .timeout(const Duration(seconds: 10)),
      http
          .get(Uri.parse(
              'https://air-quality-api.open-meteo.com/v1/air-quality'
              '?latitude=$lat&longitude=$lng'
              '&current=us_aqi,pm2_5,pm10,carbon_monoxide,nitrogen_dioxide,'
              'ozone,sulphur_dioxide&timezone=auto'))
          .timeout(const Duration(seconds: 10)),
    ]);
    final out = <String, num>{};
    void take(Map cur, Map<String, String> map) {
      map.forEach((from, to) {
        if (cur[from] is num) out[to] = cur[from] as num;
      });
    }

    if (results[0].statusCode == 200) {
      final j = jsonDecode(results[0].body) as Map<String, dynamic>;
      final cur = (j['current'] as Map?) ?? const {};
      take(cur, {
        'temperature_2m': 'temp',
        'wind_speed_10m': 'wind',
        'wind_gusts_10m': 'gust',
        'wind_direction_10m': 'windDir',
        'relative_humidity_2m': 'humidity',
        'apparent_temperature': 'feels',
        'dew_point_2m': 'dew',
        'pressure_msl': 'pressure',
        'cloud_cover': 'cloud',
        'precipitation': 'precip',
        'rain': 'rain',
        'weather_code': 'code',
      });
      final hourly = (j['hourly'] as Map?) ?? const {};
      final times = (hourly['time'] as List?) ?? const [];
      final uvs = (hourly['uv_index'] as List?) ?? const [];
      final curTime = '${cur['time'] ?? ''}';
      final hour = (curTime.length >= 13
              ? int.tryParse(curTime.substring(11, 13))
              : null) ??
          DateTime.now().hour;
      for (var i = 0; i < times.length && i < uvs.length; i++) {
        if ('${times[i]}'.endsWith('T${hour.toString().padLeft(2, '0')}:00') &&
            uvs[i] is num) {
          out['uv'] = uvs[i] as num;
          break;
        }
      }
    }
    if (results[1].statusCode == 200) {
      final j = jsonDecode(results[1].body) as Map<String, dynamic>;
      final cur = (j['current'] as Map?) ?? const {};
      take(cur, {
        'us_aqi': 'aqi',
        'pm2_5': 'pm25',
        'pm10': 'pm10',
        'carbon_monoxide': 'co',
        'nitrogen_dioxide': 'no2',
        'ozone': 'o3',
        'sulphur_dioxide': 'so2',
      });
    }
    if (out.isEmpty) return null;
    var hourly = <(String, num, num)>[];
    var daily = <(String, num, num, num)>[];
    if (results[0].statusCode == 200) {
      try {
        final j = jsonDecode(results[0].body) as Map<String, dynamic>;
        final h = (j['hourly'] as Map?) ?? const {};
        final times = (h['time'] as List?) ?? const [];
        final temps = (h['temperature_2m'] as List?) ?? const [];
        final codes = (h['weather_code'] as List?) ?? const [];
        final now = DateTime.now();
        for (var i = 0; i < times.length && hourly.length < 12; i++) {
          final t = DateTime.tryParse('${times[i]}');
          if (t == null || t.isBefore(now.subtract(const Duration(hours: 1)))) {
            continue;
          }
          final label = i == 0 || hourly.isEmpty
              ? 'Now'
              : '${t.hour % 12 == 0 ? 12 : t.hour % 12}'
                  '${t.hour < 12 ? 'AM' : 'PM'}';
          hourly.add((label,
              temps[i] is num ? temps[i] as num : 0,
              i < codes.length && codes[i] is num ? codes[i] as num : 3));
        }
        final d = (j['daily'] as Map?) ?? const {};
        final dTimes = (d['time'] as List?) ?? const [];
        final dCodes = (d['weather_code'] as List?) ?? const [];
        final dMax = (d['temperature_2m_max'] as List?) ?? const [];
        final dMin = (d['temperature_2m_min'] as List?) ?? const [];
        const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
        for (var i = 0; i < dTimes.length && i < 7; i++) {
          final t = DateTime.tryParse('${dTimes[i]}');
          daily.add((
            i == 0 ? 'Today' : (t == null ? '' : days[t.weekday - 1]),
            i < dCodes.length && dCodes[i] is num ? dCodes[i] as num : 3,
            i < dMin.length && dMin[i] is num ? dMin[i] as num : 0,
            i < dMax.length && dMax[i] is num ? dMax[i] as num : 0,
          ));
        }
      } catch (_) {}
    }
    return _WeatherData(out, DateTime.now(), hourly, daily);
  } catch (_) {
    return null;
  }
}

String weatherEffectKey(Map<String, num>? w) {
  if (w == null) return 'weatherLive';
  final rain = w['rain'] ?? w['precip'] ?? 0;
  if (rain > 0) return 'weatherRain';
  final aqi = w['aqi'] ?? 0;
  if (aqi > 200) return 'weatherVeryUnhealthy';
  if (aqi > 150) return 'weatherUnhealthy';
  if ((w['feels'] ?? w['temp'] ?? 0) >= 38) return 'weatherHot';
  if (aqi > 100) return 'weatherModerate';
  return 'weatherHealthy';
}

class HeroWeatherLine extends StatefulWidget {
  final L l;
  final LatLng? position;
  final AppData data;
  final bool gridOnly;
  final bool effectOnly;
  const HeroWeatherLine(
      {super.key, required this.l, required this.data, this.position,
       this.gridOnly = false, this.effectOnly = false});
  @override
  State<HeroWeatherLine> createState() => _HeroWeatherLineState();
}

class _HeroWeatherLineState extends State<HeroWeatherLine> {
  Map<String, num>? _w;
  double? _microTesla;
  String? _loadedKey;
  int _loadSeq = 0;
  Timer? _timer;
  StreamSubscription<MagnetometerEvent>? _magSub;
  DateTime _lastMagUi = DateTime.fromMillisecondsSinceEpoch(0);

  LatLng get _coords =>
      widget.position ?? const LatLng(campusLat, campusLng);
  String get _cacheKey =>
      '${_coords.latitude.toStringAsFixed(2)}_'
      '${_coords.longitude.toStringAsFixed(2)}';

  @override
  void initState() {
    super.initState();
    _load();
    // Real-time: weather re-fetched every 5 minutes (Open-Meteo
    // current data itself updates about every 15 minutes).
    _timer = Timer.periodic(
        const Duration(minutes: 5), (_) => _load(force: true));
    try {
      _magSub = magnetometerEventStream(
              samplingPeriod: const Duration(milliseconds: 500))
          .listen((e) {
        final magnitude =
            math.sqrt(e.x * e.x + e.y * e.y + e.z * e.z);
        final now = DateTime.now();
        if (now.difference(_lastMagUi) <
            const Duration(milliseconds: 700)) {
          _microTesla = magnitude;
          return;
        }
        _lastMagUi = now;
        if (mounted) setState(() => _microTesla = magnitude);
      }, onError: (_) {});
    } catch (_) {
      // No magnetometer on this device: shows -- μT.
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _magSub?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(HeroWeatherLine old) {
    super.didUpdateWidget(old);
    if (_cacheKey != _loadedKey) _load();
  }

  Future<void> _load({bool force = false}) async {
    final seq = ++_loadSeq;
    final key = _cacheKey;
    _loadedKey = key;
    final prefs = await SharedPreferences.getInstance();
    if (!force) {
      final cached = prefs.getString('hero_weather_v2_$key');
      final at = prefs.getInt('hero_weather_v2_at_$key') ?? 0;
      if (cached != null) {
        try {
          final m = (jsonDecode(cached) as Map).cast<String, dynamic>();
          if (mounted && seq == _loadSeq) {
            setState(
                () => _w = m.map((k, v) => MapEntry(k, v as num)));
          }
        } catch (_) {}
        if (DateTime.now().millisecondsSinceEpoch - at <
            const Duration(minutes: 5).inMilliseconds) {
          return;
        }
      }
    }
    final fresh = await fetchWeather(_coords);
    if (fresh == null || !mounted || seq != _loadSeq) return;
    await prefs.setString(
        'hero_weather_v2_$key', jsonEncode(fresh.v));
    await prefs.setInt('hero_weather_v2_at_$key',
        DateTime.now().millisecondsSinceEpoch);
    if (mounted && seq == _loadSeq) setState(() => _w = fresh.v);
  }

  Widget _item(IconData icon, String label, String value) {
    // Item 5: clear space between icon and text, values never run
    // into each other; tapping any value opens the dashboard.
    return Tooltip(
      message: label,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => WeatherDashboardPage(
                data: widget.data, position: widget.position))),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          // v1.9 item 3: full value + unit and a clear label, never
          // truncated — FittedBox scales down instead of ellipsis.
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icon, size: 18, color: const Color(0xFFB6FF7A)),
                  const SizedBox(width: 6),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(value,
                          maxLines: 1,
                          softWrap: false,
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w800)),
                    ),
                  ),
                ]),
                const SizedBox(height: 1),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(label,
                      maxLines: 1,
                      softWrap: false,
                      style: const TextStyle(
                          color: Color(0xFFD9F99D),
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600)),
                ),
              ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.l;
    final w = _w;
    String fmt(String key, int digits, String unit) =>
        w?[key] == null ? '--$unit' : '${w![key]!.toStringAsFixed(digits)}$unit';
    final items = <Widget>[
      _item(Icons.thermostat, l.t('weatherTemp'), fmt('temp', 1, '°C')),
      _item(Icons.air, l.t('weatherWind'), fmt('wind', 0, ' km/h')),
      _item(Icons.water_drop, l.t('weatherHumidity'), fmt('humidity', 0, '%')),
      _item(Icons.explore, l.t('magneticField'),
          _microTesla == null ? '-- μT' : '${_microTesla!.toStringAsFixed(1)} μT'),
      _item(Icons.wb_sunny, l.t('weatherUv'), 'UV ${fmt('uv', 1, '')}'),
      _item(Icons.masks, l.t('weatherAqi'), 'AQI ${fmt('aqi', 0, '')}'),
    ];
    final grid = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.14),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withOpacity(0.35)),
      ),
      // v1.9 item 3: 2 columns x 3 rows so every value + unit fits
      // in full even on a narrow phone (3 columns truncated them).
      child: Column(children: [
        Row(children: [Expanded(child: items[0]), Expanded(child: items[1])]),
        const SizedBox(height: 6),
        Row(children: [Expanded(child: items[2]), Expanded(child: items[3])]),
        const SizedBox(height: 6),
        Row(children: [Expanded(child: items[4]), Expanded(child: items[5])]),
      ]),
    );
    final effect = Row(children: [
      Expanded(
        child: Text(l.t(weatherEffectKey(w)),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                color: widget.effectOnly ? kGreen800 : const Color(0xFFD9F99D),
                fontSize: 13,
                fontWeight: FontWeight.w800)),
      ),
      InkWell(
        onTap: () => Navigator.of(context).push(_SmoothRoute(
            builder: (_) => WeatherDashboardPage(
                data: widget.data, position: widget.position))),
        borderRadius: BorderRadius.circular(99),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Icon(Icons.info_outline,
              size: 20,
              color: widget.effectOnly ? kGreen700 : const Color(0xFFB6FF7A)),
        ),
      ),
    ]);
    if (widget.gridOnly) return grid;
    if (widget.effectOnly) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.88),
            borderRadius: BorderRadius.circular(99)),
        child: effect);
    }
    return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [grid, const SizedBox(height: 4), effect]);
  }

}

class _TempLinePainter extends CustomPainter {
  final List<double> temps; final double lo, hi;
  const _TempLinePainter(this.temps, this.lo, this.hi);
  @override
  void paint(Canvas canvas, Size size) {
    if (temps.length < 2) return;
    final span = (hi - lo).abs() < 1 ? 1.0 : hi - lo;
    final paint = Paint()
      ..color = kGreen700 ..strokeWidth = 3
      ..style = PaintingStyle.stroke ..strokeCap = StrokeCap.round;
    final path = Path();
    for (var i = 0; i < temps.length; i++) {
      final x = size.width * i / (temps.length - 1);
      final y = size.height - 6 - (temps[i] - lo) / span * (size.height - 12);
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(path, paint);
  }
  @override
  bool shouldRepaint(_TempLinePainter old) => old.temps != temps;
}

/// Real-time weather dashboard (ℹ on the hero): every live value
/// in cards, auto-refreshing, magnetic field from the phone sensor.
class WeatherDashboardPage extends StatefulWidget {
  final AppData data;
  final LatLng? position;
  const WeatherDashboardPage(
      {super.key, required this.data, this.position});
  @override
  State<WeatherDashboardPage> createState() => _WeatherDashboardPageState();
}

class _WeatherDashboardPageState extends State<WeatherDashboardPage> {
  _WeatherData? _weather;
  double? _microTesla;
  Timer? _timer;
  StreamSubscription<MagnetometerEvent>? _magSub;
  DateTime _lastMagUi = DateTime.fromMillisecondsSinceEpoch(0);

  LatLng get _coords =>
      widget.position ?? const LatLng(campusLat, campusLng);

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(
        const Duration(minutes: 5), (_) => _load());
    try {
      _magSub = magnetometerEventStream(
              samplingPeriod: const Duration(milliseconds: 500))
          .listen((e) {
        final magnitude =
            math.sqrt(e.x * e.x + e.y * e.y + e.z * e.z);
        final now = DateTime.now();
        if (now.difference(_lastMagUi) <
            const Duration(milliseconds: 700)) {
          _microTesla = magnitude;
          return;
        }
        _lastMagUi = now;
        if (mounted) setState(() => _microTesla = magnitude);
      }, onError: (_) {});
    } catch (_) {}
  }

  @override
  void dispose() {
    _timer?.cancel();
    _magSub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final fresh = await fetchWeather(_coords);
    if (fresh != null && mounted) setState(() => _weather = fresh);
  }

  Widget _hourlyCard() {
    final hourly = _weather!.hourly;
    final temps = [for (final h in hourly) h.$2.toDouble()];
    final lo = temps.reduce(math.min), hi = temps.reduce(math.max);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFDCE8DC))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Hourly forecast',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final h in hourly)
              SizedBox(width: 58, child: Column(children: [
                Text(h.$1, style: const TextStyle(color: Colors.black54)),
                const SizedBox(height: 6),
                Icon(weatherIcon(h.$3), color: kGreen700),
                const SizedBox(height: 6),
                Text('${h.$2.round()}°',
                    style: const TextStyle(fontWeight: FontWeight.w800)),
              ])),
          ]),
        ),
        const SizedBox(height: 8),
        SizedBox(height: 56, width: double.infinity,
          child: CustomPaint(painter: _TempLinePainter(temps, lo, hi))),
      ]),
    );
  }

  Widget _dailyCard() {
    final daily = _weather!.daily;
    final lo = daily.map((d) => d.$3.toDouble()).reduce(math.min);
    final hi = daily.map((d) => d.$4.toDouble()).reduce(math.max);
    final span = (hi - lo).abs() < 1 ? 1.0 : hi - lo;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFDCE8DC))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('7-day forecast',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        for (final d in daily)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(children: [
              SizedBox(width: 52, child: Text(d.$1,
                  style: const TextStyle(fontWeight: FontWeight.w700))),
              Icon(weatherIcon(d.$2), color: kGreen700, size: 22),
              const SizedBox(width: 10),
              Text('${d.$3.round()}°',
                  style: const TextStyle(color: Colors.black54)),
              const SizedBox(width: 8),
              Expanded(child: LayoutBuilder(builder: (_, box) {
                final left = (d.$3 - lo) / span * box.maxWidth;
                final width =
                    math.max(14.0, (d.$4 - d.$3) / span * box.maxWidth);
                return Stack(children: [
                  Container(height: 8,
                      decoration: BoxDecoration(
                          color: const Color(0xFFE5E7EB),
                          borderRadius: BorderRadius.circular(99))),
                  Positioned(left: left, child: Container(
                      height: 8, width: width,
                      decoration: BoxDecoration(
                          gradient: const LinearGradient(colors: [
                            Color(0xFF7CC7FF), Color(0xFFFFB347)]),
                          borderRadius: BorderRadius.circular(99)))),
                ]);
              })),
              const SizedBox(width: 8),
              Text('${d.$4.round()}°',
                  style: const TextStyle(fontWeight: FontWeight.w800)),
            ]),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.data.l;
    final w = _weather?.v;
    String fmt(String key, int digits, String unit) =>
        w?[key] == null ? '--' : '${w![key]!.toStringAsFixed(digits)}$unit';
    final cards = <(IconData, String, String)>[
      (Icons.thermostat, l.t('weatherTemp'), fmt('temp', 1, ' °C')),
      (Icons.device_thermostat, l.t('feelsLike'), fmt('feels', 1, ' °C')),
      (Icons.water_drop, l.t('weatherHumidity'), fmt('humidity', 0, ' %')),
      (Icons.dew_point, l.t('dewPoint'), fmt('dew', 1, ' °C')),
      (Icons.air, l.t('weatherWind'), fmt('wind', 0, ' km/h')),
      (Icons.wind_power, l.t('windGust'), fmt('gust', 0, ' km/h')),
      (Icons.speed, l.t('pressure'), fmt('pressure', 0, ' hPa')),
      (Icons.cloud, l.t('cloudCover'), fmt('cloud', 0, ' %')),
      (Icons.umbrella, l.t('precipitation'), fmt('precip', 1, ' mm')),
      (Icons.wb_sunny, l.t('weatherUv'), fmt('uv', 1, '')),
      (Icons.masks, l.t('weatherAqi'), fmt('aqi', 0, '')),
      (Icons.blur_on, 'PM2.5', fmt('pm25', 1, ' μg/m³')),
      (Icons.blur_on, 'PM10', fmt('pm10', 1, ' μg/m³')),
      (Icons.factory, 'CO', fmt('co', 0, ' μg/m³')),
      (Icons.factory, 'NO₂', fmt('no2', 1, ' μg/m³')),
      (Icons.factory, 'O₃', fmt('o3', 1, ' μg/m³')),
      (Icons.factory, 'SO₂', fmt('so2', 1, ' μg/m³')),
      (
        Icons.explore,
        l.t('magneticField'),
        _microTesla == null
            ? '-- μT'
            : '${_microTesla!.toStringAsFixed(1)} μT'
      ),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(l.t('weatherDashboard'))),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Approved redesign (items 3-4): big temp hero,
            // warning pill, then hourly + 7-day chart sections.
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                    begin: Alignment.topLeft, end: Alignment.bottomRight,
                    colors: [Color(0xFF0E7A4A), Color(0xFF083B2A)]),
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Expanded(child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(fmt('temp', 0, '°'),
                            style: const TextStyle(color: Colors.white,
                                fontSize: 58, fontWeight: FontWeight.w800,
                                height: 1)),
                        Text('${l.t('feelsLike')} ${fmt('feels', 1, '°')}'
                            ' · Pabna · Live',
                            style: const TextStyle(color: Colors.white70)),
                      ],
                    )),
                    Icon(weatherIcon(w?['code']),
                        color: Colors.white, size: 64),
                  ]),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 9),
                    decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.18),
                        borderRadius: BorderRadius.circular(14)),
                    child: Row(children: [
                      const Icon(Icons.warning_amber,
                          color: Color(0xFFFDE68A), size: 20),
                      const SizedBox(width: 8),
                      Expanded(child: Text(l.t(weatherEffectKey(w)),
                          style: const TextStyle(color: Colors.white,
                              fontWeight: FontWeight.w700))),
                    ]),
                  ),
                ],
              ),
            ),
            if ((_weather?.hourly ?? const []).isNotEmpty) ...[
              const SizedBox(height: 14),
              _hourlyCard(),
            ],
            if ((_weather?.daily ?? const []).isNotEmpty) ...[
              const SizedBox(height: 14),
              _dailyCard(),
            ],
            const SizedBox(height: 14),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.55,
              children: [
                for (final (icon, label, value) in cards)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: const Color(0xFFDCE8DC)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(icon, color: kGreen700, size: 24),
                        const SizedBox(height: 6),
                        Text(value,
                            style: const TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.bold,
                                color: kGreen900)),
                        Text(label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 12.5, color: Colors.black54)),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            const Text(
                'Open-Meteo · Open-Meteo Air Quality (CC BY 4.0) · '
                'magnetic field: phone sensor',
                style: TextStyle(fontSize: 12, color: Colors.black54)),
          ],
        ),
      ),
    );
  }
}

class HomePage extends StatefulWidget {
  final AppData data;
  final VoidCallback onOpenMap;
  const HomePage({super.key, required this.data, required this.onOpenMap});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  LatLng? _myPos;
  StreamSubscription<Position>? _posSub;
  Set<String>? _floweringSpeciesIds; // iNaturalist current month

  @override
  void initState() {
    super.initState();
    _loadLocation();
    _loadFlowering();
  }

  @override
  void dispose() { _posSub?.cancel(); super.dispose(); }

  Future<void> _loadLocation() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) return;
      final last = await Geolocator.getLastKnownPosition();
      if (last != null && mounted) {
        setState(() => _myPos = LatLng(last.latitude, last.longitude));
      }
      _posSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium, distanceFilter: 15),
      ).listen((pos) {
        if (mounted) {
          setState(() => _myPos = LatLng(pos.latitude, pos.longitude));
        }
      }, onError: (_) {});
    } catch (_) {}
  }

  Future<void> _loadFlowering() async {
    final ids = <String>{};
    var anyData = false;
    final species = widget.data.species;
    for (var i = 0; i < species.length; i += 6) {
      final batch = species.skip(i).take(6);
      final counts = await Future.wait(batch.map(
          (sp) => PlantInfoService().floweringThisMonth(sp.scientificName)));
      var j = 0;
      for (final sp in batch) {
        final c = counts[j++];
        if (c != null) { anyData = true; if (c > 0) ids.add(sp.id); }
      }
    }
    if (mounted && anyData) setState(() => _floweringSpeciesIds = ids);
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final l = data.l;
    final month = DateTime.now().month;
    // Flowering now = iNaturalist Flowers data for this month;
    // seed months only until that data arrives / when offline.
    // Strict: only species iNaturalist shows flowering THIS month.
    // Until that data arrives (or offline with no cache) show none,
    // never out-of-season plants.
    final flowering = _floweringSpeciesIds == null
        ? <Plant>[]
        : data.plants
            .where((p) => _floweringSpeciesIds!.contains(p.speciesId))
            .toList();
    final origin = _myPos ?? const LatLng(campusLat, campusLng);
    final nearYou = [...data.plants]..sort((a, b) =>
        haversineMeters(origin.latitude, origin.longitude, a.lat, a.lng)
            .compareTo(haversineMeters(
                origin.latitude, origin.longitude, b.lat, b.lng)));
    final families =
        data.species.map((s) => s.family).toSet().length;
    final sourceText = switch (data.dataSource) {
      DataSource.online => l.t('liveData'),
      DataSource.cache => l.t('offlineCached'),
      DataSource.sampleOnly => l.t('noPlantsYet'),
    };
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text('Campus Flora Explorer',
                  maxLines: 1,
                  style: TextStyle(
                      fontSize: 16.5, fontWeight: FontWeight.bold)),
            ),
            Text(l.t('govtEdwardCollegePabna'),
                style:
                    const TextStyle(fontSize: 12, color: Colors.white70)),
          ],
        ),
        actions: [
          LangToggle(lang: data.lang, onChanged: data.onLangChange),
          NotificationBell(data: data),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: InkWell(
              onTap: () => Navigator.of(context).push(_SmoothRoute(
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
            // Hero card: campus photo background, green overlay,
            // college Bangla name fully visible (wraps, never cut),
            // liquid-glass stat cards overlapping the hero bottom.
            Stack(
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 64),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(26),
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: Image.asset(
                              'assets/images/welcome_bg.webp',
                              fit: BoxFit.cover),
                        ),
                        Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  kGreen900.withOpacity(0.62),
                                  kGreen800.withOpacity(0.82),
                                  kGreen900.withOpacity(0.94),
                                ],
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          right: -34,
                          top: -44,
                          child: CircleAvatar(
                              radius: 82,
                              backgroundColor:
                                  Colors.white.withOpacity(0.10)),
                        ),
                        Positioned(
                          right: 76,
                          bottom: -56,
                          child: CircleAvatar(
                              radius: 60,
                              backgroundColor:
                                  Colors.white.withOpacity(0.08)),
                        ),
                        Padding(
                          padding:
                              const EdgeInsets.fromLTRB(18, 14, 18, 46),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Text(l.t('exploreGreenCampus'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 19,
                                            height: 1.1,
                                            fontWeight: FontWeight.bold)),
                                    const SizedBox(height: 3),
                                    // College name once, in the
                                    // selected language only.
                                    Text(l.t('govtEdwardShort'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 14.5,
                                            height: 1.15,
                                            fontWeight: FontWeight.w700)),
                                    const SizedBox(height: 7),
                                    HeroWeatherLine(l: l, data: data, position: _myPos, gridOnly: true),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              Column(
                                children: [
                                  _heroIconBox(
                                    context,
                                    tooltip: l.t('developerInfo'),
                                    child: Image.asset(
                                        'assets/icon/app_icon_1024.png',
                                        width: 52, height: 52,
                                        fit: BoxFit.cover),
                                    onTap: () => Navigator.of(context).push(
                                        _SmoothRoute(
                                            builder: (_) =>
                                                DeveloperPage(data: data))),
                                  ),
                                  const SizedBox(height: 8),
                                  _heroIconBox(
                                    context,
                                    tooltip: l.t('collegeInfo'),
                                    child: Image.network(
                                      'https://thumb.wikimedia.org/wikipedia/commons/thumb/8/8e/Edward_College_Gate.jpg/500px-Edward_College_Gate.jpg',
                                      width: 52, height: 52,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => Container(
                                        width: 52, height: 52,
                                        color: Colors.white,
                                        child: const Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Icon(Icons.school,
                                                color: kGreen800, size: 24),
                                            Text('GEC',
                                                style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight:
                                                        FontWeight.w900,
                                                    color: kGreen800)),
                                          ],
                                        ),
                                      ),
                                    ),
                                    onTap: () => Navigator.of(context).push(
                                        _SmoothRoute(
                                            builder: (_) =>
                                                CollegeInfoPage(data: data))),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  left: 6,
                  right: 6,
                  bottom: 72,
                  child: HeroWeatherLine(
                      l: l, data: data, position: _myPos, effectOnly: true),
                ),
                Positioned(
                  left: 2,
                  right: 2,
                  bottom: 0,
                  child: Row(
                    children: [
                      _stat(context, '${data.species.length}',
                          l.t('species'),
                          () => Navigator.of(context).push(
                              _SmoothRoute(
                                  builder: (_) =>
                                      SpeciesListPage(data: data)))),
                      _stat(context, '${data.plants.length}',
                          l.t('plants'),
                          () => Navigator.of(context).push(
                              _SmoothRoute(
                                  builder: (_) => PlantListPage(
                                      data: data,
                                      title: l.t('plants'))))),
                      _stat(context, '$families', l.t('families'),
                          () => Navigator.of(context).push(
                              _SmoothRoute(
                                  builder: (_) =>
                                      FamilyListPage(data: data)))),
                      _stat(context, '${flowering.length}',
                          l.t('floweringNow'),
                          () => Navigator.of(context).push(
                              _SmoothRoute(
                                  builder: (_) => PlantListPage(
                                      data: data,
                                      title: l.t('floweringNow'),
                                      plantsOverride: flowering)))),
                    ],
                  ),
                ),
              ],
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
                  Chip(
                      label: Text(l
                          .t('waitingToSync')
                          .replaceAll('{count}', '${data.queuedCount}'))),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                    child: _treeButton(context,
                        icon: Icons.map,
                        label: l.t('exploreMap'),
                        colors: const [Color(0xFF16A34A), kGreen800],
                        onTap: widget.onOpenMap)),
                const SizedBox(width: 12),
                Expanded(
                    child: _treeButton(context,
                        icon: Icons.menu_book,
                        label: l.t('database'),
                        colors: const [kGreen800, kGreen900],
                        onTap: () => Navigator.of(context).push(
                            _SmoothRoute(
                                builder: (_) =>
                                    PlantListPage(data: data))))),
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
            ...nearYou.take(6).map((p) => _plantTile(context, p, origin)),
            const SizedBox(height: 70),
          ],
        ),
      ),
    );
  }

  Widget _heroIconBox(BuildContext context,
      {required Widget child,
      required String tooltip,
      required VoidCallback onTap}) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
                color: Colors.white.withOpacity(0.55), width: 1.5),
          ),
          child: ClipRRect(
              borderRadius: BorderRadius.circular(15), child: child),
        ),
      ),
    );
  }

  /// Tree-motif action button: green gradient, big soft tree
  /// watermark, white icon + label.
  Widget _treeButton(BuildContext context,
      {required IconData icon,
      required String label,
      required List<Color> colors,
      required VoidCallback onTap}) {
    return Material(
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(
          gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: colors),
        ),
        child: InkWell(
          onTap: onTap,
          child: Stack(
            children: [
              Positioned(
                right: -14,
                bottom: -22,
                child: Icon(Icons.park,
                    size: 92, color: Colors.white.withOpacity(0.20)),
              ),
              Positioned(
                right: 34,
                top: -18,
                child: Icon(Icons.eco,
                    size: 44, color: Colors.white.withOpacity(0.14)),
              ),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.22),
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(
                            color: Colors.white.withOpacity(0.45)),
                      ),
                      child: Icon(icon, color: Colors.white, size: 22),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(label,
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15.5,
                              fontWeight: FontWeight.bold,
                              height: 1.2)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Liquid-glass stat card: backdrop blur, translucent green
  /// tint and a light border, sitting over the hero/gradient.
  Widget _stat(BuildContext context, String value, String label,
          VoidCallback onTap) =>
      Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
              child: Material(
                color: const Color(0xA6DFF2E2),
                child: InkWell(
                  onTap: onTap,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        vertical: 10, horizontal: 2),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                          color: Colors.white.withOpacity(0.65)),
                    ),
                    child: Column(
                      children: [
                        Text(value,
                            style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.bold,
                                color: kGreen900)),
                        Text(label,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            style: const TextStyle(
                                fontSize: 10.5,
                                height: 1.15,
                                fontWeight: FontWeight.w600,
                                color: Colors.black87)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  Widget _plantCard(BuildContext context, Plant p, {double width = 170}) {
    final s = widget.data.speciesOf(p);
    return InkWell(
      onTap: () => Navigator.of(context).push(_SmoothRoute(
          builder: (_) => PlantDetailsPage(data: widget.data, plant: p))),
      child: Container(
        width: width,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SpeciesImage(
              species: s,
              lang: widget.data.lang,
              width: width,
              height: 68,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(18)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 7, 10, 8),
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
                    Text(widget.data.l.t('sampleData'),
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

  Widget _plantTile(BuildContext context, Plant p, LatLng origin) {
    final s = widget.data.speciesOf(p);
    final d = haversineMeters(
        origin.latitude, origin.longitude, p.lat, p.lng);
    return Card(
      child: ListTile(
        dense: true,
        visualDensity: VisualDensity.compact,
        leading: SpeciesImage(
            species: s, lang: widget.data.lang, width: 44, height: 44),
        title: Text('${s.englishName} · ${s.banglaName}'),
        subtitle: Text(
            '${widget.data.l.t(p.landmark)} · ${formatDistance(d)}${p.sample ? ' · ${widget.data.l.t('sampleData')}' : ''}'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(_SmoothRoute(
            builder: (_) => PlantDetailsPage(data: widget.data, plant: p))),
      ),
    );
  }
}

/// Approved observation photo for a plant (signed URL, cached so map
/// pins / cards / details do not re-sign on every rebuild; refreshed
/// before the 1-hour signed URL expires).
class PlantUserPhoto extends StatefulWidget {
  final AppData data;
  final Plant plant;
  final double? width;
  final double? height;
  final BorderRadius borderRadius;
  const PlantUserPhoto({
    super.key,
    required this.data,
    required this.plant,
    this.width,
    this.height,
    this.borderRadius = const BorderRadius.all(Radius.circular(14)),
  });

  static final Map<String, (Future<String?>, DateTime)> _cache = {};

  static Future<String?> urlFor(AppData data, String path) {
    final hit = _cache[path];
    if (hit != null &&
        DateTime.now().difference(hit.$2) < const Duration(minutes: 50)) {
      return hit.$1;
    }
    final future = data.repo.photoUrl(path);
    _cache[path] = (future, DateTime.now());
    return future;
  }

  @override
  State<PlantUserPhoto> createState() => _PlantUserPhotoState();
}

class _PlantUserPhotoState extends State<PlantUserPhoto> {
  Future<String?>? _future;

  String? get _path => widget.plant.allPhotoPaths.isEmpty
      ? null
      : widget.plant.allPhotoPaths.first;

  @override
  void initState() {
    super.initState();
    final path = _path;
    if (path != null) _future = PlantUserPhoto.urlFor(widget.data, path);
  }

  @override
  void didUpdateWidget(PlantUserPhoto old) {
    super.didUpdateWidget(old);
    if (old.plant.id != widget.plant.id) {
      final path = _path;
      _future =
          path == null ? null : PlantUserPhoto.urlFor(widget.data, path);
    }
  }

  Widget _fallback() => Container(
        width: widget.width,
        height: widget.height,
        color: kGreen100,
        child: const Center(
            child: Icon(Icons.photo_outlined, color: kGreen700, size: 26)),
      );

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: widget.borderRadius,
      child: SizedBox(
        width: widget.width,
        height: widget.height,
        child: _future == null
            ? _fallback()
            : FutureBuilder<String?>(
                future: _future,
                builder: (context, snap) {
                  final url = snap.data;
                  if (url == null || url.isEmpty) return _fallback();
                  return Image.network(
                    url,
                    width: widget.width,
                    height: widget.height,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => _fallback(),
                  );
                },
              ),
      ),
    );
  }
}

enum _MapType { standard, satellite, terrain }

class _RouteResult {
  final List<LatLng> points;
  final double distanceM;
  final double durationS;
  final bool fallback;
  final String nextTurn;
  const _RouteResult(this.points, this.distanceM, this.durationS, this.fallback, [this.nextTurn = '']);
}

class MapPage extends StatefulWidget {
  final AppData data;

  /// When set (e.g. navigate icon in Plant Database), the map
  /// opens with walking directions from my location to the
  /// nearest plant of this plant's species.
  final Plant? initialTarget;
  /// True: navigate to this exact plant (details page), not the
  /// nearest plant of its species (database navigate icon).
  final bool exactTarget;
  const MapPage(
      {super.key, required this.data, this.initialTarget,
      this.exactTarget = false});
  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> with TickerProviderStateMixin {
  final MapController _controller = MapController();
  final TextEditingController _search = TextEditingController();

  // Map type + labels, persisted so they survive tab switches
  // (MainShell recreates MapPage) and app restarts. This fixes the
  // old satellite toggle resetting to the default map.
  _MapType _mapType = _MapType.standard;
  bool _labels = true;

  String _filter = 'All';
  double _zoom = 17;
  AnimationController? _moveAnim;
  Plant? _selected;
  LatLng? _myPos;

  // Directions / navigation state.
  bool _navigating = false; // directions card + route shown
  bool _navActive = false; // Start pressed: GPS follow running
  bool _routeLoading = false;
  bool _routeFallback = false;
  bool _originIsGps = false;
  LatLng? _origin;
  String _originLabel = '';
  bool _customOrigin = false;
  List<LatLng> _routePoints = const [];
  double _routeDistanceM = 0;
  double _routeDurationS = 0;
  double? _remainingM;
  double? _remainingS;
  String _nextTurn = '';
  double _heading = 0;
  bool _headingKnown = false;
  StreamSubscription<MagnetometerEvent>? _navMagSub;
  StreamSubscription<AccelerometerEvent>? _navAccSub;
  List<double>? _accel;
  List<double>? _mag;
  double _mapRotation = 0;
  AnimationController? _rotateAnim;
  StreamSubscription<Position>? _posSub;
  bool _arrivedShown = false;
  DateTime _lastReroute = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _selected = widget.initialTarget;
    _navigating = widget.initialTarget != null;
    _loadMapPrefs();
    if (widget.initialTarget != null) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _initTarget());
    }
  }

  Future<void> _loadMapPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _mapType = switch (prefs.getString('map_type')) {
        'satellite' => _MapType.satellite,
        'terrain' => _MapType.terrain,
        _ => _MapType.standard,
      };
      _labels = prefs.getBool('map_labels') ?? true;
    });
  }

  Future<void> _saveMapPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('map_type', _mapType.name);
    await prefs.setBool('map_labels', _labels);
  }

  Future<void> _initTarget() async {
    final target = widget.initialTarget!;
    await _locate(move: false);
    if (!mounted) return;
    final origin = _myPos ?? const LatLng(campusLat, campusLng);
    if (widget.exactTarget) { await _startDirections(target); return; }
    final sameSpecies = widget.data.plants
        .where((p) => p.speciesId == target.speciesId)
        .toList();
    var nearest = target;
    var best = double.infinity;
    for (final p in sameSpecies) {
      final d = haversineMeters(
          origin.latitude, origin.longitude, p.lat, p.lng);
      if (d < best) {
        best = d;
        nearest = p;
      }
    }
    await _startDirections(nearest);
  }

  @override
  void dispose() {
    _posSub?.cancel();
    _moveAnim?.dispose();
    _rotateAnim?.dispose();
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
          p.landmark.toLowerCase().contains(q) ||
          const L(1).t(p.landmark).contains(q);
    }).toList();
  }

  Future<bool> _locate({bool move = true}) async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        if (mounted) {
          snack(context, widget.data.l.t('locationPermissionNeeded'));
        }
        return false;
      }
      final last = await Geolocator.getLastKnownPosition();
      if (last != null && mounted) {
        setState(() => _myPos = LatLng(last.latitude, last.longitude));
        if (move) _animatedMove(_myPos!, 17.5);
      }
      Position? pos;
      for (final settings in const [
        LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 12)),
        LocationSettings(accuracy: LocationAccuracy.medium, timeLimit: Duration(seconds: 10)),
        LocationSettings(accuracy: LocationAccuracy.low, timeLimit: Duration(seconds: 8)),
      ]) {
        try {
          pos = await Geolocator.getCurrentPosition(locationSettings: settings);
          break;
        } catch (_) {
          pos = null; // retry with a looser fix instead of failing
        }
      }
      if (!mounted) return last != null || pos != null;
      if (pos == null) {
        if (last == null && mounted) {
          snack(context, widget.data.l.t('couldNotGetGps'));
        }
        return last != null;
      }
      setState(() { _myPos = LatLng(pos!.latitude, pos.longitude); if (pos.heading > 0) { _heading = pos.heading; _headingKnown = true; } });
      if (move) _animatedMove(_myPos!, 17.5);
      return true;
    } catch (_) {
      if (mounted) snack(context, widget.data.l.t('couldNotGetGps'));
      return false;
    }
  }

  /// Smooth Google-Maps-like camera glide to a point.
  void _animatedMove(LatLng dest, double destZoom,
      {Duration duration = const Duration(milliseconds: 900)}) {
    final camera = _controller.camera;
    final latTween = Tween<double>(
        begin: camera.center.latitude, end: dest.latitude);
    final lngTween = Tween<double>(
        begin: camera.center.longitude, end: dest.longitude);
    final zoomTween = Tween<double>(begin: camera.zoom, end: destZoom);
    _moveAnim?.dispose();
    _moveAnim = AnimationController(vsync: this, duration: duration);
    final anim = CurvedAnimation(
        parent: _moveAnim!, curve: Curves.easeInOutCubic);
    anim.addListener(() {
      _controller.move(
          LatLng(latTween.evaluate(anim), lngTween.evaluate(anim)),
          zoomTween.evaluate(anim));
    });
    _moveAnim!.forward();
  }

  void _resetNorth() {
    final begin = _controller.camera.rotation;
    var delta = -begin % 360; if (delta > 180) delta -= 360;
    _rotateAnim?.dispose();
    _rotateAnim = AnimationController(vsync: this, duration: const Duration(milliseconds: 650));
    final anim = CurvedAnimation(parent: _rotateAnim!, curve: Curves.easeInOutCubic);
    anim.addListener(() => _controller.rotate(begin + delta * anim.value));
    _rotateAnim!.forward();
  }
  /// Smooth rotate to a target map rotation (shortest arc).
  void _rotateTo(double target) {
    final begin = _controller.camera.rotation;
    var delta = (target - begin) % 360;
    if (delta > 180) delta -= 360;
    if (delta < -180) delta += 360;
    if (delta.abs() < 1.5) return;
    _rotateAnim?.dispose();
    _rotateAnim = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 550));
    final anim = CurvedAnimation(
        parent: _rotateAnim!, curve: Curves.easeInOutCubic);
    anim.addListener(() => _controller.rotate(begin + delta * anim.value));
    _rotateAnim!.forward();
  }

  /// Bearing of the route ahead (lookahead ~20 m along the line).
  /// Rotating the map by -bearing keeps the line ALWAYS straight
  /// up in front of the phone, auto-turning at every corner
  /// (fix list 9 item 9) — works standing still too.
  double? _routeBearing() {
    if (_routePoints.length < 2) return null;
    var travelled = 0.0;
    var target = _routePoints.last;
    for (var i = 0; i < _routePoints.length - 1; i++) {
      final a = _routePoints[i], b = _routePoints[i + 1];
      travelled += haversineMeters(
          a.latitude, a.longitude, b.latitude, b.longitude);
      target = b;
      if (travelled >= 20) break;
    }
    final a = _routePoints.first;
    final y = math.sin((target.longitude - a.longitude) * math.pi / 180) *
        math.cos(target.latitude * math.pi / 180);
    final x = math.cos(a.latitude * math.pi / 180) *
            math.sin(target.latitude * math.pi / 180) -
        math.sin(a.latitude * math.pi / 180) *
            math.cos(target.latitude * math.pi / 180) *
            math.cos((target.longitude - a.longitude) * math.pi / 180);
    return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
  }

  /// Real compass heading (tilt-compensated accel + magnetometer)
  /// so heading updates when the phone turns in hand, not only
  /// while walking (GPS course alone stuck at 0° N).
  void _startCompass() {
    _navMagSub?.cancel();
    _navAccSub?.cancel();
    try {
      _navAccSub = accelerometerEventStream(
              samplingPeriod: const Duration(milliseconds: 200))
          .listen((e) { _accel = [e.x, e.y, e.z]; _compassUpdate(); },
              onError: (_) {});
      _navMagSub = magnetometerEventStream(
              samplingPeriod: const Duration(milliseconds: 200))
          .listen((e) { _mag = [e.x, e.y, e.z]; _compassUpdate(); },
              onError: (_) {});
    } catch (_) {}
  }

  void _compassUpdate() {
    final a = _accel, m = _mag;
    if (a == null || m == null || !_navActive) return;
    final norm = math.sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2]);
    if (norm < 1) return;
    final ax = a[0] / norm, ay = a[1] / norm, az = a[2] / norm;
    // East = mag x accel(up), North = up x East (Android formula).
    var ex = m[1] * az - m[2] * ay;
    var ey = m[2] * ax - m[0] * az;
    var ez = m[0] * ay - m[1] * ax;
    final eNorm = math.sqrt(ex * ex + ey * ey + ez * ez);
    if (eNorm < 0.1) return;
    ex /= eNorm; ey /= eNorm; ez /= eNorm;
    final nx = ay * ez - az * ey;
    final ny = az * ex - ax * ez;
    var azimuth = math.atan2(ey, ny) * 180 / math.pi;
    // ignore: unused_local_variable
    final _unused = nx;
    azimuth = (azimuth + 360) % 360;
    // Circular smoothing.
    final cur = _heading * math.pi / 180;
    final nxt = azimuth * math.pi / 180;
    final sx = math.cos(cur) * 0.8 + math.cos(nxt) * 0.2;
    final sy = math.sin(cur) * 0.8 + math.sin(nxt) * 0.2;
    final smoothed = (math.atan2(sy, sx) * 180 / math.pi + 360) % 360;
    if (mounted && (smoothed - _heading).abs() > 1) {
      setState(() { _heading = smoothed; _headingKnown = true; });
    }
  }

  void _stopCompass() {
    _navMagSub?.cancel(); _navMagSub = null;
    _navAccSub?.cancel(); _navAccSub = null;
  }

  String get _cardinal { const d=['N','NE','E','SE','S','SW','W','NW']; return d[((_heading+22.5)%360/45).floor()]; }

  // ---- Walking route (OSRM foot profile, key-less) ----

  Future<_RouteResult> _fetchRoute(LatLng origin, Plant dest) async {
    final target = LatLng(dest.lat, dest.lng);
    try {
      final uri = Uri.parse(
          'https://router.project-osrm.org/route/v1/foot/'
          '${origin.longitude},${origin.latitude};'
          '${dest.lng},${dest.lat}'
          '?overview=full&geometries=geojson&steps=true&alternatives=true');
      final res = await http.get(uri).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final m = Map<String, dynamic>.from(jsonDecode(res.body) as Map);
        final routes = (m['routes'] as List?) ?? const [];
        if (m['code'] == 'Ok' && routes.isNotEmpty) {
          // Shortest-distance route wins (item 22).
          final sorted = [...routes]..sort((a, b) =>
              ((a as Map)['distance'] as num? ?? double.infinity)
                  .compareTo(
                      (b as Map)['distance'] as num? ?? double.infinity));
          final route = Map<String, dynamic>.from(sorted.first as Map);
          final coords =
              ((route['geometry'] as Map?)?['coordinates'] as List?) ??
                  const [];
          final points = <LatLng>[origin];
          for (final c in coords) {
            final pair = c as List;
            points.add(LatLng(
                (pair[1] as num).toDouble(), (pair[0] as num).toDouble()));
          }
          points.add(target);
          if (points.length > 2) {
            var turn = '';
            try {
              final legs = route['legs'] as List;
              final steps = (legs.first as Map)['steps'] as List;
              for (final st in steps) {
                final m = (st as Map)['maneuver'] as Map?;
                final type = '${m?['type'] ?? ''} ${m?['modifier'] ?? ''}'.trim();
                if (type.isNotEmpty && !type.startsWith('depart')) { turn = type; break; }
              }
            } catch (_) {}
            final dist = (route['distance'] as num?)?.toDouble() ?? 0;
            // Walking time from distance (~4.5 km/h): OSRM foot
            // duration was unrealistic (1.5 km in 2 min).
            return _RouteResult(points, dist, dist / 1.25, false, turn);
          }
        }
      }
    } catch (_) {
      // Offline / no walking path mapped: labelled straight line.
    }
    final d = haversineMeters(
        origin.latitude, origin.longitude, dest.lat, dest.lng);
    return _RouteResult([origin, target], d, d / 1.25, true);
  }

  Future<void> _startDirections(Plant p,
      {LatLng? origin, String? originLabel, bool custom = false}) async {
    await _posSub?.cancel();
    _posSub = null;
    if (!mounted) return;
    setState(() {
      _selected = p;
      _navigating = true;
      _navActive = false; kNavigationActive.value = false;
      _routeLoading = true;
      _routePoints = const [];
      _remainingM = null;
      _remainingS = null;
    });
    if (origin == null) await _locate(move: false); // fresh fix, never stale
    if (!mounted || _selected?.id != p.id) return;
    // Directions always start from the user's current location
    // unless they explicitly changed the start (Google-style).
    final start = origin ?? _myPos ?? const LatLng(campusLat, campusLng);
    final route = await _fetchRoute(start, p);
    if (!mounted || _selected?.id != p.id) return;
    setState(() {
      _origin = start;
      _customOrigin = custom;
      _originIsGps = !custom && _myPos != null;
      _originLabel = originLabel ??
          widget.data.l.t(_originIsGps ? 'yourLocation' : 'campusCentre');
      _routePoints = route.points;
      _routeDistanceM = route.distanceM;
      _routeDurationS = route.durationS;
      _routeFallback = route.fallback;
      _remainingM = route.distanceM;
      _remainingS = route.durationS;
      _nextTurn = route.nextTurn;
      _routeLoading = false;
    });
    _fitRoute(route.points);
  }

  void _fitRoute(List<LatLng> points) {
    if (points.length < 2) return;
    try {
      _controller.fitCamera(CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(points),
        padding: const EdgeInsets.fromLTRB(44, 90, 44, 150),
      ));
    } catch (_) {
      // Map not laid out yet; the route is still drawn.
    }
  }

  /// Google-Maps-style start chooser: your location (default),
  /// campus centre, a landmark, or pick any point on the map.
  Future<void> _changeStart(Plant p) async {
    final l = widget.data.l;
    final choice = await showModalBottomSheet<(LatLng?, String, bool)>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
              leading: const Icon(Icons.my_location, color: Colors.blue),
              title: Text(l.t('yourLocation')),
              onTap: () => Navigator.of(context)
                  .pop((null, l.t('yourLocation'), false)),
            ),
            ListTile(
              leading: const Icon(Icons.school, color: kGreen700),
              title: Text(l.t('campusCentre')),
              onTap: () => Navigator.of(context).pop((
                    const LatLng(campusLat, campusLng),
                    l.t('campusCentre'), true)),
            ),
            ListTile(
              leading: const Icon(Icons.pin_drop, color: kGreen700),
              title: Text(l.t('pickStartOnMap')),
              onTap: () => Navigator.of(context)
                  .pop((const LatLng(0, 0), 'pick', true)),
            ),
          ]),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    var (point, label, custom) = choice;
    if (label == 'pick') {
      final picked = await Navigator.of(context).push<LatLng>(_SmoothRoute(
          builder: (_) => _PickMapPage(
              data: widget.data,
              initial: _origin ?? const LatLng(campusLat, campusLng))));
      if (picked == null || !mounted) return;
      point = picked;
      label = l.t('pickStartOnMap');
      custom = true;
    }
    await _startDirections(p, origin: point, originLabel: label, custom: custom);
  }

  Future<void> _beginNavigation() async {
    final dest = _selected;
    if (dest == null || _routeLoading) return;
    await _locate(move: false); // fresh current location at Start
    if (!mounted) return;
    if (_myPos == null) {
      snack(context, widget.data.l.t('couldNotGetGps'));
      return;
    }
    {
      // Always re-route from the fresh position so one end of the
      // line is exactly the user, the other exactly the plant.
      setState(() => _routeLoading = true);
      final route = await _fetchRoute(_myPos!, dest);
      if (!mounted || _selected?.id != dest.id) return;
      setState(() {
        _originIsGps = true;
        _customOrigin = false;
        _origin = _myPos;
        _originLabel = widget.data.l.t('yourLocation');
        _routePoints = route.points;
        _routeDistanceM = route.distanceM;
        _routeDurationS = route.durationS;
        _routeFallback = route.fallback;
        _remainingM = route.distanceM;
        _remainingS = route.durationS;
      _nextTurn = route.nextTurn;
        _routeLoading = false;
      });
    }
    await _posSub?.cancel();
    if (!mounted) return;
    setState(() {
      _navActive = true; kNavigationActive.value = true;
      _arrivedShown = false;
      _lastReroute = DateTime.now();
    });
    _startCompass();
    try {
      // Start: zoom to my location AND rotate so the route line
      // is straight ahead immediately (item 9).
      _animatedMove(_myPos!, 18.5,
          duration: const Duration(milliseconds: 800));
      final bearing = _routeBearing();
      if (bearing != null) _rotateTo(-bearing);
    } catch (_) {}
    _posSub = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 2,
      ),
    ).listen(
      _onNavPosition,
      onError: (_) {}, // transient GPS drop: keep last fix, stream recovers
    );
    // Immediate check in case we are already at the plant.
    final here = _myPos!;
    _onNavPosition(Position(
      latitude: here.latitude,
      longitude: here.longitude,
      timestamp: DateTime.now(),
      accuracy: 0,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    ));
  }

  double _routeArrowAngle() {
    if (_routePoints.length < 2) return 0;
    final a = _routePoints[_routePoints.length - 2];
    final b = _routePoints.last;
    final bearing = math.atan2(
        (b.longitude - a.longitude) *
            math.cos(a.latitude * math.pi / 180),
        b.latitude - a.latitude);
    // Icon points up; map rotation compensates so arrow stays
    // glued to the pin centre pointing along the route.
    return bearing + _mapRotation * math.pi / 180;
  }

  double _remainingAlongRoute(LatLng here, Plant dest) {
    if (_routePoints.length < 3 || _routeFallback) {
      return haversineMeters(
          here.latitude, here.longitude, dest.lat, dest.lng);
    }
    var nearest = 0;
    var best = double.infinity;
    for (var i = 0; i < _routePoints.length; i++) {
      final d = haversineMeters(here.latitude, here.longitude,
          _routePoints[i].latitude, _routePoints[i].longitude);
      if (d < best) {
        best = d;
        nearest = i;
      }
    }
    var remaining = best;
    for (var i = nearest; i < _routePoints.length - 1; i++) {
      remaining += haversineMeters(
          _routePoints[i].latitude,
          _routePoints[i].longitude,
          _routePoints[i + 1].latitude,
          _routePoints[i + 1].longitude);
    }
    return remaining;
  }

  void _onNavPosition(Position pos) {
    final dest = _selected;
    if (!mounted || dest == null || !_navActive) return;
    final here = LatLng(pos.latitude, pos.longitude);
    final toDest =
        haversineMeters(here.latitude, here.longitude, dest.lat, dest.lng);
    final remaining = _remainingAlongRoute(here, dest);
    setState(() {
      _myPos = here;
      _origin = here; // line end stays glued to the user
      if (pos.heading > 0 && pos.speed > 0.8) { _heading = pos.heading; _headingKnown = true; }
      _remainingM = remaining;
      _remainingS = remaining / 1.25;
      if (_routeFallback) {
        _routePoints = [here, LatLng(dest.lat, dest.lng)];
      } else if (_routePoints.length > 2) {
        // Trim walked part; display starts at the user.
        var nearest = 0;
        var best = double.infinity;
        for (var i = 0; i < _routePoints.length; i++) {
          final d = haversineMeters(here.latitude, here.longitude,
              _routePoints[i].latitude, _routePoints[i].longitude);
          if (d < best) { best = d; nearest = i; }
        }
        _routePoints = [here, ..._routePoints.skip(nearest + 1)];
        if (_routePoints.length < 2) {
          _routePoints = [here, LatLng(dest.lat, dest.lng)];
        }
      }
    });
    try {
      _animatedMove(here, math.max(_controller.camera.zoom, 18.5),
          duration: const Duration(milliseconds: 700));
      // Route-up: line always straight ahead; map auto-rotates
      // smoothly through each turn (item 9).
      final bearing = _routeBearing();
      if (bearing != null) _rotateTo(-bearing);
    } catch (_) {}
    if (toDest <= 5 && !_arrivedShown) {
      _arrivedShown = true;
      _finishNavigation(arrived: true);
      return;
    }
    // Off route (or fallback): re-route shortest, at most /12 s.
    if (_routePoints.length > 2 &&
        DateTime.now().difference(_lastReroute) >
            const Duration(seconds: 12)) {
      var nearest = double.infinity;
      for (final pt in _routePoints) {
        nearest = math.min(
            nearest,
            haversineMeters(here.latitude, here.longitude, pt.latitude,
                pt.longitude));
      }
      if (nearest > 30 || _routeFallback) {
        _lastReroute = DateTime.now();
        _reroute(here, dest);
      }
    }
  }

  Future<void> _reroute(LatLng here, Plant dest) async {
    final route = await _fetchRoute(here, dest);
    if (!mounted || !_navActive || _selected?.id != dest.id) return;
    setState(() {
      _routePoints = route.points;
      _routeDistanceM = route.distanceM;
      _routeDurationS = route.durationS;
      _routeFallback = route.fallback;
      _remainingM = route.distanceM;
      _remainingS = route.durationS;
      _nextTurn = route.nextTurn;
    });
  }

  void _stopActive() {
    _stopCompass();
    try { _resetNorth(); } catch (_) {}
    _posSub?.cancel();
    _posSub = null;
    kNavigationActive.value = false;
    if (mounted) setState(() => _navActive = false);
  }

  void _clearSelection() {
    _stopCompass();
    try { _resetNorth(); } catch (_) {}
    _posSub?.cancel();
    _posSub = null;
    setState(() {
      _selected = null;
      _navigating = false;
      _navActive = false; kNavigationActive.value = false;
      _routeLoading = false;
      _routePoints = const [];
      _remainingM = null;
      _remainingS = null;
    });
  }

  void _finishNavigation({required bool arrived}) {
    final dest = _selected;
    _stopCompass();
    try { _resetNorth(); } catch (_) {}
    _posSub?.cancel();
    _posSub = null;
    setState(() {
      _navActive = false; kNavigationActive.value = false;
      _navigating = false;
      _routeLoading = false;
      _routePoints = const [];
      _remainingM = null;
      _remainingS = null;
    });
    if (arrived && dest != null && mounted) {
      final l = widget.data.l;
      final s = widget.data.speciesOf(dest);
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          icon: const Icon(Icons.check_circle, color: kGreen700, size: 44),
          title: Text(l.t('arrivedTitle')),
          content: Text(l
              .t('arrivedBody')
              .replaceAll('{name}', '${s.englishName} · ${s.banglaName}')),
          actions: [
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: kGreen700),
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l.t('finished')),
            ),
          ],
        ),
      );
    }
  }

  // ---- Map type sheet (Google-Maps-like) ----

  void _showMapTypeSheet() {
    final l = widget.data.l;
    // Real campus tiles (z16) as previews.
    const options = <(_MapType, String, IconData, String)>[
      (
        _MapType.standard,
        'defaultMap',
        Icons.map,
        'https://tile.openstreetmap.org/16/49013/28262.png'
      ),
      (
        _MapType.satellite,
        'satellite',
        Icons.satellite_alt,
        'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/16/28262/49013'
      ),
      (
        _MapType.terrain,
        'terrain',
        Icons.terrain,
        'https://a.tile.opentopomap.org/16/49013/28262.png'
      ),
    ];
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l.t('mapType'),
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 14),
                Row(
                  children: [
                    for (final (type, labelKey, icon, thumb) in options)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () {
                              setState(() => _mapType = type);
                              setSheet(() {});
                              _saveMapPrefs();
                            },
                            child: Column(
                              children: [
                                Container(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: _mapType == type
                                          ? kGreen700
                                          : Colors.black26,
                                      width: _mapType == type ? 3 : 1,
                                    ),
                                  ),
                                  child: Stack(
                                    children: [
                                      ClipRRect(
                                        borderRadius:
                                            BorderRadius.circular(13),
                                        child: Image.network(
                                          thumb,
                                          height: 72,
                                          width: double.infinity,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) =>
                                              Container(
                                            height: 72,
                                            color: kGreen100,
                                            child: Icon(icon,
                                                color: kGreen700, size: 30),
                                          ),
                                        ),
                                      ),
                                      if (_mapType == type)
                                        const Positioned(
                                          right: 5,
                                          top: 5,
                                          child: CircleAvatar(
                                            radius: 11,
                                            backgroundColor: kGreen700,
                                            child: Icon(Icons.check,
                                                size: 14,
                                                color: Colors.white),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(l.t(labelKey),
                                    style: TextStyle(
                                        fontWeight: _mapType == type
                                            ? FontWeight.bold
                                            : FontWeight.normal,
                                        color: _mapType == type
                                            ? kGreen700
                                            : Colors.black87)),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.label_outline, color: kGreen700),
                  title: Text(l.t('labels')),
                  subtitle: Text(l.t('labelsDesc')),
                  value: _labels,
                  // The default map already carries its own labels.
                  onChanged: _mapType == _MapType.standard
                      ? null
                      : (v) {
                          setState(() => _labels = v);
                          setSheet(() {});
                          _saveMapPrefs();
                        },
                ),
                Text(l.t('mapCredits'),
                    style: const TextStyle(
                        fontSize: 10.5, color: Colors.black54)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  TileLayer _baseLayer() {
    const ua = 'com.tayhidofficial.campus_flora_explorer';
    return switch (_mapType) {
      _MapType.satellite => TileLayer(
          key: const ValueKey('satellite'),
          urlTemplate:
              'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
          userAgentPackageName: ua,
          maxNativeZoom: 18,
        ),
      _MapType.terrain => TileLayer(
          key: const ValueKey('terrain'),
          urlTemplate:
              'https://{s}.tile.opentopomap.org/{z}/{x}/{y}.png',
          subdomains: const ['a', 'b', 'c'],
          userAgentPackageName: ua,
          maxNativeZoom: 17,
        ),
      // CARTO Voyager: street/place labels built in (key-less
      // basemap tiles verified working; attribution below).
      _MapType.standard => TileLayer(
          key: const ValueKey('standard'),
          urlTemplate:
              cartoTile('rastertiles/voyager'),
          subdomains: const ['a', 'b', 'c', 'd'],
          userAgentPackageName: ua,
          maxNativeZoom: 19,
        ),
    };
  }

  String get _attribution => _mapType == _MapType.satellite ? 'Imagery © Esri · $mapAttribution' : _mapType == _MapType.terrain ? '© OpenTopoMap (CC-BY-SA) · $mapAttribution' : mapAttribution;

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final l = data.l;
    final visible = _visible;
    final origin = _myPos ?? const LatLng(campusLat, campusLng);
    return Scaffold(
      appBar: _navActive ? null : AppBar(
        title: Text(l.t('map')),
        actions: [
          LangToggle(lang: data.lang, onChanged: data.onLangChange),
          IconButton(
            icon: const Icon(Icons.layers),
            tooltip: l.t('mapType'),
            onPressed: _showMapTypeSheet,
          ),
        ],
      ),
      body: Stack(
        children: [
          FlutterMap(
            mapController: _controller,
            options: MapOptions(
              initialCenter: widget.initialTarget == null
                  ? const LatLng(campusLat, campusLng)
                  : LatLng(widget.initialTarget!.lat,
                      widget.initialTarget!.lng),
              initialZoom: 17,
              minZoom: 14,
              maxZoom: 19,
              onPositionChanged: (camera, _) {
                if ((camera.zoom - _zoom).abs() > 0.05 || (camera.rotation - _mapRotation).abs() > 0.5) {
                  setState(() { _zoom = camera.zoom; _mapRotation = camera.rotation; });
                }
              },
            ),
            children: [
              _baseLayer(),
              if (_labels && _mapType != _MapType.standard)
                TileLayer(
                  key: const ValueKey('labels'),
                  urlTemplate:
                      labelsTile,
                  subdomains: const ['a', 'b', 'c', 'd'],
                  userAgentPackageName:
                      'com.tayhidofficial.campus_flora_explorer',
                  maxNativeZoom: 19,
                ),
              if (_navigating && _routePoints.length > 1)
                PolylineLayer(polylines: [
                  Polyline(
                    points: _routePoints,
                    strokeWidth: 9,
                    color: Colors.white,
                  ),
                  Polyline(
                    points: _routePoints,
                    strokeWidth: 6,
                    color: Colors.blue.shade700,
                  ),
                ]),
              if (_navigating && _routePoints.length > 1 && _selected != null)
                MarkerLayer(markers: [
                  Marker(
                    point: LatLng(_selected!.lat, _selected!.lng),
                    width: 30,
                    height: 30,
                    child: IgnorePointer(
                      child: Transform.rotate(
                        angle: _routeArrowAngle(),
                        child: const Icon(Icons.arrow_drop_up,
                            size: 30, color: Colors.blue),
                      ),
                    ),
                  ),
                ]),
              MarkerLayer(
                markers: [
                  if (_myPos != null)
                    Marker(
                      point: _myPos!,
                      width: 22,
                      height: 22,
                      child: Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.blue.shade600,
                          border:
                              Border.all(color: Colors.white, width: 3),
                          boxShadow: const [
                            BoxShadow(color: Colors.black26, blurRadius: 4)
                          ],
                        ),
                      ),
                    ),
                  // Clear start marker (blue) while directions show.
                  if (_navigating && _origin != null)
                    Marker(
                      point: _origin!,
                      width: 150,
                      height: 56,
                      alignment: Alignment.bottomCenter,
                      child: IgnorePointer(
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                                color: Colors.blue.shade700,
                                borderRadius: BorderRadius.circular(99)),
                            child: Text(
                                _originLabel.isEmpty
                                    ? data.l.t('yourLocation')
                                    : _originLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800)),
                          ),
                          Container(
                            width: 18, height: 18,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.blue.shade600,
                              border: Border.all(
                                  color: Colors.white, width: 3),
                            ),
                          ),
                        ]),
                      ),
                    ),
                  ...visible.where((p) {
                    // Declutter: small plants appear as you zoom in.
                    if (_selected?.id == p.id) return true;
                    final h = p.heightM ??
                        switch (data.speciesOf(p).habit) {
                          'Tree' => 8.0,
                          'Shrub' || 'Climber' => 2.5,
                          _ => 0.5,
                        };
                    if (_zoom < 15.8) return h > 5;
                    if (_zoom < 16.8) return h >= 1;
                    return true;
                  }).map((p) {
                    final s = data.speciesOf(p);
                    final selected = _selected?.id == p.id;
                    final h = p.heightM ??
                        switch (s.habit) {
                          'Tree' => 8.0,
                          'Shrub' || 'Climber' => 2.5,
                          _ => 0.5,
                        };
                    // Pin head size follows plant height.
                    final pin = h > 5
                        ? 52.0
                        : h >= 1
                            ? 42.0
                            : 32.0;
                    final head = pin * 0.62;
                    // Same-location plants spread like flower petals:
                    // every pin tip stays on the shared location,
                    // heads rotate around it by 360/count.
                    final sameLoc = visible.where((q) =>
                        (q.lat * 100000).round() == (p.lat * 100000).round() &&
                        (q.lng * 100000).round() ==
                            (p.lng * 100000).round()).toList();
                    final petalIndex =
                        sameLoc.indexWhere((q) => q.id == p.id);
                    final petalAngle = sameLoc.length > 1
                        ? 2 * math.pi * petalIndex / sameLoc.length
                        : 0.0;
                    return Marker(
                      point: LatLng(p.lat, p.lng),
                      width: pin * 2.2,
                      height: pin + 4,
                      alignment: Alignment.bottomCenter,
                      child: GestureDetector(
                        onTap: () {
                          if (_selected?.id != p.id) {
                            _posSub?.cancel();
                            _posSub = null;
                            setState(() {
                              _selected = p;
                              _navigating = false;
                              _navActive = false; kNavigationActive.value = false;
                              _routeLoading = false;
                              _routePoints = const [];
                            });
                          }
                        },
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: Transform.rotate(
                            angle: petalAngle,
                            alignment: Alignment.bottomCenter,
                            child: SizedBox(
                              width: pin,
                              height: pin + 4,
                              child: Stack(
                                clipBehavior: Clip.none,
                                alignment: Alignment.topCenter,
                                children: [
                                  Icon(Icons.location_on,
                                color: selected
                                    ? Colors.blue.shade700
                                    : habitColor(s.habit),
                                size: pin),
                            Positioned(
                              top: pin * 0.10,
                              child: Container(
                                width: head,
                                height: head,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                      color: Colors.white, width: 2),
                                ),
                                child: Transform.rotate(
                                  angle: -petalAngle,
                                  child: p.isApproved &&
                                          p.allPhotoPaths.isNotEmpty
                                      ? PlantUserPhoto(
                                          data: data,
                                          plant: p,
                                          width: head,
                                          height: head,
                                          borderRadius:
                                              BorderRadius.circular(head / 2),
                                        )
                                      : SpeciesImage(
                                          species: s,
                                          lang: data.lang,
                                          width: head,
                                          height: head,
                                          borderRadius:
                                              BorderRadius.circular(head / 2),
                                        ),
                                ),
                              ),
                            ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ],
          ),
          if (_navActive) Positioned(top: 0, left: 0, right: 0, child: SafeArea(bottom: false, child: Container(
            margin: const EdgeInsets.all(10), padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: kGreen800, borderRadius: BorderRadius.circular(16), boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 8)]),
            child: Row(children: [const Icon(Icons.turn_right, color: Colors.white, size: 28), const SizedBox(width: 10),
              Expanded(child: Text(_nextTurn.isEmpty ? l.t('walkingRoute') : _nextTurn, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)))])))),
          if (!_navActive) Positioned(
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
            left: 6,
            bottom: 4,
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.white70,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(_attribution,
                  style:
                      const TextStyle(fontSize: 9, color: Colors.black87)),
            ),
          ),
          Positioned(right: 12, bottom: (_selected == null ? 86 : _navActive ? 92 : _navigating ? 205 : 150) + 62,
            child: Material(color: Colors.white, elevation: 3, borderRadius: BorderRadius.circular(24),
              child: InkWell(borderRadius: BorderRadius.circular(24), onTap: _resetNorth,
                child: SizedBox(width: 52, height: 52, child: Stack(alignment: Alignment.center, children: [
                  AnimatedRotation(turns: -_mapRotation / 360, duration: const Duration(milliseconds: 300), curve: Curves.easeOut,
                    child: const Icon(Icons.navigation, color: Colors.red, size: 24)),
                  const Positioned(top: 2, child: Text('N', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Colors.red))),
                  Positioned(bottom: 2, child: Text(_headingKnown ? '${_heading.round()}° $_cardinal' : '--°', style: const TextStyle(fontSize: 8.5, fontWeight: FontWeight.w700, color: kGreen800))),
                ]))))),
          Positioned(
            right: 12,
            bottom: _selected == null ? 86 : _navActive ? 92 : _navigating ? 205 : 150,
            child: FloatingActionButton.small(
              heroTag: 'locate',
              backgroundColor: Colors.white,
              foregroundColor: kGreen700,
              onPressed: () => _locate(),
              child: const Icon(Icons.my_location),
            ),
          ),
          if (_selected != null)
            Positioned(
              left: 12,
              right: 12,
              bottom: 10,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 350),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(
                            begin: const Offset(0, 0.08), end: Offset.zero)
                        .animate(animation),
                    child: child,
                  ),
                ),
                child: KeyedSubtree(
                  key: ValueKey(
                      '${_selected!.id}-${_navigating ? 'dir' : 'sel'}-${_navActive ? 'nav' : ''}'),
                  child: _navigating
                      ? _directionsCard(context, _selected!)
                      : _selectedCard(context, _selected!, origin),
                ),
              ),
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
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                if (p.isApproved && p.allPhotoPaths.isNotEmpty)
                  PlantUserPhoto(
                      data: data, plant: p, width: 52, height: 52)
                else
                  SpeciesImage(
                      species: s, lang: data.lang, width: 52, height: 52),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${s.englishName} · ${s.banglaName}',
                          style:
                              const TextStyle(fontWeight: FontWeight.bold)),
                      Text(
                          '${data.l.t(p.landmark)} · ${formatDistance(d)} · ${walkMinutes(d)} ${data.l.t('minWalk')}',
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
                  onPressed: _clearSelection,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                        backgroundColor: kGreen700),
                    onPressed: () => _startDirections(p),
                    icon: const Icon(Icons.navigation),
                    label: Text(data.l.t('navigate')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).push(
                        _SmoothRoute(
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

  Widget _directionsCard(BuildContext context, Plant p) {
    final data = widget.data;
    final l = data.l;
    final s = data.speciesOf(p);
    final minutes = math.max(1, (_routeDurationS / 60).round());
    if (_navActive) {
      final remainMin = math.max(1, ((_remainingS ?? _routeDurationS) / 60).round());
      return Card(elevation: 8, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(padding: const EdgeInsets.fromLTRB(14, 10, 10, 10), child: Row(children: [
          Container(padding: const EdgeInsets.all(9), decoration: BoxDecoration(color: kGreen800, borderRadius: BorderRadius.circular(12)),
            child: const Icon(Icons.turn_right, color: Colors.white, size: 22)),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(_nextTurn.isEmpty ? '${s.englishName} · ${s.banglaName}' : _nextTurn, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            Text('${formatDistance(_remainingM ?? _routeDistanceM)} · $remainMin ${l.t('minWalk')} · ${l.t('heading')} ${_headingKnown ? '${_heading.round()}° $_cardinal' : '--°'}',
              style: const TextStyle(color: kGreen700, fontWeight: FontWeight.w700, fontSize: 12.5)),
          ])),
          FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700, visualDensity: VisualDensity.compact),
            onPressed: _stopActive, icon: const Icon(Icons.stop, size: 17), label: Text(l.t('stopNavigation'))),
        ])));
    }
    return Card(
      elevation: 6,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(Icons.circle, size: 14, color: Colors.blue.shade600),
                const SizedBox(width: 10),
                Expanded(
                  child: InkWell(
                    onTap: () => _changeStart(p),
                    child: Row(children: [
                      Flexible(
                        child: Text(
                            _originLabel.isEmpty
                                ? l.t('yourLocation')
                                : _originLabel,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w600)),
                      ),
                      const SizedBox(width: 4),
                      const Icon(Icons.swap_vert, size: 18, color: kGreen700),
                    ]),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: _clearSelection,
                ),
              ],
            ),
            if (_customOrigin)
              Padding(
                padding: const EdgeInsets.only(left: 24, top: 2),
                child: Text(l.t('startPreviewNote'),
                    style: const TextStyle(
                        fontSize: 11.5, color: Colors.black54)),
              ),
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: Container(width: 2, height: 16, color: Colors.black26),
            ),
            Row(
              children: [
                Icon(Icons.location_on,
                    size: 20, color: habitColor(s.habit)),
                const SizedBox(width: 7),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${s.englishName} · ${s.banglaName}',
                          style: const TextStyle(
                              fontSize: 15, fontWeight: FontWeight.bold)),
                      Text(l.t(p.landmark),
                          style: const TextStyle(color: Colors.black54)),
                    ],
                  ),
                ),
              ],
            ),
            if (_navActive && _nextTurn.isNotEmpty)
              Container(width: double.infinity, margin: const EdgeInsets.only(top: 8), padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(color: kGreen800, borderRadius: BorderRadius.circular(10)),
                child: Row(children: [const Icon(Icons.turn_right, color: Colors.white, size: 18), const SizedBox(width: 8),
                  Expanded(child: Text(_nextTurn, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)))])),
            const Divider(height: 14),
            if (_routeLoading)
              Row(
                children: [
                  const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: kGreen700)),
                  const SizedBox(width: 10),
                  Text(l.t('calculatingRoute')),
                ],
              )
            else ...[
              Text(
                '${l.t('bestRoute')} · ${formatDistance(_routeDistanceM)} · $minutes ${l.t('minWalk')}',
                style: const TextStyle(
                    fontSize: 15, fontWeight: FontWeight.bold),
              ),
              Text(
                _routeFallback
                    ? l.t('straightLineGuide')
                    : l.t('walkingRoute'),
                style: TextStyle(
                    fontSize: 12,
                    color: _routeFallback
                        ? Colors.orange.shade900
                        : Colors.black54),
              ),
              if (_navActive && _remainingM != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    l
                        .t('remaining')
                        .replaceAll(
                            '{distance}', formatDistance(_remainingM!))
                        .replaceAll('{minutes}',
                            '${math.max(1, ((_remainingS ?? 0) / 60).round())}'),
                    style: const TextStyle(
                        color: kGreen700, fontWeight: FontWeight.w700),
                  ),
                ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                        backgroundColor:
                            _navActive ? Colors.red.shade700 : kGreen700),
                    onPressed: _routeLoading
                        ? null
                        : _navActive
                            ? _stopActive
                            : _beginNavigation,
                    icon: Icon(
                        _navActive ? Icons.stop : Icons.navigation),
                    label:
                        Text(l.t(_navActive ? 'stopNavigation' : 'start')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).push(
                        _SmoothRoute(
                            builder: (_) =>
                                PlantDetailsPage(data: data, plant: p))),
                    child: Text(l.t('details')),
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

class _SeasonalityPainter extends CustomPainter {
  final List<int> verifiable; final List<int> research; final List<String> months; final int currentMonth;
  const _SeasonalityPainter(this.verifiable, this.research, this.months, this.currentMonth, [this.selected]);
  final int? selected;
  @override void paint(Canvas canvas, Size size) {
    final maxV = [...verifiable, ...research].fold<int>(1, (a,b)=>b>a?b:a).toDouble();
    const left=42.0, right=8.0, top=8.0, bottom=24.0;
    final w=size.width-left-right, h=size.height-top-bottom;
    Offset pt(List<int> d,int i)=>Offset(left+w*i/11, top+h*(1-(i<d.length?d[i]:0)/maxV));
    final grid=Paint()..color=Colors.black12..strokeWidth=1;
    final tp=TextPainter(textDirection: TextDirection.ltr);
    for(var i=0;i<=4;i++){final y=top+h*i/4; canvas.drawLine(Offset(left,y),Offset(size.width-right,y),grid);
      tp.text=TextSpan(text:'${(maxV*(4-i)/4).round()}',style:const TextStyle(fontSize:10,color:Colors.black87,fontWeight:FontWeight.w700)); tp.layout(); tp.paint(canvas,Offset(left-tp.width-4,y-5));}
    void series(List<int> d, Color c, bool fill){
      if(d.isEmpty) return; final path=Path()..moveTo(pt(d,0).dx,pt(d,0).dy);
      for(var i=1;i<12;i++){final a=pt(d,i-1),b=pt(d,i); path.cubicTo((a.dx+b.dx)/2,a.dy,(a.dx+b.dx)/2,b.dy,b.dx,b.dy);}
      if(fill){final f=Path.from(path)..lineTo(left+w,top+h)..lineTo(left,top+h)..close();
        canvas.drawPath(f,Paint()..color=c.withValues(alpha:.35));}
      canvas.drawPath(path,Paint()..color=c..style=PaintingStyle.stroke..strokeWidth=2);
      for(var i=0;i<12;i++) canvas.drawCircle(pt(d,i),3,Paint()..color=c);
    }
    series(verifiable, Colors.grey.shade500, false);
    series(research, const Color(0xFF74AC00), true);
    final cx=left+w*(currentMonth-1)/11;
    canvas.drawLine(Offset(cx,top),Offset(cx,top+h),Paint()..color=Colors.deepOrange..strokeWidth=2);
    if(selected!=null){final sx=left+w*selected!/11; canvas.drawLine(Offset(sx,top),Offset(sx,top+h),Paint()..color=kGreen700..strokeWidth=2); canvas.drawCircle(pt(research,selected!),5,Paint()..color=kGreen700); canvas.drawCircle(pt(verifiable,selected!),5,Paint()..color=Colors.grey.shade700);}
    for(var i=0;i<12;i++){tp.text=TextSpan(text:months[i],style:TextStyle(fontSize:10,color:selected==i?kGreen800:Colors.black87,fontWeight:FontWeight.w800)); tp.layout(); tp.paint(canvas,Offset(left+w*i/11-tp.width/2,size.height-16));}
  }
  @override bool shouldRepaint(covariant _SeasonalityPainter o)=>o.verifiable!=verifiable||o.research!=research||o.selected!=selected;
}

/// Combined annotation graph (fix list 7 item 11): every value of
/// one chart (Sex / Flowers-Fruits / Leaves) as a different-coloured
/// line in ONE graph, legend below like Seasonality.
class _MultiSeriesPainter extends CustomPainter {
  final List<(List<int>, Color)> series;
  final List<String> months;
  final int currentMonth;
  final int? selected;
  const _MultiSeriesPainter(
      this.series, this.months, this.currentMonth, [this.selected]);
  @override
  void paint(Canvas canvas, Size size) {
    var maxV = 1.0;
    for (final (d, _) in series) {
      for (final v in d) {
        if (v > maxV) maxV = v.toDouble();
      }
    }
    const left = 42.0, right = 8.0, top = 8.0, bottom = 24.0;
    final w = size.width - left - right, h = size.height - top - bottom;
    Offset pt(List<int> d, int i) => Offset(
        left + w * i / 11, top + h * (1 - (i < d.length ? d[i] : 0) / maxV));
    final grid = Paint()
      ..color = Colors.black12
      ..strokeWidth = 1;
    final tp = TextPainter(textDirection: TextDirection.ltr);
    for (var i = 0; i <= 4; i++) {
      final y = top + h * i / 4;
      canvas.drawLine(Offset(left, y), Offset(size.width - right, y), grid);
      tp.text = TextSpan(
          text: '${(maxV * (4 - i) / 4).round()}',
          style: const TextStyle(
              fontSize: 10, color: Colors.black87, fontWeight: FontWeight.w700));
      tp.layout();
      tp.paint(canvas, Offset(left - tp.width - 4, y - 5));
    }
    for (final (d, c) in series) {
      if (d.isEmpty) continue;
      final path = Path()..moveTo(pt(d, 0).dx, pt(d, 0).dy);
      for (var i = 1; i < 12; i++) {
        final a = pt(d, i - 1), b = pt(d, i);
        path.cubicTo((a.dx + b.dx) / 2, a.dy, (a.dx + b.dx) / 2, b.dy, b.dx, b.dy);
      }
      final fill = Path.from(path)
        ..lineTo(left + w, top + h)
        ..lineTo(left, top + h)
        ..close();
      canvas.drawPath(fill, Paint()..color = c.withValues(alpha: .14));
      canvas.drawPath(
          path,
          Paint()
            ..color = c
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.4);
      for (var i = 0; i < 12; i++) {
        canvas.drawCircle(pt(d, i), 3, Paint()..color = c);
      }
    }
    final cx = left + w * (currentMonth - 1) / 11;
    canvas.drawLine(Offset(cx, top), Offset(cx, top + h),
        Paint()..color = Colors.deepOrange..strokeWidth = 2);
    if (selected != null) {
      final sx = left + w * selected! / 11;
      canvas.drawLine(Offset(sx, top), Offset(sx, top + h),
          Paint()..color = kGreen700..strokeWidth = 2);
      for (final (d, c) in series) {
        canvas.drawCircle(pt(d, selected!), 5, Paint()..color = c);
      }
    }
    for (var i = 0; i < 12; i++) {
      tp.text = TextSpan(
          text: months[i],
          style: TextStyle(
              fontSize: 10,
              color: selected == i ? kGreen800 : Colors.black87,
              fontWeight: FontWeight.w800));
      tp.layout();
      tp.paint(canvas, Offset(left + w * i / 11 - tp.width / 2, size.height - 16));
    }
  }

  @override
  bool shouldRepaint(covariant _MultiSeriesPainter o) =>
      o.series != series || o.selected != selected;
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

/// College information — Wikipedia infobox style (fix list 9
/// items 1-2). Parses the LIVE Wikipedia wikitext on every open,
/// so when Wikipedia changes, the app changes automatically:
/// infobox rows, departments, history, alumni, gallery.
class CollegeInfoPage extends StatefulWidget {
  final AppData data;
  const CollegeInfoPage({super.key, required this.data});
  @override
  State<CollegeInfoPage> createState() => _CollegeInfoPageState();
}

class _CollegeInfoPageState extends State<CollegeInfoPage> {
  bool _loading = true;
  String _name = 'Government Edward College, Pabna';
  String _nativeName = 'সরকারি এডওয়ার্ড কলেজ, পাবনা';
  List<(String, String)> _rows = [];
  List<String> _departments = [];
  List<String> _history = [];
  List<String> _alumni = [];
  List<String> _gallery = []; // file names
  String _intro = '';
  String _gateImage = '';
  String _logoImage = '';
  String _website = '';

  @override
  void initState() { super.initState(); _load(); }

  String _clean(String v) {
    var t = v;
    t = t.replaceAll(RegExp(r'<ref[^>]*>.*?</ref>', dotAll: true), '');
    t = t.replaceAll(RegExp(r'<ref[^>]*/>'), '');
    t = t.replaceAllMapped(
        RegExp(r'\{\{start date and age\s*\|\s*(\d{4})[^}]*\}\}'),
        (m) => '${m.group(1)}; ${DateTime.now().year - int.parse(m.group(1)!)} years ago');
    t = t.replaceAllMapped(RegExp(r'\{\{URL\|([^}|]+)[^}]*\}\}'),
        (m) => m.group(1)!.replaceAll('https://', '').replaceAll('http://', ''));
    t = t.replaceAll(RegExp(r'\{\{color box\|[^}]*\}\}'), '');
    t = t.replaceAll(RegExp(r'\{\{sup\|[^}]*\}\}'), '');
    t = t.replaceAllMapped(RegExp(r'\[\[File:[^|\]]+\|([^\]]*)\]\]'),
        (m) => '');
    t = t.replaceAllMapped(RegExp(r'\[\[([^|\]]+)\|([^\]]+)\]\]'),
        (m) => m.group(2)!);
    t = t.replaceAllMapped(RegExp(r'\[\[([^\]]+)\]\]'), (m) => m.group(1)!);
    t = t.replaceAll('\u0027\u0027\u0027', '').replaceAll('\u0027\u0027', '');
    t = t.replaceAll('<br>', '\n').replaceAll('<br/>', '\n');
    t = t.replaceAll(RegExp(r'\{\{[^}]*\}\}'), '');
    return t.trim();
  }

  Future<String> _imageUrl(String file) async {
    try {
      final uri = Uri.https('en.wikipedia.org', '/w/api.php', {
        'action': 'query', 'titles': 'File:$file',
        'prop': 'imageinfo', 'iiprop': 'url', 'iiurlwidth': '800',
        'format': 'json', 'formatversion': '2',
      });
      final r = await http.get(uri).timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) return '';
      final pages = jsonDecode(r.body)['query']['pages'] as List;
      final info = (pages.first['imageinfo'] as List?)?.first;
      return (info?['thumburl'] ?? info?['url'] ?? '').toString();
    } catch (_) { return ''; }
  }

  Future<void> _load() async {
    try {
      final uri = Uri.https('en.wikipedia.org', '/w/api.php', {
        'action': 'parse', 'page': 'Govt. Edward College, Pabna',
        'prop': 'wikitext', 'redirects': '1',
        'format': 'json', 'formatversion': '2',
      });
      final r = await http.get(uri,
          headers: {'User-Agent': 'CampusFloraExplorer/1.8 (educational)'})
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) throw Exception('wiki');
      final text = jsonDecode(r.body)['parse']['wikitext'] as String;
      // Infobox fields
      final fields = <String, String>{};
      final boxStart = text.indexOf('{{Infobox');
      if (boxStart >= 0) {
        var depth = 0, i = boxStart;
        for (; i < text.length - 1; i++) {
          if (text.substring(i, i + 2) == '{{') depth++;
          if (text.substring(i, i + 2) == '}}') {
            depth--;
            if (depth == 0) break;
          }
        }
        final box = text.substring(boxStart, i);
        for (final line in box.split('\n')) {
          final m = RegExp(r'^\s*\|\s*([a-z_]+)\s*=\s*(.*)$')
              .firstMatch(line);
          if (m != null) fields[m.group(1)!] = m.group(2)!.trim();
        }
      }
      String f(String k) => _clean(fields[k] ?? '');
      final rows = <(String, String)>[
        ('Type', f('type')),
        ('Established', f('established')),
        ('Founder', f('founders')),
        ('Academic affiliations', f('academic_affiliations')),
        ('Principal', f('principal')),
        ('Academic staff', f('academic_staff')),
        ('Administrative staff', f('administrative_staff')),
        ('Students', f('students')),
        ('Undergraduates', f('undergrad')),
        ('Postgraduates', f('postgrad')),
        ('Other students', f('other_students')),
        ('Location', [f('city'), f('state'), f('country')]
            .where((e) => e.isNotEmpty).join(', ')),
        ('Campus', f('campus')),
        ('Language', f('language')),
        ('Colours', f('colours')),
        ('Website', f('website')),
      ].where((e) => e.$2.isNotEmpty).toList();
      // Sections
      List<String> sectionLines(String name) {
        final m = RegExp('==\\s*$name\\s*==([\\s\\S]*?)(?=\\n==[^=]|\\\$)')
            .firstMatch(text);
        if (m == null) return [];
        return m.group(1)!.split('\n');
      }
      final departments = [
        for (final l in sectionLines('Departments'))
          if (l.trim().startsWith('*')) _clean(l.trim().substring(1))
      ].where((e) => e.isNotEmpty).toList();
      final history = [
        for (final l in sectionLines('History'))
          if (l.trim().isNotEmpty &&
              !l.trim().startsWith('[[File') &&
              !l.trim().startsWith('*'))
            _clean(l)
      ].where((e) => e.length > 20).toList();
      final alumni = [
        for (final l in sectionLines('Noble alumni'))
          if (l.trim().startsWith('*')) _clean(l.trim().substring(1))
      ].where((e) => e.isNotEmpty).toList();
      final gallery = <String>[];
      final gal = RegExp(r'<gallery>([\s\S]*?)</gallery>').firstMatch(text);
      if (gal != null) {
        for (final l in gal.group(1)!.split('\n')) {
          final name = l.split('|').first.trim();
          if (name.isNotEmpty) gallery.add(name.replaceAll('_', ' '));
        }
      }
      final introMatch = RegExp(r"\}\}\s*\n\u0027\u0027\u0027([\s\S]*?)\n==")
          .firstMatch(text);
      final gate = await _imageUrl(
          (fields['image'] ?? 'Edward College Gate.jpg').trim());
      final logoFile = RegExp(r'File:([^|\]]+)')
          .firstMatch(fields['logo'] ?? '')?.group(1)?.trim() ?? '';
      final logo = logoFile.isEmpty ? '' : await _imageUrl(logoFile);
      final galleryUrls = <String>[];
      for (final g in gallery.take(8)) {
        final u = await _imageUrl(g);
        if (u.isNotEmpty) galleryUrls.add(u);
      }
      if (!mounted) return;
      setState(() {
        _name = f('name').isEmpty ? _name : f('name');
        _nativeName =
            f('native_name').isEmpty ? _nativeName : f('native_name');
        _rows = rows;
        _departments = departments;
        _history = history;
        _alumni = alumni;
        _gallery = galleryUrls;
        _intro = _clean(introMatch?.group(1) ?? '');
        _gateImage = gate;
        _logoImage = logo;
        _website = f('website');
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _section(String title, Widget child) => ExpansionTile(
        title: Text(title,
            style: const TextStyle(
                fontSize: 20, fontWeight: FontWeight.w600)),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [child],
      );

  @override
  Widget build(BuildContext context) {
    final l = widget.data.l;
    return Scaffold(
      appBar: AppBar(title: Text(l.t('collegeInfo'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: kGreen700))
          : ListView(padding: const EdgeInsets.all(14), children: [
              Container(
                decoration: BoxDecoration(
                  color: const Color(0xFFF8F9FA),
                  border: Border.all(color: const Color(0xFFA2A9B1)),
                ),
                padding: const EdgeInsets.all(14),
                child: Column(children: [
                  Text(_name,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 21, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(_nativeName,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 16)),
                  const Divider(height: 22),
                  if (_gateImage.isNotEmpty)
                    Image.network(_gateImage,
                        height: 210, width: double.infinity,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox()),
                  const SizedBox(height: 8),
                  for (final (k, v) in _rows) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                                flex: 4,
                                child: Text(k,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15))),
                            Expanded(
                                flex: 5,
                                child: k == 'Website'
                                    ? InkWell(
                                        onTap: () => openLink(context,
                                            'https://$_website',
                                            lang: widget.data.lang),
                                        child: Text(v,
                                            style: const TextStyle(
                                                color: Color(0xFF3366CC),
                                                fontSize: 15)))
                                    : Text(v,
                                        style: const TextStyle(
                                            color: Color(0xFF3366CC),
                                            fontSize: 15))),
                          ]),
                    ),
                    const Divider(height: 1),
                  ],
                  if (_logoImage.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Image.network(_logoImage, height: 190,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => const SizedBox()),
                  ],
                ]),
              ),
              if (_intro.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Text(_intro,
                      style: const TextStyle(fontSize: 15.5, height: 1.55)),
                ),
              if (_departments.isNotEmpty)
                _section('Departments',
                    Column(crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final d in _departments)
                            Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 3),
                                child: Text('•  $d',
                                    style: const TextStyle(fontSize: 15))),
                        ])),
              if (_history.isNotEmpty)
                _section('History',
                    Column(crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final h in _history)
                            Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: Text(h,
                                    style: const TextStyle(
                                        fontSize: 15, height: 1.55))),
                        ])),
              if (_alumni.isNotEmpty)
                _section('Noble alumni',
                    Column(crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final a in _alumni)
                            Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 3),
                                child: Text('•  $a',
                                    style: const TextStyle(fontSize: 15))),
                        ])),
              if (_gallery.isNotEmpty)
                _section('Gallery',
                    GridView.count(
                      crossAxisCount: 2, shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      mainAxisSpacing: 8, crossAxisSpacing: 8,
                      children: [
                        for (final u in _gallery)
                          ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.network(u, fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) =>
                                      const SizedBox())),
                      ],
                    )),
              const SizedBox(height: 14),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                    backgroundColor: kGreen700,
                    minimumSize: const Size.fromHeight(50)),
                onPressed: () => openLink(
                    context,
                    'https://en.wikipedia.org/wiki/'
                    'Govt._Edward_College,_Pabna',
                    lang: widget.data.lang),
                icon: const Icon(Icons.public),
                label: Text(l.t('sourceWikipedia')),
              ),
              const SizedBox(height: 8),
              const Text(
                  'Live from Wikipedia — updates automatically when '
                  'the Wikipedia page changes.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: Colors.black54)),
            ]),
    );
  }
}

/// Suggestion details: compare the suggested species with your
/// plant — iNaturalist photo carousel + information — then select.
class SuggestionDetailsPage extends StatefulWidget {
  final AppData data;
  final String scientificName;
  final String family;
  final String englishName;
  final String imageUrl;
  final int? matchPercent;
  const SuggestionDetailsPage({
    super.key, required this.data, required this.scientificName,
    this.family = '', this.englishName = '', this.imageUrl = '',
    this.matchPercent,
  });
  @override
  State<SuggestionDetailsPage> createState() => _SuggestionDetailsPageState();
}

class _SuggestionDetailsPageState extends State<SuggestionDetailsPage> {
  PlantInfo? _info;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    PlantInfoService()
        .fetchInfo(scientificName: widget.scientificName,
            englishName: widget.englishName, banglaName: '',
            lang: widget.data.lang)
        .then((info) { if (mounted) setState(() => _info = info); });
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.data.l;
    final info = _info;
    final photos = <String>[
      if (widget.imageUrl.isNotEmpty) widget.imageUrl,
      ...?info?.inatPhotos.where((u) => u != widget.imageUrl),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(l.t('details'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (photos.isNotEmpty) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: SizedBox(
              height: 280,
              child: PageView.builder(
                itemCount: photos.length,
                onPageChanged: (i) => setState(() => _page = i),
                itemBuilder: (_, i) => Image.network(photos[i],
                    fit: BoxFit.cover, width: double.infinity,
                    errorBuilder: (_, __, ___) => Container(
                        color: kGreen100,
                        child: const Center(child: Icon(
                            Icons.photo_outlined, size: 44,
                            color: kGreen700)))),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < photos.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: i == _page ? 18 : 7, height: 7,
                decoration: BoxDecoration(
                  color: i == _page ? kGreen700 : Colors.black26,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
          ]),
          if (info != null && _page > 0 &&
              _page - 1 < info.inatPhotoCredits.length &&
              info.inatPhotoCredits[_page - 1].isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                  l.t('photoCredit').replaceAll(
                      '{credit}', info.inatPhotoCredits[_page - 1]),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 11.5, color: Colors.black54)),
            ),
        ],
        const SizedBox(height: 14),
        Text(
            widget.englishName.isNotEmpty
                ? widget.englishName
                : (info?.englishName ?? widget.scientificName),
            style: const TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
        Text(widget.scientificName,
            style: const TextStyle(
                fontStyle: FontStyle.italic,
                fontSize: 16, color: Colors.black54)),
        if (info != null && info.banglaName.isNotEmpty)
          Text(info.banglaName, style: const TextStyle(fontSize: 16)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (widget.matchPercent != null)
            Chip(avatar: const Icon(Icons.percent, size: 16),
                label: Text('${widget.matchPercent}% ${l.t('match')}')),
          if ((info?.gbifFamily ?? widget.family).isNotEmpty)
            Chip(label: Text('${l.t('family')}: '
                '${info?.gbifFamily.isNotEmpty == true ? info!.gbifFamily : widget.family}')),
          if (info != null && info.habit.isNotEmpty)
            Chip(label: Text('${l.t('habit')}: ${l.t(info.habit)}')),
        ]),
        const SizedBox(height: 14),
        if (info == null)
          const Center(child: CircularProgressIndicator(color: kGreen700))
        else if (info.wikiExtract.isNotEmpty)
          Text(info.wikiExtract,
              style: const TextStyle(fontSize: 15.5, height: 1.55)),
        const SizedBox(height: 22),
        FilledButton.icon(
          style: FilledButton.styleFrom(
              backgroundColor: kGreen700,
              padding: const EdgeInsets.symmetric(vertical: 15)),
          onPressed: () => Navigator.of(context).pop(true),
          icon: const Icon(Icons.check_circle),
          label: Text(l.t('selectThisSpecies')),
        ),
      ]),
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
  Phenology? _phenology;
  bool _loadingInfo = true;
  SpeciesStats? _stats;
  int _statsTab = 0;
  int? _statsMonth;
  int? _statsPoint;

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
    final stats = await PlantInfoService().fetchStats(s.scientificName);
    if (mounted) setState(() => _stats = stats);
    // Item 6: auto-fill flowering/fruiting from the same API data
    // "Flowering now" uses, so profile and dashboard agree.
    final phen = await PlantInfoService().fetchPhenology(s.scientificName);
    if (mounted && phen != null) setState(() => _phenology = phen);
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
          if (p.isRejected) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.red.shade50,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.red.shade200),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l.t('rejectionReason'),
                      style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Colors.red.shade800)),
                  const SizedBox(height: 4),
                  Text(p.reviewNote.isEmpty
                      ? l.t('noReasonGiven')
                      : p.reviewNote),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
          _photoCard(context, p, s),
          if (p.allPhotoPaths.length > 1) ...[
            const SizedBox(height: 12),
            PlantPhotoStrip(data: data, plant: p),
          ],
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
              child: Text('${s.englishName} · ${s.banglaName}',
                  style: const TextStyle(
                      fontSize: 24, fontWeight: FontWeight.bold)),
            ),
            IconButton(
              tooltip: l.t('navigate'),
              icon: const Icon(Icons.navigation, color: kGreen700, size: 28),
              onPressed: () => Navigator.of(context).push(_SmoothRoute(
                  builder: (_) => MapPage(
                      data: data, initialTarget: p, exactTarget: true))),
            ),
          ]),
          Text(s.scientificName,
              style: const TextStyle(
                  fontStyle: FontStyle.italic,
                  fontSize: 16,
                  color: Colors.black54)),
          if (_info != null && _info!.inatCommonName.isNotEmpty)
            Text(
                l
                    .t('inatCommonName')
                    .replaceAll('{name}', _info!.inatCommonName),
                style: const TextStyle(fontSize: 13, color: Colors.black54)),
          if (p.sample)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Chip(
                  label: Text(l.t('sampleData')),
                  backgroundColor: Colors.orange.shade100),
            ),
          const SizedBox(height: 14),
          _infoGrid(p, s, d),
          const SizedBox(height: 18),
          _taxonomyTree(s),
          const SizedBox(height: 18),
          _aboutSection(s),
          const SizedBox(height: 18),
          _usesSection(p, s),
          if (p.threats.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('${l.t('threats')}: ${l.t(p.threats)}',
                style: TextStyle(color: Colors.red.shade700)),
          ],
          if (p.creditLabel.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(p.creditLabel,
                style: const TextStyle(
                    color: kGreen700, fontWeight: FontWeight.w600)),
          ],
          const SizedBox(height: 20),
          _distributionSection(s),
          const SizedBox(height: 20),
          _statisticsSection(),
          const SizedBox(height: 20),
          Text(l.t('sourceLinks'),
              style: const TextStyle(
                  fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          _sourceGrid(context, s),
          const SizedBox(height: 22),
          if (data.isAdmin) ...[
            FilledButton.icon(
              style: FilledButton.styleFrom(
                  backgroundColor: Colors.red.shade700),
              onPressed: () async {
                final yes = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Text(l.t('deletePlant')),
                    content: Text(l.t('deletePlantConfirm')),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: Text(l.t('cancel'))),
                      FilledButton(
                          style: FilledButton.styleFrom(
                              backgroundColor: Colors.red.shade700),
                          onPressed: () => Navigator.pop(ctx, true),
                          child: Text(l.t('delete'))),
                    ],
                  ),
                );
                if (yes != true || !context.mounted) return;
                final ok = await data.repo.deletePlant(p);
                if (!context.mounted) return;
                snack(context,
                    l.t(ok ? 'plantDeleted' : 'couldNotSave'));
                if (ok) {
                  await data.onRefresh();
                  if (context.mounted) Navigator.of(context).pop();
                }
              },
              icon: const Icon(Icons.delete_outline),
              label: Text(l.t('deletePlant')),
            ),
            const SizedBox(height: 12),
          ],
          if (!p.sample && !p.isRejected)
            OutlinedButton.icon(
              onPressed: () async {
                if (!data.isSignedIn) {
                  await Navigator.of(context).push(_SmoothRoute(
                      builder: (_) => AuthPage(
                          data: data, onDone: data.onAuthChanged)));
                  return;
                }
                if (!context.mounted) return;
                await Navigator.of(context).push(_SmoothRoute(
                    builder: (_) => AddPlantPage(
                        data: data, editing: p, suggestEdit: true)));
                if (context.mounted) data.onRefresh();
              },
              icon: const Icon(Icons.flag_outlined),
              label: Text(l.t('report')),
            ),
          const SizedBox(height: 30),
        ],
      ),
    );
  }

  /// iNaturalist observation (distribution) map for the species.
  Widget _distributionSection(Species s) {
    final l = widget.data.l;
    final sci = Uri.encodeQueryComponent(s.scientificName);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l.t('distribution'),
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        Text(l.t('distributionExplain'),
            style: const TextStyle(fontSize: 12, color: Colors.black54)),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: SizedBox(
            height: 220,
            child: FlutterMap(
              options: const MapOptions(
                initialCenter: LatLng(23.7, 90.4),
                initialZoom: 3,
                minZoom: 2,
                maxZoom: 10,
                interactionOptions: InteractionOptions(
                    flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
              ),
              children: [
                TileLayer(
                  urlTemplate:
                      'https://server.arcgisonline.com/ArcGIS/rest/services/Canvas/World_Dark_Gray_Base/MapServer/tile/{z}/{y}/{x}',
                  subdomains: const ['a', 'b', 'c', 'd'],
                  userAgentPackageName:
                      'com.tayhidofficial.campus_flora_explorer',
                ),
                TileLayer(
                  urlTemplate:
                      'https://api.inaturalist.org/v1/grid/{z}/{x}/{y}.png?taxon_name=$sci',
                  userAgentPackageName:
                      'com.tayhidofficial.campus_flora_explorer',
                ),
              ],
            ),
          ),
        ),
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text('Esri · iNaturalist',
              style: TextStyle(fontSize: 9, color: Colors.black54)),
        ),
      ],
    );
  }

  /// Seasonality + annotation charts (only charts with data).
  Widget _statisticsSection() {
    final l = widget.data.l;
    final stats = _stats;
    if (stats == null) return const SizedBox.shrink();
    final monthNames = widget.data.lang == 1
        ? const ['জানু','ফেব্রু','মার্চ','এপ্রি','মে','জুন','জুলা','আগ','সেপ্টে','অক্টো','নভে','ডিসে']
        : const [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    final maxMonth =
        stats.seasonality.fold<int>(1, (a, b) => b > a ? b : a);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l.t('statistics'),
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        Text('${l.t('statsSource')}\n${l.t('statsExplain')}',
            style: const TextStyle(fontSize: 12, color: Colors.black54)),
        const SizedBox(height: 8),
        SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
          for (var i = 0; i <= stats.charts.length; i++)
            Padding(padding: const EdgeInsets.only(right: 14), child: InkWell(onTap: () => setState(() { _statsTab = i; _statsPoint = null; }),
              child: Container(padding: const EdgeInsets.only(bottom: 6), decoration: BoxDecoration(border: Border(bottom: BorderSide(color: _statsTab == i ? kGreen700 : Colors.transparent, width: 3))),
                child: Text(i == 0 ? l.t('seasonality').toUpperCase() : (widget.data.lang == 1 ? stats.charts[i-1].titleBn : stats.charts[i-1].titleEn).toUpperCase(),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _statsTab == i ? kGreen800 : Colors.black54))))),
        ])),
        const SizedBox(height: 12),
        if (_statsTab == 0) ...[
          LayoutBuilder(builder: (context, cons) {
            void pick(Offset pos) { final i = (((pos.dx - 42) / (cons.maxWidth - 50)) * 11).round().clamp(0, 11); setState(() => _statsMonth = i); }
            return Column(children: [
              GestureDetector(onTapDown: (d) => pick(d.localPosition), onHorizontalDragUpdate: (d) => pick(d.localPosition),
                child: SizedBox(height: 200, child: CustomPaint(size: Size.infinite,
                  painter: _SeasonalityPainter(stats.seasonality, stats.researchGrade, monthNames, DateTime.now().month, _statsMonth)))),
              if (_statsMonth != null) Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(color: kGreen100, borderRadius: BorderRadius.circular(10)),
                child: Text('${monthNames[_statsMonth!]} · ${l.t('verifiable')}: ${_statsMonth! < stats.seasonality.length ? stats.seasonality[_statsMonth!] : 0} · ${l.t('researchGrade')}: ${_statsMonth! < stats.researchGrade.length ? stats.researchGrade[_statsMonth!] : 0}',
                  style: const TextStyle(fontWeight: FontWeight.w700, color: kGreen800))),
            ]);
          }),
          const SizedBox(height: 6),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Container(width: 12, height: 12, color: Colors.grey.shade400), const SizedBox(width: 5), Text(l.t('verifiable')),
            const SizedBox(width: 18),
            Container(width: 12, height: 12, color: const Color(0xFF74AC00)), const SizedBox(width: 5), Text(l.t('researchGrade')),
          ]),
        ],
        if (_statsTab > 0 && _statsTab <= stats.charts.length)
          for (final chart in [stats.charts[_statsTab - 1]]) ...[
            const SizedBox(height: 10),
            Text(widget.data.lang == 1 ? chart.titleBn : chart.titleEn,
                style: const TextStyle(
                    fontWeight: FontWeight.w800, fontSize: 15)),
            const SizedBox(height: 4),
            // ONE graph, every value a different-coloured line,
            // legend below saying which colour is which value.
            LayoutBuilder(builder: (context, cons) {
              const palette = [
                Color(0xFF74AC00), Color(0xFFE56B9F), Color(0xFF2E7D9F),
                Color(0xFFEF6C00), Color(0xFF8E5BB5), Colors.grey,
              ];
              final colored = <(String, int, List<int>, Color)>[
                for (var i = 0; i < chart.bars.length; i++)
                  (
                    chart.bars[i].$1,
                    chart.bars[i].$2,
                    chart.monthly[chart.bars[i].$1] ??
                        List<int>.filled(12, 0),
                    palette[i % palette.length],
                  )
              ];
              void pick(Offset pos) {
                final i = (((pos.dx - 42) / (cons.maxWidth - 50)) * 11)
                    .round().clamp(0, 11);
                setState(() => _statsPoint = i);
              }
              return Column(children: [
                GestureDetector(
                  onTapDown: (d) => pick(d.localPosition),
                  onHorizontalDragUpdate: (d) => pick(d.localPosition),
                  child: SizedBox(
                    height: 190,
                    child: CustomPaint(
                      size: Size.infinite,
                      painter: _MultiSeriesPainter(
                          [for (final c in colored) (c.$3, c.$4)],
                          monthNames, DateTime.now().month, _statsPoint),
                    ),
                  ),
                ),
                if (_statsPoint != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                        color: kGreen100,
                        borderRadius: BorderRadius.circular(10)),
                    child: Text(
                        '${monthNames[_statsPoint!]} · ' +
                            colored
                                .map((c) =>
                                    '${l.t(c.$1)}: ${_statsPoint! < c.$3.length ? c.$3[_statsPoint!] : 0}')
                                .join(' · '),
                        style: const TextStyle(
                            fontWeight: FontWeight.w800, color: kGreen800)),
                  ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 16,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final c in colored)
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        Container(width: 16, height: 4, color: c.$4),
                        const SizedBox(width: 5),
                        Text('${l.t(c.$1)} (${c.$2})',
                            style: const TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 12.5)),
                      ]),
                  ],
                ),
              ]);
            }),
          ],
      ],
    );
  }

  /// 50/50 photo card: left the contributor's (approved observation)
  /// photo, right the iNaturalist reference photo, each labelled
  /// with its credit.
  Widget _photoCard(BuildContext context, Plant p, Species s) {
    final data = widget.data;
    final l = data.l;
    final info = _info;
    return Card(
      elevation: 3,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AspectRatio(
                  aspectRatio: 0.82,
                  child: p.allPhotoPaths.isNotEmpty
                      ? PlantUserPhoto(
                          data: data,
                          plant: p,
                          width: double.infinity,
                          height: 190,
                          borderRadius: BorderRadius.zero,
                        )
                      : Container(
                          color: kGreen100,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.photo_outlined,
                                  color: kGreen700, size: 34),
                              const SizedBox(height: 6),
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 8),
                                child: Text(l.t('noContributorPhoto'),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                        fontSize: 12, color: Colors.black54)),
                              ),
                            ],
                          ),
                        ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 7, 6, 9),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(l.t('contributorPhoto'),
                          style: const TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.bold)),
                      Text(
                        p.contributorName.isEmpty
                            ? l.t('sampleData')
                            : p.creditLabel,
                        style: const TextStyle(
                            fontSize: 11, color: Colors.black54),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Container(width: 1, color: Colors.white),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AspectRatio(
                  aspectRatio: 0.82,
                  child: _loadingInfo
                      ? Container(
                          color: kGreen100,
                          child: const Center(
                              child: CircularProgressIndicator(
                                  color: kGreen700)),
                        )
                      : (info != null && info.inatPhotoUrl.isNotEmpty)
                          ? Image.network(
                              info.inatPhotoUrl,
                              width: double.infinity, height: double.infinity,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Container(
                                color: kGreen100,
                                child: const Center(
                                    child: Icon(Icons.photo_outlined,
                                        color: kGreen700, size: 34)),
                              ),
                            )
                          : Container(
                              color: kGreen100,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.photo_outlined,
                                      color: kGreen700, size: 34),
                                  const SizedBox(height: 6),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8),
                                    child: Text(l.t('noReferencePhoto'),
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                            fontSize: 12,
                                            color: Colors.black54)),
                                  ),
                                ],
                              ),
                            ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 7, 6, 9),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(l.t('referencePhoto'),
                          style: const TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.bold)),
                      Text(
                        (info != null && info.inatPhotoCredit.isNotEmpty)
                            ? l.t('photoCredit').replaceAll(
                                '{credit}', info.inatPhotoCredit)
                            : 'iNaturalist',
                        style: const TextStyle(
                            fontSize: 11, color: Colors.black54),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoGrid(Plant p, Species s, double d) {
    final l = widget.data.l;
    const palette = [Color(0xFFE3F2E2), Color(0xFFFFF3D6), Color(0xFFE1F0FF), Color(0xFFFFE6EC), Color(0xFFEDE7FF), Color(0xFFE0F5F1), Color(0xFFFFEEDD), Color(0xFFE8F6DF)];
    final tiles = <(IconData, String, String)>[
      (Icons.account_tree_outlined, l.t('family'), s.family),
      (Icons.eco_outlined, l.t('habit'), l.t(s.habit)),
      (Icons.local_florist_outlined, l.t('floweringSeason'),
          s.floweringMonths.isNotEmpty
              ? s.floweringLabel
              : Species.monthRangeLabel(
                  _phenology?.floweringMonths ?? const [])),
      (Icons.spa_outlined, l.t('fruiting'),
          (s.fruiting.isNotEmpty && s.fruiting != '—')
              ? s.fruiting
              : Species.monthRangeLabel(
                  _phenology?.fruitingMonths ?? const [])),
      (Icons.public_outlined, l.t('origin'),
          s.native ? l.t('native') : l.t('introduced')),
      (Icons.place_outlined, l.t('location'), l.t(p.landmark)),
      (Icons.directions_walk_outlined, l.t('distance'),
          '${formatDistance(d)} · ${walkMinutes(d)} ${l.t('min')}'),
      (Icons.favorite_border, l.t('condition'), l.t(p.condition)),
      if (p.quantityUncountable)
        (Icons.numbers_outlined, l.t('quantity'), l.t('manyUncountable'))
      else if (p.quantity != null)
        (Icons.numbers_outlined, l.t('quantity'), '${p.quantity}'),
      if (p.localName.isNotEmpty)
        (Icons.label_outline, l.t('localName'), p.localName),
    ];
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: tiles.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 2.25,
      ),
      itemBuilder: (context, i) {
        final (icon, label, value) = tiles[i];
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: palette[i % palette.length],
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Icon(icon, color: kGreen700, size: 22),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label,
                        style: const TextStyle(
                            fontSize: 11.5, color: Colors.black54),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    Text(value,
                        style: const TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w700),
                        maxLines: 2,
                        overflow: TextOverflow.visible),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Kingdom -> Species tree from GBIF classification, falling back
  /// to the local family/genus/species when GBIF has no match.
  Widget _taxonomyTree(Species s) {
    final l = widget.data.l;
    final info = _info;
    final genusFallback = s.scientificName.trim().split(' ').first;
    final ranks = <(String, String, bool)>[
      (l.t('kingdom'), info?.gbifKingdom ?? '', false),
      (l.t('phylum'), info?.gbifPhylum ?? '', false),
      (l.t('classRank'), info?.gbifClass ?? '', false),
      (l.t('orderRank'), info?.gbifOrder ?? '', false),
      (
        l.t('family'),
        (info != null && info.gbifFamily.isNotEmpty)
            ? info.gbifFamily
            : s.family,
        false
      ),
      (
        l.t('genus'),
        (info != null && info.gbifGenus.isNotEmpty)
            ? info.gbifGenus
            : genusFallback,
        true
      ),
      (
        l.t('species'),
        (info != null && info.gbifSpecies.isNotEmpty)
            ? info.gbifSpecies
            : s.scientificName,
        true
      ),
    ].where((r) => r.$2.trim().isNotEmpty && r.$2.trim() != '—').toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(l.t('taxonomy'),
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.bold)),
            ),
            if (_loadingInfo)
              const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: kGreen700))
            else if (info != null && info.gbifKingdom.isNotEmpty)
              Text(l.t('taxonomySource'),
                  style:
                      const TextStyle(fontSize: 11.5, color: Colors.black54)),
          ],
        ),
        const SizedBox(height: 8),
        Card(
          elevation: 0,
          color: kGreen100.withValues(alpha: 0.45),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Column(
              children: [
                for (var i = 0; i < ranks.length; i++)
                  Padding(
                    padding: EdgeInsets.only(
                        left: i * 16.0, top: 4, bottom: 4),
                    child: Row(
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: i == ranks.length - 1
                                ? kGreen700
                                : Colors.white,
                            border:
                                Border.all(color: kGreen700, width: 1.6),
                          ),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(
                          width: 78,
                          child: Text(ranks[i].$1,
                              style: const TextStyle(
                                  fontSize: 12.5, color: Colors.black54)),
                        ),
                        Expanded(
                          child: Text(
                            ranks[i].$2,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: i == ranks.length - 1
                                  ? FontWeight.bold
                                  : FontWeight.w600,
                              fontStyle: ranks[i].$3
                                  ? FontStyle.italic
                                  : FontStyle.normal,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Full Wikipedia intro (or local description) with the species,
  /// family and key botanical terms highlighted.
  Widget _aboutSection(Species s) {
    final l = widget.data.l;
    final info = _info;
    final text = (info != null && info.wikiExtract.isNotEmpty)
        ? info.wikiExtract
        : s.description;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l.t('aboutPlant'),
            style:
                const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        if (_loadingInfo)
          const LinearProgressIndicator(color: kGreen700)
        else if (text.isEmpty)
          Text(l.t('onlineInfoFailed'))
        else
          Text.rich(
            _highlighted(text, s),
            style: const TextStyle(fontSize: 15, height: 1.5),
          ),
      ],
    );
  }

  TextSpan _highlighted(String text, Species s) {
    final info = _info;
    final terms = <String>{
      s.scientificName,
      s.englishName,
      s.banglaName,
      s.family,
      if (info != null) info.gbifFamily,
      if (info != null) info.gbifGenus,
      if (info != null) info.inatCommonName,
      ...s.scientificName.trim().split(' '),
      'medicinal', 'evergreen', 'deciduous', 'endemic', 'native',
      'flowering', 'fruit', 'flower', 'tree', 'shrub', 'herb', 'climber',
      'ঔষধি', 'চিরসবুজ', 'ফুল', 'ফল', 'গাছ', 'গুল্ম', 'লতা',
    }.where((t) => t.trim().length >= 3).toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    final lower = text.toLowerCase();
    final spans = <TextSpan>[];
    var i = 0;
    while (i < text.length) {
      String? hit;
      for (final term in terms) {
        final t = term.trim();
        if (t.isEmpty || i + t.length > text.length) continue;
        if (lower.substring(i, i + t.length) != t.toLowerCase()) continue;
        bool isLetter(int at) =>
            at >= 0 &&
            at < text.length &&
            RegExp(r'[A-Za-z]').hasMatch(text[at]);
        if (RegExp(r'^[A-Za-z]').hasMatch(t) && isLetter(i - 1)) continue;
        if (RegExp(r'[A-Za-z]$').hasMatch(t) && isLetter(i + t.length)) {
          continue;
        }
        hit = t;
        break;
      }
      if (hit == null) {
        // Consume up to the next possible term start.
        var next = text.length;
        for (final term in terms) {
          final idx = lower.indexOf(term.trim().toLowerCase(), i + 1);
          if (idx != -1 && idx < next) next = idx;
        }
        spans.add(TextSpan(text: text.substring(i, next)));
        i = next;
      } else {
        spans.add(TextSpan(
          text: text.substring(i, i + hit.length),
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            color: kGreen900,
            backgroundColor: kGreen100,
          ),
        ));
        i += hit.length;
      }
    }
    return TextSpan(children: spans);
  }

  Widget _usesSection(Plant p, Species s) {
    final l = widget.data.l;
    final info = _info;
    final uses = (info != null && info.wikiUses.isNotEmpty)
        ? info.wikiUses
        : s.uses;
    final features = (info != null && info.wikiFeatures.isNotEmpty)
        ? info.wikiFeatures
        : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l.t('usesSpecial'),
            style:
                const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Card(
          elevation: 0,
          color: Colors.amber.shade50,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (uses.isNotEmpty) ...[
                  Text(l.t('uses'),
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, color: kGreen800)),
                  const SizedBox(height: 4),
                  Text.rich(_highlighted(uses, s),
                      style: const TextStyle(fontSize: 14.5, height: 1.45)),
                  const SizedBox(height: 12),
                ],
                Text(l.t('specialFeatures'),
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, color: kGreen800)),
                const SizedBox(height: 4),
                if (features.isNotEmpty)
                  Text.rich(_highlighted(features, s),
                      style: const TextStyle(fontSize: 14.5, height: 1.45))
                else
                  Text(
                    '${l.t(s.habit)} · ${l.t('floweringSeason')}: '
                    '${s.floweringLabel} · ${l.t('fruiting')}: ${s.fruiting} · '
                    '${s.native ? l.t('native') : l.t('introduced')}'
                    '${p.notes.isEmpty ? '' : '\n${l.t('notes')}: ${p.notes}'}',
                    style: const TextStyle(fontSize: 14.5, height: 1.45),
                  ),
                if (features.isNotEmpty && p.notes.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('${l.t('notes')}: ${p.notes}',
                      style: const TextStyle(fontSize: 14.5, height: 1.45)),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// 2x2 source grid; search-link fallbacks keep every tile real
  /// even when a direct taxon page was not resolved.
  Widget _sourceGrid(BuildContext context, Species s) {
    final info = _info;
    final sci = Uri.encodeQueryComponent(s.scientificName.trim());
    final wikiLang = widget.data.lang == 1 ? 'bn' : 'en';
    final sources = <(IconData, String, String, String)>[
      (
        Icons.menu_book,
        'Wikipedia',
        'wikipedia.org',
        (info != null && info.wikiUrl.isNotEmpty)
            ? info.wikiUrl
            : 'https://$wikiLang.wikipedia.org/wiki/Special:Search?search=$sci'
      ),
      (
        Icons.local_florist,
        'POWO (Kew)',
        'powo.science.kew.org',
        (info != null && info.powoUrl.isNotEmpty)
            ? info.powoUrl
            : 'https://powo.science.kew.org/results?q=$sci'
      ),
      (
        Icons.photo_camera,
        'iNaturalist',
        'inaturalist.org',
        (info != null && info.inatUrl.isNotEmpty)
            ? info.inatUrl
            : 'https://www.inaturalist.org/taxa/search?q=$sci'
      ),
      (
        Icons.account_tree,
        'GBIF',
        'gbif.org',
        (info != null && info.gbifUrl.isNotEmpty)
            ? info.gbifUrl
            : 'https://www.gbif.org/species/search?q=$sci'
      ),
    ];
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: sources.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 2.7,
      ),
      itemBuilder: (context, i) {
        final (icon, name, domain, url) = sources[i];
        return InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => openLink(context, url, lang: widget.data.lang),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              border: Border.all(color: kGreen700.withValues(alpha: 0.45)),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 17,
                  backgroundColor: kGreen100,
                  child: Icon(icon, color: kGreen700, size: 19),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name,
                          style: const TextStyle(
                              fontSize: 13.5, fontWeight: FontWeight.bold),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                      Text(domain,
                          style: const TextStyle(
                              fontSize: 10.5, color: Colors.black54),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
                const Icon(Icons.open_in_new, size: 15, color: kGreen700),
              ],
            ),
          ),
        );
      },
    );
  }
}

Future<bool> showReportDialog(
    BuildContext context, AppData data, Plant plant) async {
  final s = data.speciesOf(plant);
  var type = '';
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
              Text('${s.englishName} · ${data.l.t(plant.landmark)}'),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: type,
                decoration:
                    InputDecoration(label: requiredLabel('${data.l.t('type')} *')),
                items: const [
                  '', 'Suggest edit',
                  'Wrong location',
                  'Wrong identification',
                  'Plant removed',
                  'Plant damaged',
                  'Other'
                ]
                    .map((t) => DropdownMenuItem(
                        value: t, child: Text(t.isEmpty ? data.l.t('select') : data.l.t(t))))
                    .toList(),
                onChanged: (v) => setLocal(() => type = v ?? type),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: message,
                maxLines: 3,
                decoration: InputDecoration(
                  label: requiredLabel('${data.l.t('whatWrong')} *'),
                  hintText: data.l.t('reportHint'),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: suggestedLandmark,
                decoration: InputDecoration(
                    labelText: data.l.t('suggestedLandmark')),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: suggestedNotes,
                decoration: InputDecoration(
                    labelText: data.l.t('suggestedNotes')),
              ),
              const SizedBox(height: 8),
              Text(data.l.t('adminApprovalRequired'),
                  style: const TextStyle(
                      fontSize: 12, color: Colors.black54)),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(data.l.t('cancel'))),
          FilledButton(
            onPressed: () async {
              if (type.isEmpty) { snack(context, data.l.t('pleaseSelect')); return; }
              if (message.text.trim().length < 3) {
                snack(context, data.l.t('writeShortMessage'));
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
            child: Text(data.l.t('submit')),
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

  /// Optional fixed plant set (e.g. flowering now, one family).
  final List<Plant>? plantsOverride;
  final String? title;
  const PlantListPage(
      {super.key,
      required this.data,
      this.favoritesOnly = false,
      this.plantsOverride,
      this.title});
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
    final plants = (widget.plantsOverride ?? data.plants).where((p) {
      if (widget.favoritesOnly && !data.favorites.contains(p.id)) {
        return false;
      }
      if (q.isEmpty) return true;
      final s = data.speciesOf(p);
      return s.englishName.toLowerCase().contains(q) ||
          s.banglaName.contains(q) ||
          s.scientificName.toLowerCase().contains(q) ||
          s.family.toLowerCase().contains(q) ||
          p.landmark.toLowerCase().contains(q) ||
          const L(1).t(p.landmark).contains(q);
    }).toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title ??
            (widget.favoritesOnly
                ? data.l.t('favorites')
                : data.l.t('database'))),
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
                ? Center(child: Text(data.l.t('noPlantsFound')))
                : ListView.builder(
                    itemCount: plants.length,
                    itemBuilder: (context, i) {
                      final plant = plants[i];
                      final species = data.speciesOf(plant);
                      return Card(
                        margin: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 3),
                        child: ListTile(
                          dense: true,
                          visualDensity: VisualDensity.compact,
                          leading: SpeciesImage(
                              species: species,
                              lang: data.lang,
                              width: 48,
                              height: 48),
                          title: Row(
                            children: [
                              Expanded(
                                child: Text(
                                    '${species.englishName} · ${species.banglaName}'),
                              ),
                              // Navigate icon beside the name:
                              // opens the map navigating from my
                              // location to the nearest plant of
                              // this species.
                              IconButton(
                                icon: const Icon(Icons.navigation,
                                    color: kGreen700),
                                tooltip: data.l.t('nearestPlant'),
                                visualDensity: VisualDensity.compact,
                                onPressed: () =>
                                    Navigator.of(context).push(
                                        _SmoothRoute(
                                            builder: (_) => MapPage(
                                                data: data,
                                                initialTarget: plant))),
                              ),
                            ],
                          ),
                          subtitle: Text(
                              '${species.scientificName} · ${species.family}\n${data.l.t(plant.landmark)}${plant.sample ? ' · ${data.l.t('sampleData')}' : ''}'),
                          isThreeLine: true,
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.of(context).push(
                              _SmoothRoute(
                                  builder: (_) => PlantDetailsPage(
                                      data: data, plant: plant))),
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

/// Species list (home Species stat, or one family's species).
/// Tap a species for its mapped plants; navigate icon beside the
/// name opens the map to the nearest plant of that species.
class SpeciesListPage extends StatelessWidget {
  final AppData data;
  final List<Species>? speciesOverride;
  final String? title;
  const SpeciesListPage(
      {super.key, required this.data, this.speciesOverride, this.title});

  @override
  Widget build(BuildContext context) {
    final species = [...(speciesOverride ?? data.species)]
      ..sort((a, b) => a.englishName.compareTo(b.englishName));
    return Scaffold(
      appBar: AppBar(
        title: Text(title ?? data.l.t('species')),
        actions: [
          LangToggle(lang: data.lang, onChanged: data.onLangChange)
        ],
      ),
      body: species.isEmpty
          ? Center(child: Text(data.l.t('noPlantsFound')))
          : ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: species.length,
              itemBuilder: (context, i) {
                final sp = species[i];
                final plants =
                    data.plants.where((p) => p.speciesId == sp.id).toList();
                return Card(
                  margin:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
                  child: ListTile(
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    leading: SpeciesImage(
                        species: sp, lang: data.lang, width: 48, height: 48),
                    title: Row(
                      children: [
                        Expanded(
                            child: Text('${sp.englishName} · ${sp.banglaName}')),
                        IconButton(
                          icon: const Icon(Icons.navigation,
                              color: kGreen700),
                          tooltip: data.l.t('nearestPlant'),
                          visualDensity: VisualDensity.compact,
                          onPressed: plants.isEmpty
                              ? () => snack(context, data.l.t('noPlantsFound'))
                              : () => Navigator.of(context).push(
                                  _SmoothRoute(
                                      builder: (_) => MapPage(
                                          data: data,
                                          initialTarget: plants.first))),
                        ),
                      ],
                    ),
                    subtitle: Text(
                        '${sp.scientificName} · ${sp.family}\n${data.l.t('plantsCount').replaceAll('{count}', '${plants.length}')}'),
                    isThreeLine: true,
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(_SmoothRoute(
                        builder: (_) => PlantListPage(
                            data: data,
                            title: sp.englishName,
                            plantsOverride: plants))),
                  ),
                );
              },
            ),
    );
  }
}

/// Family list, grouped: tap a family to see its species.
class FamilyListPage extends StatelessWidget {
  final AppData data;
  const FamilyListPage({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final byFamily = <String, List<Species>>{};
    for (final sp in data.species) {
      byFamily.putIfAbsent(sp.family, () => []).add(sp);
    }
    final families = byFamily.keys.toList()..sort();
    return Scaffold(
      appBar: AppBar(
        title: Text(data.l.t('families')),
        actions: [
          LangToggle(lang: data.lang, onChanged: data.onLangChange)
        ],
      ),
      body: families.isEmpty
          ? Center(child: Text(data.l.t('noPlantsFound')))
          : ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: families.length,
              itemBuilder: (context, i) {
                final family = families[i];
                final members = byFamily[family]!;
                final plantCount = data.plants
                    .where((plant) =>
                        members.any((sp) => sp.id == plant.speciesId))
                    .length;
                return Card(
                  margin:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
                  child: ListTile(
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    leading: SpeciesImage(
                        species: members.first,
                        lang: data.lang,
                        width: 48,
                        height: 48),
                    title: Text(family,
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(
                        '${data.l.t('speciesCount').replaceAll('{count}', '${members.length}')} · ${data.l.t('plantsCount').replaceAll('{count}', '$plantCount')}'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(_SmoothRoute(
                        builder: (_) => SpeciesListPage(
                            data: data,
                            title: family,
                            speciesOverride: members))),
                  ),
                );
              },
            ),
    );
  }
}

/// Minimal JPEG EXIF reader: GPS lat/lng + DateTimeOriginal from
/// the original photo bytes (read before crop/compress strips it).
/// Returns (lat, lng, dateTimeString) with nulls when absent.
(double?, double?, String?) readPhotoExif(List<int> b) {
  try {
    if (b.length < 4 || b[0] != 0xFF || b[1] != 0xD8) return (null, null, null);
    var i = 2;
    while (i + 4 < b.length) {
      if (b[i] != 0xFF) break;
      final marker = b[i + 1];
      final len = (b[i + 2] << 8) | b[i + 3];
      if (marker == 0xE1 && i + 10 < b.length &&
          String.fromCharCodes(b.sublist(i + 4, i + 10)) == 'Exif\x00\x00') {
        final t = i + 10; // TIFF header start
        final le = b[t] == 0x49; // 'II' little endian
        int u16(int o) => le ? b[o] | (b[o + 1] << 8) : (b[o] << 8) | b[o + 1];
        int u32(int o) => le
            ? b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24)
            : (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];
        double rational(int o) {
          final den = u32(o + 4);
          return den == 0 ? 0 : u32(o) / den;
        }

        Map<int, (int, int, int)> ifd(int offset) {
          final out = <int, (int, int, int)>{};
          final count = u16(t + offset);
          for (var e = 0; e < count; e++) {
            final o = t + offset + 2 + e * 12;
            if (o + 12 > b.length) break;
            out[u16(o)] = (u16(o + 2), u32(o + 4), o + 8);
          }
          return out;
        }

        String ascii((int, int, int) e) {
          final start = e.$2 <= 4 ? e.$3 : t + u32(e.$3);
          final end = (start + e.$2).clamp(0, b.length);
          return String.fromCharCodes(b.sublist(start, end))
              .replaceAll('\x00', '')
              .trim();
        }

        double coord((int, int, int) e) {
          final o = t + u32(e.$3);
          return rational(o) + rational(o + 8) / 60 + rational(o + 16) / 3600;
        }

        final root = ifd(u32(t + 4));
        double? lat, lng;
        String? when;
        if (root.containsKey(0x8825)) {
          final gps = ifd(u32(root[0x8825]!.$3));
          if (gps.containsKey(2) && gps.containsKey(4)) {
            lat = coord(gps[2]!);
            lng = coord(gps[4]!);
            if (gps.containsKey(1) && ascii(gps[1]!) == 'S') lat = -lat;
            if (gps.containsKey(3) && ascii(gps[3]!) == 'W') lng = -lng;
            if (lat == 0 && lng == 0) {
              lat = null;
              lng = null;
            }
          }
        }
        if (root.containsKey(0x8769)) {
          final exif = ifd(u32(root[0x8769]!.$3));
          if (exif.containsKey(0x9003)) when = ascii(exif[0x9003]!);
        }
        if (when == null && root.containsKey(0x0132)) {
          when = ascii(root[0x0132]!);
        }
        return (lat, lng, when);
      }
      if (len < 2) break;
      i += 2 + len;
    }
  } catch (_) {}
  return (null, null, null);
}

class _PickMapPage extends StatefulWidget {
  final AppData data; final LatLng initial;
  const _PickMapPage({required this.data, required this.initial});
  @override State<_PickMapPage> createState() => _PickMapPageState();
}
class _PickMapPageState extends State<_PickMapPage> {
  late LatLng _point = widget.initial;
  _MapType _type = _MapType.standard; bool _labels = true;
  LatLng? _myPos;
  double? _myAccuracy;
  final _controller = MapController();
  StreamSubscription<Position>? _posSub;
  @override void initState() {
    super.initState();
    _loadMyPos();
  }
  @override void dispose() { _posSub?.cancel(); super.dispose(); }
  Future<void> _loadMyPos() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) return;
      final last = await Geolocator.getLastKnownPosition();
      if (last != null && mounted) {
        setState(() {
          _myPos = LatLng(last.latitude, last.longitude);
          _myAccuracy = last.accuracy;
        });
      }
      _posSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high, distanceFilter: 3),
      ).listen((pos) {
        if (mounted) {
          setState(() {
            _myPos = LatLng(pos.latitude, pos.longitude);
            _myAccuracy = pos.accuracy;
          });
        }
      }, onError: (_) {});
    } catch (_) {}
  }
  TileLayer get _base => switch (_type) {
    _MapType.satellite => TileLayer(urlTemplate: 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}', userAgentPackageName: 'com.tayhidofficial.campus_flora_explorer', maxNativeZoom: 18),
    _MapType.terrain => TileLayer(urlTemplate: 'https://{s}.tile.opentopomap.org/{z}/{x}/{y}.png', subdomains: const ['a','b','c'], userAgentPackageName: 'com.tayhidofficial.campus_flora_explorer', maxNativeZoom: 17),
    _MapType.standard => TileLayer(urlTemplate: cartoTile('rastertiles/voyager'), subdomains: const ['a','b','c','d'], userAgentPackageName: 'com.tayhidofficial.campus_flora_explorer', maxNativeZoom: 19),
  };
  @override Widget build(BuildContext context) {
    final l = widget.data.l;
    return Scaffold(appBar: AppBar(title: Text(l.t('pickOnMap'))), body: Stack(children: [
      FlutterMap(mapController: _controller, options: MapOptions(initialCenter: _point, initialZoom: 18,
        onPositionChanged: (camera, _) { if (camera.center != _point) setState(() => _point = camera.center); }),
        children: [_base,
          if (_labels && _type != _MapType.standard) TileLayer(urlTemplate: labelsTile, subdomains: const ['a','b','c','d'], userAgentPackageName: 'com.tayhidofficial.campus_flora_explorer', maxNativeZoom: 19),
          if (_myPos != null && _myAccuracy != null && _myAccuracy! > 0)
            CircleLayer(circles: [CircleMarker(point: _myPos!, radius: _myAccuracy!, useRadiusInMeter: true, color: Colors.blue.withValues(alpha: .15), borderColor: Colors.blue.withValues(alpha: .4), borderStrokeWidth: 1)]),
          if (_myPos != null)
            MarkerLayer(markers: [Marker(point: _myPos!, width: 26, height: 26, child: Container(decoration: BoxDecoration(color: Colors.blue, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3), boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 5)])))]),
        ]),
      // Fixed centre pin: drag/zoom the map under it.
      const IgnorePointer(child: Center(child: Padding(padding: EdgeInsets.only(bottom: 44),
        child: Icon(Icons.location_on, color: Colors.red, size: 48, shadows: [Shadow(color: Colors.black38, blurRadius: 6)])))),
      Positioned(top: 10, left: 10, right: 10, child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
        for (final (t, key) in [(_MapType.standard,'defaultMap'),(_MapType.satellite,'satellite'),(_MapType.terrain,'terrain')])
          Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Text(l.t(key)), selected: _type == t, onSelected: (_) => setState(() => _type = t))),
        FilterChip(label: Text(l.t('labels')), selected: _labels, onSelected: (v) => setState(() => _labels = v)),
      ]))),
      if (_myPos != null)
        Positioned(right: 12, bottom: 150, child: FloatingActionButton.small(
          heroTag: 'pickMyLoc', backgroundColor: Colors.white,
          onPressed: () => _controller.move(_myPos!, 18),
          child: const Icon(Icons.my_location, color: kGreen700))),
      Positioned(left: 12, right: 12, bottom: 18, child: Column(children: [
        Material(borderRadius: BorderRadius.circular(12), color: Colors.white, child: Padding(padding: const EdgeInsets.all(10),
          child: Text('${l.t('pickOnMap')}\n${_point.latitude.toStringAsFixed(5)}, ${_point.longitude.toStringAsFixed(5)}', textAlign: TextAlign.center))),
        const SizedBox(height: 10),
        SizedBox(width: double.infinity, child: FilledButton(style: FilledButton.styleFrom(backgroundColor: kGreen700, padding: const EdgeInsets.symmetric(vertical: 15)),
          onPressed: () => Navigator.of(context).pop(_point), child: Text(l.t('useThisPoint')))),
      ])),
    ]));
  }
}

/// Crop page with bottom controls: ✕ cancel and ✓ done sit in the
/// bottom bar beside 1:1 / 3:4 ratio choices; title stays on top.
class _CropPage extends StatefulWidget {
  final String path;
  final AppData data;
  const _CropPage({required this.path, required this.data});
  @override
  State<_CropPage> createState() => _CropPageState();
}

class _CropPageState extends State<_CropPage> {
  double _aspect = 0.75; // 3:4 portrait default
  double _scale = 1;
  double _baseScale = 1;
  Offset _offset = Offset.zero;
  Offset _baseOffset = Offset.zero;
  Offset _focalStart = Offset.zero;
  ui.Image? _image;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _decode();
  }

  Future<void> _decode() async {
    try {
      final codec = await ui.instantiateImageCodec(
          await File(widget.path).readAsBytes());
      final frame = await codec.getNextFrame();
      if (mounted) setState(() => _image = frame.image);
    } catch (_) {
      if (mounted) Navigator.of(context).pop(widget.path);
    }
  }

  Future<void> _done(Size frame) async {
    final img = _image;
    if (img == null || _busy) return;
    setState(() => _busy = true);
    try {
      final dispW = frame.width * _scale;
      final dispH = dispW * img.height / img.width;
      // Frame rect relative to displayed image top-left.
      var fx = (dispW - frame.width) / 2 - _offset.dx;
      var fy = (dispH - frame.height) / 2 - _offset.dy;
      final k = img.width / dispW;
      var src = Rect.fromLTWH(fx * k, fy * k, frame.width * k, frame.height * k);
      src = src.intersect(
          Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()));
      final outW = src.width.round().clamp(1, 1600);
      final outH = (outW / _aspect).round().clamp(1, 2133);
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawImageRect(
          img, src, Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
          Paint()..filterQuality = FilterQuality.high);
      final picture = recorder.endRecording();
      final rendered = await picture.toImage(outW, outH);
      final bytes =
          await rendered.toByteData(format: ui.ImageByteFormat.png);
      final out =
          '${Directory.systemTemp.path}/cfe_crop_${DateTime.now().millisecondsSinceEpoch}.png';
      await File(out).writeAsBytes(bytes!.buffer.asUint8List());
      if (mounted) Navigator.of(context).pop(out);
    } catch (_) {
      if (mounted) Navigator.of(context).pop(widget.path);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.data.l;
    final img = _image;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: kGreen800,
        title: Text(l.t('cropPhoto')),
        automaticallyImplyLeading: false,
      ),
      body: img == null
          ? const Center(child: CircularProgressIndicator(color: Colors.white))
          : LayoutBuilder(builder: (context, cons) {
              var frameW = cons.maxWidth - 32;
              var frameH = frameW / _aspect;
              final maxH = cons.maxHeight - 130;
              if (frameH > maxH) {
                frameH = maxH;
                frameW = frameH * _aspect;
              }
              final frame = Size(frameW, frameH);
              final dispW = frameW * _scale;
              final dispH = dispW * img.height / img.width;
              return Column(children: [
                Expanded(
                  child: Center(
                    child: GestureDetector(
                      onScaleStart: (d) {
                        _baseScale = _scale;
                        _baseOffset = _offset;
                        _focalStart = d.focalPoint;
                      },
                      onScaleUpdate: (d) => setState(() {
                        _scale = (_baseScale * d.scale).clamp(1.0, 4.0);
                        _offset = _baseOffset + (d.focalPoint - _focalStart);
                      }),
                      child: SizedBox(
                        width: frameW,
                        height: frameH,
                        child: ClipRect(
                          child: Stack(children: [
                            Positioned(
                              left: (frameW - dispW) / 2 + _offset.dx,
                              top: (frameH - dispH) / 2 + _offset.dy,
                              child: Image.file(File(widget.path),
                                  width: dispW, height: dispH,
                                  fit: BoxFit.cover),
                            ),
                            Positioned.fill(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  border: Border.all(
                                      color: Colors.white, width: 2),
                                ),
                              ),
                            ),
                          ]),
                        ),
                      ),
                    ),
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.close,
                              color: Colors.white, size: 30),
                          tooltip: l.t('cancel'),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                        Row(children: [
                          ChoiceChip(
                            label: const Text('1:1'),
                            selected: _aspect == 1,
                            onSelected: (_) =>
                                setState(() { _aspect = 1; _offset = Offset.zero; _scale = 1; }),
                          ),
                          const SizedBox(width: 8),
                          ChoiceChip(
                            label: const Text('3:4'),
                            selected: _aspect == 0.75,
                            onSelected: (_) =>
                                setState(() { _aspect = 0.75; _offset = Offset.zero; _scale = 1; }),
                          ),
                        ]),
                        IconButton(
                          icon: _busy
                              ? const SizedBox(
                                  width: 26, height: 26,
                                  child: CircularProgressIndicator(
                                      color: Colors.white, strokeWidth: 3))
                              : const Icon(Icons.check,
                                  color: Color(0xFFB6FF7A), size: 34),
                          tooltip: l.t('done'),
                          onPressed: () => _done(frame),
                        ),
                      ],
                    ),
                  ),
                ),
              ]);
            }),
    );
  }
}

class AddPlantPage extends StatefulWidget {
  final AppData data;

  /// When set, edits this plant (owner resubmit or admin edit).
  final Plant? editing;
  final bool adminEdit;

  /// Suggest-edit mode: same form as Add Plant, prefilled; submit
  /// sends a report for admin approval instead of editing directly.
  final bool suggestEdit;
  const AddPlantPage(
      {super.key, required this.data, this.editing,
       this.adminEdit = false, this.suggestEdit = false});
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
  String _habit = '';
  String _landmark = '';
  String _condition = '';
  bool _uncountable = false;
  bool _busy = false;
  String _gpsNoteKey = 'campusCentreNote';
  int? _gpsAccuracy;
  final List<String> _photoFiles = [];
  final List<double> _photoAspects = [];
  List<SpeciesSuggestion> _suggestions = [];
  final _speciesSearch = TextEditingController();
  final _observedAt = TextEditingController();
  List<Map<String, dynamic>> _photoSuggestions = [];
  bool _identifying = false;
  double _heightM = 0;
  String _threatChoice = '';
  int _autofillSeq = 0;
  Timer? _debounce;
  int? _langOverride; // pushed page: toggle must rebuild THIS page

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
      if (kThreats.contains(e.threats)) {
        _threatChoice = e.threats;
      } else if (e.threats.isNotEmpty) {
        _threatChoice = 'Other';
        _threats.text = e.threats;
      }
      _condition = e.condition;
      _uncountable = e.quantityUncountable;
      if (e.quantity != null) _quantity.text = '${e.quantity}';
      _gpsNoteKey = 'existingLocation';
    }
    if (e?.heightM != null) _heightM = e!.heightM!;
    if (e != null) {
      final sp = widget.data.speciesOf(e);
      _speciesSearch.text = '${sp.englishName} · ${sp.banglaName}';
      _english.text = sp.englishName;
      _bangla.text = sp.banglaName;
      _scientific.text = sp.scientificName;
      _family.text = sp.family;
      _habit = sp.habit;
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    for (final c in [
      _english, _bangla, _scientific, _family, _lat, _lng,
      _otherLandmark, _notes, _localName, _threats, _quantity, _speciesSearch, _observedAt
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  InputDecoration _dec(String label, {String? hint}) => InputDecoration(
        label: requiredLabel(label),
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

  /// Compress toward 300-500 KB (never knowingly over the 1 MB cap):
  /// step quality down first, then dimensions, keeping the best
  /// result at or under 1 MB.
  Future<String?> _compress(String path) async {
    try {
      String? best;
      var bestSize = 1 << 62;
      const steps = <(int, int, int)>[
        // (quality, minWidth, minHeight) for the fixed 4:3 crop
        (82, 1200, 1600),
        (74, 1200, 1600),
        (66, 1050, 1400),
        (58, 1050, 1400),
        (50, 900, 1200),
        (42, 900, 1200),
        (36, 750, 1000),
      ];
      for (var i = 0; i < steps.length; i++) {
        final (quality, minW, minH) = steps[i];
        final target =
            '${Directory.systemTemp.path}/cfe_${DateTime.now().millisecondsSinceEpoch}_$i.jpg';
        final result = await FlutterImageCompress.compressAndGetFile(
          path,
          target,
          quality: quality,
          minWidth: minW,
          minHeight: minH,
          format: CompressFormat.jpeg,
        );
        if (result == null) break;
        final size = await File(result.path).length();
        if (size < bestSize) {
          best = result.path;
          bestSize = size;
        }
        // In the 300-500 KB target band (or already smaller): done.
        if (size <= 500000) return result.path;
      }
      return best ?? path;
    } catch (_) {
      return path;
    }
  }

  double _lastCropAspect = 0.75;
  Future<String?> _cropPhoto(String path) async {
    // Custom crop page: title on top, cancel (✕) and done (✓) in
    // the BOTTOM bar with ratio choices (item 12).
    final result = await Navigator.of(context).push<String>(
        _SmoothRoute(builder: (_) => _CropPage(path: path, data: widget.data)));
    if (result != null) {
      try {
        final codec = await ui.instantiateImageCodec(
            await File(result).readAsBytes());
        final frame = await codec.getNextFrame();
        if (frame.image.height > 0) {
          _lastCropAspect = frame.image.width / frame.image.height;
        }
      } catch (_) {}
    }
    return result;
  }

  Future<void> _pickPhotos() async {
    if (_photoFiles.length >= 3) {
      snack(context, widget.data.l.t('maxPhotos'));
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
              title: Text(widget.data.l.t('camera')),
              onTap: () => Navigator.of(context).pop(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: Text(widget.data.l.t('galleryUpTo3')),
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
      if (mounted) snack(context, widget.data.l.t('photoPickerFailed'));
      return;
    }
    for (final file in picked) {
      if (_photoFiles.length >= 3) break;
      if (!mounted) return;
      // EXIF from the ORIGINAL file, before crop/compress strips it.
      try {
        final (exLat, exLng, exWhen) =
            readPhotoExif(await File(file.path).readAsBytes());
        if (exLat != null && exLng != null && mounted) {
          setState(() {
            _lat.text = exLat.toStringAsFixed(5);
            _lng.text = exLng.toStringAsFixed(5);
            _gpsNoteKey = 'photoLocation';
          });
        }
        if (exWhen != null && exWhen.isNotEmpty && mounted) {
          setState(() => _observedAt.text = exWhen);
        }
      } catch (_) {}
      final cropped = await _cropPhoto(file.path);
      if (cropped == null) {
        if (mounted) snack(context, widget.data.l.t('cropCancelled'));
        continue;
      }
      if (mounted) setState(() => _busy = true);
      final compressed = await _compress(cropped);
      if (compressed != null) {
        final size = await File(compressed).length();
        if (size > 1000000) {
          if (mounted) snack(context, widget.data.l.t('photoTooLarge'));
        } else {
          _photoFiles.add(compressed);
          _photoAspects.add(_lastCropAspect);
          _identifyFromPhoto(compressed);
        }
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Photo -> species suggestions via Edge Function (key server-side).
  /// Graceful empty result = manual search fallback.
  Future<void> _identifyFromPhoto(String path) async {
    setState(() => _identifying = true);
    final results = await widget.data.repo
        .identifyPlantPhoto(await File(path).readAsBytes());
    if (!mounted) return;
    setState(() {
      _identifying = false;
      _photoSuggestions = results;
    });
    if (results.isEmpty) {
      snack(context, widget.data.l.t('photoIdUnavailable'));
    }
  }

  Future<void> _applySuggestion(String scientific, String family, {String english = ''}) async {
    final seq = ++_autofillSeq;
    // Clear EVERY autofill-owned field first: changing species must
    // never leave the previous species' Bangla/local/habit/height.
    setState(() {
      _english.text = '';
      _bangla.text = '';
      _scientific.text = scientific;
      _family.text = family;
      _localName.text = '';
      _habit = '';
      _heightM = 0;
      _suggestions = [];
      _photoSuggestions = [];
    });
    for (final sp in widget.data.species) {
      if (sp.scientificName.toLowerCase() == scientific.toLowerCase()) {
        if (!mounted || seq != _autofillSeq) return;
        setState(() { _speciesId = sp.id; _newSpecies = false;
          _speciesSearch.text = '${sp.englishName} · ${sp.banglaName}';
          _english.text = sp.englishName; _bangla.text = sp.banglaName;
          _scientific.text = sp.scientificName; _family.text = sp.family; _habit = sp.habit;
          _heightM = sp.habit == 'Tree' ? 8.0 : (sp.habit == 'Shrub' || sp.habit == 'Climber') ? 2.5 : 0.5; });
        return;
      }
    }
    setState(() { _speciesId = null; _newSpecies = true;
      if (english.isNotEmpty) _english.text = english;
      _speciesSearch.text = scientific; });
    final info = await PlantInfoService().fetchAutofill(
        scientificName: scientific, englishName: english);
    // Phenology auto-fill in parallel (item 6).
    PlantInfoService().fetchPhenology(scientific).then((phen) {
      if (mounted && seq == _autofillSeq && phen != null) {
        setState(() => _phenology = phen);
      }
    });
    if (!mounted || seq != _autofillSeq) return;
    final banglaScript = RegExp(r'[\u0980-\u09FF]');
    setState(() {
      _family.text = info.gbifFamily.isNotEmpty ? info.gbifFamily : family;
      _english.text = info.englishName.isNotEmpty
          ? info.englishName
          : (info.inatCommonName.isNotEmpty ? info.inatCommonName : english);
      _bangla.text =
          banglaScript.hasMatch(info.banglaName) ? info.banglaName : '';
      _localName.text =
          banglaScript.hasMatch(info.localName) ? info.localName : '';
      _habit = info.habit;
      _heightM = info.heightM == null
          ? (_habit == 'Tree'
              ? 8.0
              : (_habit == 'Shrub' || _habit == 'Climber')
                  ? 2.5
                  : _habit.isEmpty
                      ? 0
                      : 0.5)
          : info.heightM! < 1.5
              ? 0.5
              : info.heightM! < 5
                  ? 2.5
                  : 8.0;
    });
  }

  Future<void> _pickOnMap() async {
    final lat = double.tryParse(_lat.text) ?? campusLat;
    final lng = double.tryParse(_lng.text) ?? campusLng;
    final picked = await Navigator.of(context).push<LatLng>(
      _SmoothRoute(builder: (_) => _PickMapPage(data: widget.data, initial: LatLng(lat, lng))));
    if (picked != null && mounted) {
      setState(() { _lat.text = picked.latitude.toStringAsFixed(5);
        _lng.text = picked.longitude.toStringAsFixed(5); _gpsNoteKey = 'existingLocation'; });
    }
  }

  Future<void> _gps() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        if (mounted) {
          snack(context, widget.data.l.t('locationPermissionNeeded'));
        }
        return;
      }
      Position? pos;
      for (final settings in const [
        LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 12)),
        LocationSettings(accuracy: LocationAccuracy.medium, timeLimit: Duration(seconds: 10)),
      ]) {
        try {
          pos = await Geolocator.getCurrentPosition(locationSettings: settings);
          break;
        } catch (_) { pos = null; }
      }
      pos ??= await Geolocator.getLastKnownPosition();
      if (!mounted) return;
      if (pos == null) {
        snack(context, widget.data.l.t('couldNotGetGps'));
        return;
      }
      setState(() {
        _lat.text = pos!.latitude.toStringAsFixed(5);
        _lng.text = pos!.longitude.toStringAsFixed(5);
        _gpsNoteKey = 'gpsAccuracyNote';
        _gpsAccuracy = pos!.accuracy.round();
      });
    } catch (_) {
      if (mounted) snack(context, widget.data.l.t('couldNotGetGps'));
    }
  }

  Phenology? _phenology;

  Species _buildSpecies() {
    if (_speciesId != null) {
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
      // Item 6: phenology auto-filled from iNaturalist, never
      // hardcoded empty again.
      floweringMonths: _phenology?.floweringMonths ?? const [],
      fruiting: Species.monthRangeLabel(
          _phenology?.fruitingMonths ?? const []),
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
      snack(context, data.l.t('validLatLng'));
      return;
    }
    if (_speciesId == null &&
        (_english.text.trim().isEmpty || _scientific.text.trim().isEmpty)) {
      snack(context, data.l.t('newSpeciesNeedsNames'));
      return;
    }
    if (!widget.suggestEdit && !data.isAdmin && _photoFiles.isEmpty && (widget.editing == null || widget.editing!.allPhotoPaths.isEmpty)) {
      snack(context, data.l.t('photoRequired'));
      return;
    }
    if (_habit.isEmpty || _landmark.isEmpty || _condition.isEmpty || _heightM == 0) { snack(context, data.l.t('pleaseSelect')); return; }
    final landmark =
        _landmark == 'Others' ? _otherLandmark.text.trim() : _landmark;
    if (landmark.isEmpty) {
      snack(context, data.l.t('writeLandmarkName'));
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
      threats: _threatChoice == 'Other' ? _threats.text.trim() : _threatChoice,
      photoPaths: editing?.photoPaths ?? const [],
      heightM: _heightM == 0 ? null : _heightM,
    );
    setState(() => _busy = true);
    bool ok;
    var submitError = '';
    var queued = false;
    if (widget.suggestEdit && editing != null) {
      final sp = species;
      ok = await data.repo.submitReport(PlantReport(
        id: 'r${DateTime.now().millisecondsSinceEpoch}',
        plantId: editing.id,
        plantName: '${sp.englishName} · ${sp.banglaName}',
        reporterId: data.repo.currentUserId,
        reporterName: profile?.fullName ?? '',
        department: profile?.department ?? '',
        reportType: 'Suggest edit',
        message: 'Suggested edit from the full plant form.',
        suggested: {
          'landmark': landmark,
          'notes': _notes.text.trim(),
          'local_name': _localName.text.trim(),
          'threats': plant.threats,
          'condition': _condition,
          'lat': lat,
          'lng': lng,
          'quantity': plant.quantity,
          'quantity_uncountable': _uncountable,
          'height_m': _heightM,
          'species_english_name': _english.text.trim(),
          'species_bangla_name': _bangla.text.trim(),
          'species_scientific_name': _scientific.text.trim(),
          'species_family': _family.text.trim(),
          'species_habit': _habit,
        },
      ));
    } else if (editing != null) {
      ok = await data.repo
          .updatePlant(plant, species, photoFiles: _photoFiles);
      if (ok && widget.adminEdit) {
        // Admin edit-then-approve happens from Admin details; here
        // the edit is saved and status stays for review buttons.
      }
    } else {
      final result = await data.repo
          .submitPlantResult(plant, species, photoFiles: _photoFiles);
      ok = result.ok;
      queued = result.queued;
      submitError = result.error;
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
            ? (ok
                ? data.l.t('savedResubmitted')
                : data.l.t('couldNotSave'))
            : ok
                ? (plant.isApproved
                    ? data.l.t('publishedToMap')
                    : data.l.t('submittedPending'))
                : queued
                    ? data.l.t('offlineSavedSync')
                    : submitError == 'profile_missing'
                        ? data.l.t('profileMissingError')
                        : data.l.t('submitFailed')
                            .replaceAll('{error}', submitError));
    if (editing == null && !ok && !queued) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data.copyWithLang(_langOverride ?? widget.data.lang);
    final editing = widget.editing;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.suggestEdit
            ? data.l.t('report')
            : editing == null
                ? data.l.t('addPlant')
                : '${data.l.t('edit')} — ${data.speciesOf(editing).englishName}'),
        actions: [
          LangToggle(
              lang: data.lang,
              onChanged: (v) {
                setState(() => _langOverride = v);
                widget.data.onLangChange(v);
              })
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const SizedBox(height: 16),
          Text('${data.l.t('photosTitle')} *',
              style: const TextStyle(fontWeight: FontWeight.bold)),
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
                          width: 100, height: 100 / (i < _photoAspects.length ? _photoAspects[i] : 0.75), fit: BoxFit.cover),
                    ),
                    Positioned(
                      right: 2,
                      top: 2,
                      child: InkWell(
                        onTap: () =>
                            setState(() { _photoFiles.removeAt(i); if (i < _photoAspects.length) _photoAspects.removeAt(i); }),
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
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.add_a_photo, color: kGreen700),
                        const SizedBox(height: 4),
                        Text(data.l.t('addPhoto'),
                            style: const TextStyle(fontSize: 12)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (_identifying)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(children: [
                const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: kGreen700)),
                const SizedBox(width: 10),
                Text(data.l.t('identifying')),
              ]),
            ),
          if (_photoSuggestions.isNotEmpty) ...[
            Text(data.l.t('photoSuggestions'),
                style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Card(
              child: Column(
                children: _photoSuggestions
                    .map((r) => ListTile(
                          dense: true,
                          leading: (r['imageUrl'] ?? '').toString().isNotEmpty
                              ? ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.network(r['imageUrl'].toString(), width: 48, height: 48, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.eco, color: kGreen700, size: 40)))
                              : const Icon(Icons.eco, color: kGreen700, size: 40),
                          title: Text(
                              '${((r['commonNames'] as List?)?.isNotEmpty == true) ? (r['commonNames'] as List).first : ''} (${r['scientificName']})'),
                          subtitle: Text(
                              '${r['family']} · ${(((r['score'] as num?) ?? 0) * 100).round()}% ${data.l.t('match')}'),
                          trailing: TextButton(
                            child: Text(data.l.t('details')),
                            onPressed: () async {
                              final common =
                                  ((r['commonNames'] as List?)?.isNotEmpty ==
                                          true)
                                      ? (r['commonNames'] as List)
                                          .first.toString()
                                      : '';
                              final select =
                                  await Navigator.of(context).push<bool>(
                                      _SmoothRoute(
                                          builder: (_) =>
                                              SuggestionDetailsPage(
                                                data: data,
                                                scientificName:
                                                    r['scientificName']
                                                        .toString(),
                                                family:
                                                    r['family'].toString(),
                                                englishName: common,
                                                imageUrl: (r['imageUrl'] ?? '')
                                                    .toString(),
                                                matchPercent:
                                                    (((r['score'] as num?) ??
                                                                0) *
                                                            100)
                                                        .round(),
                                              )));
                              if (select == true && mounted) {
                                _applySuggestion(
                                    r['scientificName'].toString(),
                                    r['family'].toString(),
                                    english: common);
                              }
                            },
                          ),
                          onTap: () => _applySuggestion(
                            r['scientificName'].toString(),
                            r['family'].toString(),
                            english:
                                ((r['commonNames'] as List?)?.isNotEmpty ==
                                        true)
                                    ? (r['commonNames'] as List)
                                        .first
                                        .toString()
                                    : '',
                          ),
                        ))
                    .toList(),
              ),
            ),
            const SizedBox(height: 10),
          ],
          TextField(
            controller: _speciesSearch,
            onChanged: (q) {
              _autofillSeq++;
              setState(() { _speciesId = null; _newSpecies = false; });
              _gbifLookup(q);
            },
            decoration: _dec('${data.l.t('searchSpecies')} *',
                hint: data.l.t('searchSpeciesHint')),
          ),
          if (_speciesSearch.text.trim().length >= 2) ...[
            const SizedBox(height: 6),
            Card(
              child: Column(
                children: [
                  for (final sp in data.species.where((sp) =>
                      sp.englishName
                          .toLowerCase()
                          .contains(_speciesSearch.text.toLowerCase()) ||
                      sp.banglaName.contains(_speciesSearch.text) ||
                      sp.scientificName
                          .toLowerCase()
                          .contains(_speciesSearch.text.toLowerCase())))
                    ListTile(
                      dense: true,
                      leading: SpeciesImage(
                          species: sp, lang: data.lang, width: 40, height: 40),
                      title: Text('${sp.englishName} · ${sp.banglaName}'),
                      subtitle: Text(sp.scientificName,
                          style: const TextStyle(fontStyle: FontStyle.italic)),
                      onTap: () => _applySuggestion(
                          sp.scientificName, sp.family,
                          english: sp.englishName),
                    ),
                  for (final sg in _suggestions)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.public, color: kGreen700),
                      title: Text(sg.scientificName,
                          style: const TextStyle(fontStyle: FontStyle.italic)),
                      subtitle: Text(sg.family),
                      trailing: TextButton(
                        child: Text(data.l.t('details')),
                        onPressed: () async {
                          final select =
                              await Navigator.of(context).push<bool>(
                                  _SmoothRoute(
                                      builder: (_) => SuggestionDetailsPage(
                                            data: data,
                                            scientificName: sg.scientificName,
                                            family: sg.family,
                                          )));
                          if (select == true && mounted) {
                            _applySuggestion(sg.scientificName, sg.family);
                          }
                        },
                      ),
                      onTap: () =>
                          _applySuggestion(sg.scientificName, sg.family),
                    ),
                ],
              ),
            ),
          ],
          if (_speciesId != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Chip(
                avatar: const Icon(Icons.check_circle, color: kGreen700),
                label: Text(
                    '${data.l.t('selectedSpecies')}: ${_speciesSearch.text}'),
              ),
            ),
          const SizedBox(height: 12),
          // Auto-filled from API/suggestion; editable if needed.
          Row(children: [
            Expanded(
                child: TextField(
                    controller: _english,
                    decoration: _dec('${data.l.t('englishName')} *',
                        hint: data.l.t('englishNameHint')))),
            const SizedBox(width: 10),
            Expanded(
                child: TextField(
                    controller: _bangla,
                    decoration: _dec('${data.l.t('banglaName')} (${data.l.t('optional')})',
                        hint: 'যেমন কৃষ্ণচূড়া'))),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: _scientific,
                    decoration: _dec('${data.l.t('scientificNameGbif')} *',
                        hint: data.l.t('scientificHint')),
                    onSubmitted: (v) {
                      if (v.trim().contains(' ')) {
                        _applySuggestion(v.trim(), _family.text.trim(),
                            english: _english.text.trim());
                      }
                    })),
            const SizedBox(width: 10),
            Expanded(
                child: TextField(
                    controller: _family,
                    decoration: _dec('${data.l.t('family')} (${data.l.t('optional')})',
                        hint: data.l.t('familyAutoGbif')))),
          ]),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: _habit,
            decoration: _dec('${data.l.t('habit')} *'),
            items: const ['', 'Tree', 'Shrub', 'Herb', 'Climber', 'Grass']
                .map((h) => DropdownMenuItem(
                    value: h,
                    child: Text(h.isEmpty
                        ? data.l.t('select')
                        : '$h · ${const L(1).t(h)}')))
                .toList(),
            onChanged: (v) => setState(() => _habit = v ?? _habit),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                  child: TextField(
                      controller: _lat,
                      keyboardType: TextInputType.number,
                      decoration: _dec('${data.l.t('latitude')} *'))),
              const SizedBox(width: 10),
              Expanded(
                  child: TextField(
                      controller: _lng,
                      keyboardType: TextInputType.number,
                      decoration: _dec('${data.l.t('longitude')} *'))),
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
          Text(
              data.l
                  .t(_gpsNoteKey)
                  .replaceAll('{accuracy}', '${_gpsAccuracy ?? 0}'),
              style:
                  const TextStyle(color: Colors.black54, fontSize: 12)),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _pickOnMap,
            icon: const Icon(Icons.pin_drop),
            label: Text(data.l.t('pickOnMap')),
          ),
          const SizedBox(height: 12),
          TextField(
              controller: _observedAt,
              decoration: _dec('${data.l.t('observedAt')} (${data.l.t('optional')})',
                  hint: '2026-12-21 10:30')),
          const SizedBox(height: 14),
          DropdownButtonFormField<double>(
            value: _heightM,
            decoration: _dec('${data.l.t('heightApprox')} *'),
            items: [
              DropdownMenuItem(value: 0.0, child: Text(data.l.t('select'))),
              DropdownMenuItem(
                  value: 0.5, child: Text(data.l.t('heightSmall'))),
              DropdownMenuItem(
                  value: 2.5, child: Text(data.l.t('heightMedium'))),
              DropdownMenuItem(
                  value: 8.0, child: Text(data.l.t('heightLarge'))),
            ],
            onChanged: (v) => setState(() => _heightM = v ?? _heightM),
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            value: _landmark,
            decoration: _dec('${data.l.t('landmark')} *'),
            items: ['', ...kLandmarks]
                .map((h) => DropdownMenuItem(
                    value: h, child: Text(h.isEmpty ? data.l.t('select') : data.l.t(h))))
                .toList(),
            onChanged: (v) => setState(() => _landmark = v ?? _landmark),
          ),
          if (_landmark == 'Others') ...[
            const SizedBox(height: 12),
            TextField(
                controller: _otherLandmark,
                decoration: _dec('${data.l.t('landmarkName')} *',
                    hint: data.l.t('writePlaceName'))),
          ],
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _quantity,
                  enabled: !_uncountable,
                  keyboardType: TextInputType.number,
                  decoration: _dec('${data.l.t('quantity')} (${data.l.t('optional')})',
                      hint: data.l.t('howManyPlants')),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 3,
                child: CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(data.l.t('manyUncountable'),
                          maxLines: 1, softWrap: false)),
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
            decoration: _dec('${data.l.t('condition')} *'),
            items: ['', ...kConditions]
                .map((h) => DropdownMenuItem(
                    value: h, child: Text(h.isEmpty ? data.l.t('select') : data.l.t(h))))
                .toList(),
            onChanged: (v) => setState(() => _condition = v ?? _condition),
          ),
          const SizedBox(height: 12),
          TextField(
              controller: _localName,
              decoration: _dec(data.l.t('localNameOptional'),
                  hint: data.l.t('localNameHint'))),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: _threatChoice,
            decoration: _dec(data.l.t('threatsOptional')),
            items: ['', ...kThreats]
                .map((h) => DropdownMenuItem(
                    value: h,
                    child: Text(h.isEmpty ? data.l.t('select') : data.l.t(h))))
                .toList(),
            onChanged: (v) => setState(() => _threatChoice = v ?? ''),
          ),
          if (_threatChoice == 'Other') ...[
            const SizedBox(height: 12),
            TextField(
              controller: _threats,
              maxLines: 2,
              decoration: _dec('${data.l.t('threatsManual')} (${data.l.t('optional')})',
                  hint: data.l.t('threatsHint')),
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _notes,
            maxLines: 3,
            decoration:
                _dec('${data.l.t('notes')} (${data.l.t('optional')})', hint: data.l.t('notesHint')),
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
                  ? data.l.t('pleaseWait')
                  : editing != null
                      ? data.l.t('saveResubmit')
                      : data.isAdmin
                          ? data.l.t('savePlant')
                          : data.l.t('submitApproval')),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.amber.shade50,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.amber.shade200),
            ),
            child: Text(data.isAdmin && editing == null
                ? data.l.t('adminPublishBanner')
                : data.l.t('userApprovalBanner')),
          ),
          const SizedBox(height: 30),
        ],
      ),
    );
  }
}

class ContributionsPage extends StatelessWidget {
  final AppData data;

  /// null = all contributions; 'approved' / 'pending' filter the
  /// list (profile stat cards open these filtered views).
  final String? statusFilter;
  const ContributionsPage({super.key, required this.data, this.statusFilter});

  @override
  Widget build(BuildContext context) {
    final l = data.l;
    // Rejected items show for 30 days after review, then hide.
    final visibleMine =
        data.myPlants.where((p) => !isRejectedExpired(p)).toList();
    // Viewing this page acknowledges attention items: clear the
    // banner/badge for what is shown now.
    for (final p in visibleMine.where((p) => p.isNeedAttention || p.isRejected)) {
      markAttentionSeen('plant_${p.id}_${p.reviewedAt}');
    }
    for (final r in data.myReports.where((r) =>
        r.status == PlantStatus.needAttention ||
        r.status == PlantStatus.rejected)) {
      markAttentionSeen('report_${r.id}');
    }
    final filtered = statusFilter == null
        ? visibleMine
        : visibleMine
            .where((p) => statusFilter == 'approved'
                ? p.isApproved
                : p.isPending)
            .toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(statusFilter == 'approved'
            ? l.t('approved')
            : statusFilter == 'pending'
                ? l.t('pending')
                : l.t('contributions')),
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
                    Text(l.t('loginContributions'),
                        textAlign: TextAlign.center),
                    const SizedBox(height: 14),
                    FilledButton(
                      onPressed: () => Navigator.of(context).push(
                          _SmoothRoute(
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
                  if (statusFilter == null && data.attentionCount > 0)
                    Card(
                      color: Colors.orange.shade50,
                      child: ListTile(
                        leading: const Icon(Icons.notifications_active,
                            color: Colors.deepOrange),
                        title: Text(l.t('attentionItems').replaceAll(
                            '{count}', '${data.attentionCount}')),
                        subtitle: Text(l.t('adminFeedbackBelow')),
                      ),
                    ),
                  Text(l.t('myPlants'),
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.bold)),
                  if (filtered.any((p) => p.isRejected))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(l.t('rejectedHiddenNote'),
                          style: const TextStyle(
                              fontSize: 12, color: Colors.black54)),
                    ),
                  const SizedBox(height: 8),
                  if (filtered.isEmpty)
                    Text(statusFilter == null
                        ? l.t('noSubmissions')
                        : l.t('nothingHereYet')),
                  ...filtered.map((p) => _plantCard(context, p)),
                  if (statusFilter == null) ...[
                    const SizedBox(height: 20),
                    Text(l.t('myReports'),
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    if (data.myReports.isEmpty) Text(l.t('noReports')),
                    ...data.myReports.map((r) => _reportCard(context, r)),
                  ],
                  const SizedBox(height: 70),
                ],
              ),
            ),
    );
  }

  Widget _statusChip(String status) => Chip(
        visualDensity: VisualDensity.compact,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        labelPadding: const EdgeInsets.symmetric(horizontal: 6),
        padding: EdgeInsets.zero,
        label: Text(statusLabel(status, data.lang),
            style: const TextStyle(color: Colors.white, fontSize: 11.5)),
        backgroundColor: statusColor(status),
      );

  Widget _plantCard(BuildContext context, Plant p) {
    final s = data.speciesOf(p);
    final canEdit = p.isPending || p.isNeedAttention || p.isRejected;
    final canView = p.isApproved || p.isRejected;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: canView
            ? () => Navigator.of(context).push(_SmoothRoute(
                builder: (_) => PlantDetailsPage(data: data, plant: p)))
            : null,
        child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SpeciesImage(
                    species: s, lang: data.lang, width: 44, height: 44),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('${s.englishName} · ${s.banglaName}',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
                _statusChip(p.status),
              ],
            ),
            Text('${data.l.t(p.landmark)} · ${p.submittedAt.split('T').first}',
                style: const TextStyle(color: Colors.black54)),
            if (p.reviewNote.isNotEmpty) ...[
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.orange.shade50,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text('${data.l.t('admin')}: ${p.reviewNote}'),
              ),
            ],
            if (p.isApproved)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(data.l.t('approvedOnMap'),
                    style: const TextStyle(color: kGreen700)),
              ),
            if (canView)
              Align(
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(data.l.t('viewDetails'),
                        style: const TextStyle(
                            fontSize: 12.5,
                            color: kGreen700,
                            fontWeight: FontWeight.w600)),
                    const Icon(Icons.chevron_right,
                        size: 18, color: kGreen700),
                  ],
                ),
              ),
            if (canEdit)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () async {
                    await Navigator.of(context).push(_SmoothRoute(
                        builder: (_) =>
                            AddPlantPage(data: data, editing: p)));
                    await data.onRefresh();
                  },
                  icon: const Icon(Icons.edit),
                  label: Text(data.l.t('editResubmit')),
                ),
              ),
          ],
        ),
        ),
      ),
    );
  }

  Widget _reportCard(BuildContext context, PlantReport r) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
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
            Text('${data.l.t(r.reportType)}: ${r.message}'),
            if (r.reviewNote.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('${data.l.t('admin')}: ${r.reviewNote}',
                  style: TextStyle(color: Colors.orange.shade900)),
            ],
          ],
        ),
      ),
    );
  }
}

class AdminPage extends StatefulWidget {
  final AppData data;
  const AdminPage({super.key, required this.data});
  @override
  State<AdminPage> createState() => _AdminPageState();
}

class _AdminPageState extends State<AdminPage> {
  late List<Plant> _plants = widget.data.adminPlants;
  late List<PlantReport> _reports = widget.data.adminReports;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Own live fetch: a pushed route holding a snapshot AppData
  /// would otherwise show a stale empty approval list forever.
  Future<void> _load() async {
    try {
      final plants = await widget.data.repo.fetchAdminQueue();
      final reports = await widget.data.repo.fetchAdminReports();
      if (mounted) {
        setState(() { _plants = plants; _reports = reports; _error = ''; });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
    await widget.data.onRefresh();
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final pending = _plants
        .where((p) => p.isPending || p.isNeedAttention)
        .toList();
    final others = _plants
        .where((p) => !(p.isPending || p.isNeedAttention))
        .toList();
    final reports = _reports
        .where((r) =>
            r.status == PlantStatus.pending ||
            r.status == PlantStatus.needAttention)
        .toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(data.l.t('pendingApprovals')),
        actions: [
          IconButton(
              icon: const Icon(Icons.refresh), onPressed: _load),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(data.l.t('adminIntro')),
            if (_error.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error,
                    style: TextStyle(color: Colors.red.shade700)),
              ),
            const SizedBox(height: 14),
            if (pending.isEmpty && reports.isEmpty)
              Card(
                  child: ListTile(
                      leading: const Icon(Icons.check_circle,
                          color: kGreen700),
                      title: Text(data.l.t('nothingWaiting')))),
            ...pending.map((p) {
              final s = data.speciesOf(p);
              return Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 10),
                  child: Row(
                    children: [
                      SpeciesImage(
                          species: s, lang: data.lang, width: 48, height: 48),
                      const SizedBox(width: 10),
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
                            Navigator.of(context).push(_SmoothRoute(
                                builder: (_) => AdminPlantDetailsPage(
                                    data: data, plant: p))),
                        child: Text(data.l.t('details')),
                      ),
                    ],
                  ),
                ),
              );
            }),
            if (reports.isNotEmpty) ...[
              const SizedBox(height: 18),
              Text(data.l.t('reportsSuggestions'),
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              ...reports.map((r) => Card(
                    child: ListTile(
                      leading: const Icon(Icons.flag, color: Colors.orange),
                      title: Text(r.plantName),
                      subtitle:
                          Text(
                              '${data.l.t(r.reportType)} · ${r.reporterName}\n${r.message}'),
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
              Text(data.l.t('rejectedHidden'),
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.bold)),
              ...others.map((p) {
                final s = data.speciesOf(p);
                return ListTile(
                  leading: SpeciesImage(
                      species: s, lang: data.lang, width: 48, height: 48),
                  title:
                      Text('${s.englishName} · ${data.l.t(p.landmark)}'),
                  subtitle: Text(p.reviewNote),
                  trailing: Chip(
                    label: Text(statusLabel(p.status, data.lang),
                        style: const TextStyle(
                            color: Colors.white, fontSize: 11)),
                    backgroundColor: statusColor(p.status),
                  ),
                  onTap: () => Navigator.of(context).push(_SmoothRoute(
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
    final data = widget.data;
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
                Text(
                    '${data.l.t(r.reportType)}\n${data.l.t('byReporter').replaceAll('{name}', r.reporterName).replaceAll('{department}', r.department)}'),
                const SizedBox(height: 8),
                Text(r.message),
                if (r.suggested.isNotEmpty)
                  Text(
                      '\n${data.l.t('suggested').replaceAll('{value}', '${r.suggested}')}'),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(data.l.t('hideAlso')),
                  value: hide,
                  onChanged: (v) => setLocal(() => hide = v ?? false),
                ),
                TextField(
                  controller: note,
                  maxLines: 2,
                  decoration: InputDecoration(
                      labelText: '${data.l.t('noteToReporter')} (${data.l.t('optional')})'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () =>
                    Navigator.of(context).pop(PlantStatus.rejected),
                child: Text(data.l.t('reject'))),
            TextButton(
                onPressed: () =>
                    Navigator.of(context).pop(PlantStatus.needAttention),
                child: Text(data.l.t('needAttention'))),
            FilledButton(
                onPressed: () =>
                    Navigator.of(context).pop(PlantStatus.approved),
                child: Text(data.l.t('approve'))),
          ],
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    final ok = await data.repo
        .reviewReport(r, action, note: note.text.trim(), hidePlant: hide);
    if (!context.mounted) return;
    snack(context,
        ok ? data.l.t('reportReviewed') : data.l.t('couldNotReview'));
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
              ? data.l.t('whyRejected')
              : data.l.t('whatNeeded')),
          content: TextField(
            controller: controller,
            maxLines: 3,
            decoration: InputDecoration(
              hintText: status == PlantStatus.rejected
                  ? data.l.t('rejectHint')
                  : data.l.t('attentionHint'),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(data.l.t('cancel'))),
            FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(data.l.t('send'))),
          ],
        ),
      );
      if (ok != true) return;
      note = controller.text.trim();
      if (note.isEmpty && context.mounted) {
        snack(context, data.l.t('writeNoteContributor'));
        return;
      }
    }
    final ok =
        await data.repo.reviewPlant(plant.id, status, note: note, plant: plant);
    if (!context.mounted) return;
    snack(
        context,
        ok
            ? data.l.t('doneContributor')
            : data.l.t('couldNotSaveOffline'));
    await data.onRefresh();
    if (context.mounted && ok) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final s = data.speciesOf(plant);
    final l = data.l;
    final rows = <List<String>>[
      [l.t('species'), '${s.englishName} · ${s.banglaName}'],
      [l.t('scientific'), s.scientificName],
      [l.t('familyHabit'), '${s.family} / ${l.t(s.habit)}'],
      [l.t('addedBy'), '${plant.contributorName} · ${l.t(plant.department)}'],
      [l.t('landmark'), l.t(plant.landmark)],
      ['GPS', '${plant.lat.toStringAsFixed(5)}, ${plant.lng.toStringAsFixed(5)}'],
      [
        l.t('quantity'),
        plant.quantityUncountable
            ? l.t('manyUncountable')
            : '${plant.quantity ?? 1}'
      ],
      [l.t('condition'), l.t(plant.condition)],
      [l.t('localName'), plant.localName.isEmpty ? '—' : plant.localName],
      [l.t('threats'), plant.threats.isEmpty ? '—' : plant.threats],
      [l.t('notes'), plant.notes.isEmpty ? '—' : plant.notes],
      [l.t('photos'), '${plant.allPhotoPaths.length}'],
      [l.t('submitted'), plant.submittedAt],
      [l.t('status'), statusLabel(plant.status, data.lang)],
      if (plant.reviewNote.isNotEmpty) [l.t('reviewNote'), plant.reviewNote],
    ];
    return Scaffold(
      appBar: AppBar(title: Text(s.englishName)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          PlantPhotoStrip(data: data, plant: plant),
          if (plant.allPhotoPaths.isEmpty)
            Card(
                child: ListTile(
                    leading: const Icon(Icons.photo_library_outlined),
                    title: Text(data.l.t('noPhotosSubmitted')))),
          if (plant.isRejected) Container(width: double.infinity, padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: Colors.red.shade50, borderRadius: BorderRadius.circular(12)),
            child: Text(statusLabel(plant.status, data.lang), style: TextStyle(color: Colors.red.shade800, fontWeight: FontWeight.w900, fontSize: 16))),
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
              await Navigator.of(context).push(_SmoothRoute(
                  builder: (_) => AddPlantPage(
                      data: data, editing: plant, adminEdit: true)));
              await data.onRefresh();
              if (context.mounted) Navigator.of(context).pop();
            },
            icon: const Icon(Icons.edit),
            label: Text(data.l.t('editObservation')),
          ),
          if (plant.isHidden) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                  color: Colors.orange.shade50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.orange.shade200)),
              child: Text(l.t('hiddenAutoDelete'),
                  style: TextStyle(color: Colors.orange.shade900)),
            ),
          ],
          const SizedBox(height: 12),
          // Only the actions that change something: the current
          // status button is hidden (rejected -> no Reject,
          // approved -> no Approve, hidden -> Restore instead).
          Row(
            children: [
              if (!plant.isApproved) ...[
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                        backgroundColor: kGreen700),
                    onPressed: () =>
                        _review(context, PlantStatus.approved),
                    icon: Icon(plant.isHidden
                        ? Icons.restore
                        : Icons.check),
                    label: Text(
                        l.t(plant.isHidden ? 'restore' : 'approve'),
                        maxLines: 1, softWrap: false),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              if (!plant.isNeedAttention) ...[
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: Colors.deepOrange),
                    onPressed: () =>
                        _review(context, PlantStatus.needAttention),
                    child: FittedBox(
                        child: Text(l.t('needAttention'),
                            maxLines: 1, softWrap: false)),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              if (!plant.isRejected)
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: Colors.red.shade700),
                    onPressed: () =>
                        _review(context, PlantStatus.rejected),
                    child: Text(l.t('reject'),
                        maxLines: 1, softWrap: false),
                  ),
                ),
            ],
          ),
          if (!plant.isHidden)
            TextButton.icon(
              onPressed: () => _review(context, PlantStatus.hidden),
              icon: const Icon(Icons.visibility_off),
              label: Text(data.l.t('hideFromMap')),
            ),
        ],
      ),
    );
  }
}

/// Settings (More > Preferences) notification controls:
/// master all on/off + specific new-plant / flowering toggles,
/// persisted in SharedPreferences; badge and page respect them
/// through allNotifications().
class NotificationSettingsRows extends StatefulWidget {
  final AppData data;
  const NotificationSettingsRows({super.key, required this.data});
  @override
  State<NotificationSettingsRows> createState() =>
      _NotificationSettingsRowsState();
}

class _NotificationSettingsRowsState
    extends State<NotificationSettingsRows> {
  bool _all = true, _newPlant = true, _flowering = true;

  @override
  void initState() {
    super.initState();
    notificationSettings().then((s) {
      if (mounted) {
        setState(() {
          _all = s.all;
          _newPlant = s.newPlant;
          _flowering = s.flowering;
        });
      }
    });
  }

  Future<void> _set(String key, bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, value);
  }

  Widget _toggle(IconData icon, String title, bool value,
          ValueChanged<bool>? onChanged) =>
      Column(children: [
        SwitchListTile(
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          secondary: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
                color: kGreen100,
                borderRadius: BorderRadius.circular(13)),
            child: Icon(icon, color: kGreen800, size: 22),
          ),
          title: Text(title,
              style: const TextStyle(fontWeight: FontWeight.w600)),
          value: value,
          activeColor: kGreen700,
          onChanged: onChanged,
        ),
        const Divider(height: 1, indent: 70, endIndent: 14),
      ]);

  @override
  Widget build(BuildContext context) {
    final l = widget.data.l;
    return Column(children: [
      _toggle(Icons.notifications_outlined, l.t('allNotifications'),
          _all, (v) {
        setState(() => _all = v);
        _set(_kNotifAllKey, v);
        syncPushTopics();
      }),
      _toggle(Icons.eco_outlined, l.t('newPlantNotifications'),
          _newPlant,
          _all
              ? (v) {
                  setState(() => _newPlant = v);
                  _set(_kNotifNewPlantKey, v);
                  syncPushTopics();
                }
              : null),
      _toggle(Icons.local_florist_outlined,
          l.t('floweringNotifications'), _flowering,
          _all
              ? (v) {
                  setState(() => _flowering = v);
                  _set(_kNotifFloweringKey, v);
                  syncPushTopics();
                }
              : null),
    ]);
  }
}

/// Notifications preference page (fix list 7 item 13): the toggles
/// live inside their own page, opened from Preferences.
class NotificationSettingsPage extends StatelessWidget {
  final AppData data;
  const NotificationSettingsPage({super.key, required this.data});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(data.l.t('notificationSettings'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18)),
            child: NotificationSettingsRows(data: data),
          ),
        ],
      ),
    );
  }
}


/// Dedicated backup page: progress with percentage, complete /
/// failed state, and on-device backup history.
class BackupPage extends StatefulWidget {
  final AppData data;
  const BackupPage({super.key, required this.data});
  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  bool _running = false;
  double _progress = 0;
  String _status = '';
  List<String> _history = [];
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() => _history =
          prefs.getStringList('backup_history') ?? []);
    }
  }

  Future<void> _run() async {
    final l = widget.data.l;
    setState(() {
      _running = true;
      _progress = 0.05;
      _status = l.t('backupRunning');
    });
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 600), (_) {
      if (!mounted || !_running) return;
      setState(() {
        if (_progress < 0.9) _progress += 0.07;
      });
    });
    final result = await widget.data.repo.runBackupNowResult();
    _timer?.cancel();
    final now = DateTime.now();
    final stamp =
        '${now.day.toString().padLeft(2, '0')}-${now.month.toString().padLeft(2, '0')}-${now.year} '
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final prefs = await SharedPreferences.getInstance();
    final history = prefs.getStringList('backup_history') ?? [];
    history.insert(0,
        '$stamp · ${result.ok ? 'OK' : 'FAILED'}${result.detail.isEmpty ? '' : ' · ${result.detail}'}');
    await prefs.setStringList(
        'backup_history', history.take(30).toList());
    if (!mounted) return;
    setState(() {
      _running = false;
      _progress = result.ok ? 1 : _progress;
      _status = result.ok
          ? l.t('backupDone')
          : '${l.t('backupFailed')}: ${result.detail}';
      _history = history.take(30).toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.data.l;
    return Scaffold(
      appBar: AppBar(title: Text(l.t('backupNow'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l.t('backupNowSub'),
                      style: const TextStyle(fontSize: 15)),
                  const SizedBox(height: 16),
                  LinearProgressIndicator(
                    value: _running || _progress > 0 ? _progress : 0,
                    minHeight: 10,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  const SizedBox(height: 8),
                  Text('${(_progress * 100).round()}%'
                      '${_status.isEmpty ? '' : ' · $_status'}'),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: _running ? null : _run,
                    icon: const Icon(Icons.cloud_upload_outlined),
                    label: Text(l.t('backupNow')),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(l.t('backupHistory'),
              style: const TextStyle(
                  fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          if (_history.isEmpty) Text(l.t('noBackupHistory')),
          ..._history.map((h) => Card(
                child: ListTile(
                  leading: Icon(
                      h.contains('· OK')
                          ? Icons.check_circle
                          : Icons.error_outline,
                      color: h.contains('· OK')
                          ? kGreen700
                          : Colors.red.shade700),
                  title: Text(h),
                ),
              )),
        ],
      ),
    );
  }
}

class MorePage extends StatelessWidget {
  final AppData data;
  const MorePage({super.key, required this.data});

  Widget _sectionLabel(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(6, 18, 6, 8),
        child: Text(text.toUpperCase(),
            style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.2,
                color: kGreen800)),
      );

  Widget _group(List<Widget> rows) => Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFFDCE8DC)),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withOpacity(0.04),
                blurRadius: 10,
                offset: const Offset(0, 3))
          ],
        ),
        child: Column(children: rows),
      );

  Widget _row({
    required IconData icon,
    required String title,
    String? subtitle,
    Widget? trailing,
    VoidCallback? onTap,
    bool divider = true,
  }) =>
      Column(
        children: [
          ListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            leading: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: kGreen100,
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(icon, color: kGreen800, size: 22),
            ),
            title: Text(title,
                style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: subtitle == null ? null : Text(subtitle),
            trailing: trailing ?? const Icon(Icons.chevron_right),
            onTap: onTap,
          ),
          if (divider)
            const Divider(height: 1, indent: 70, endIndent: 14),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final l = data.l;
    final name = data.profile?.fullName.isNotEmpty == true
        ? data.profile!.fullName
        : data.isSignedIn
            ? (data.repo.currentEmail ?? l.t('profile'))
            : l.t('guest');
    final subtitle = data.isAdmin
        ? '${l.t('admin')} · Md Tayhid Hasan'
        : data.isSignedIn
            ? [
                if ((data.profile?.role ?? '').isNotEmpty)
                  l.t(data.profile!.role),
                if ((data.profile?.studentLevel ?? '').isNotEmpty)
                  l.t(data.profile!.studentLevel),
                if ((data.profile?.department ?? '').isNotEmpty)
                  data.profile!.department,
              ].join(' • ')
            : l.t('browseOnlyLogin');
    return Scaffold(
      appBar: AppBar(
        title: Text(l.t('more')),
        actions: [LangToggle(lang: data.lang, onChanged: data.onLangChange)],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        children: [
          // Profile header card.
          Material(
            borderRadius: BorderRadius.circular(22),
            clipBehavior: Clip.antiAlias,
            child: Ink(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [kGreen700, kGreen900],
                ),
              ),
              child: InkWell(
                onTap: () => Navigator.of(context).push(_SmoothRoute(
                    builder: (_) => ProfilePage(data: data))),
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(3),
                        decoration: const BoxDecoration(
                            color: Colors.white, shape: BoxShape.circle),
                        child: CircleAvatar(
                          radius: 30,
                          backgroundColor: const Color(0xFFE7F6E9),
                          child: Text(data.profile?.avatar ?? '👤',
                              style: const TextStyle(fontSize: 30)),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold)),
                            const SizedBox(height: 3),
                            Text(subtitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    color: Colors.white70, fontSize: 13)),
                            const SizedBox(height: 6),
                            Text(l.t('viewProfile'),
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700)),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right, color: Colors.white),
                    ],
                  ),
                ),
              ),
            ),
          ),
          _sectionLabel(l.t('explore')),
          _group([
            _row(
              icon: Icons.eco,
              title: l.t('database'),
              subtitle:
                  '${l.t('speciesCount').replaceAll('{count}', '${data.species.length}')} · ${l.t('plantsCount').replaceAll('{count}', '${data.plants.length}')}',
              onTap: () => Navigator.of(context).push(_SmoothRoute(
                  builder: (_) => PlantListPage(data: data))),
            ),
            _row(
              icon: Icons.favorite,
              title: l.t('favorites'),
              subtitle: l
                  .t('plantsCount')
                  .replaceAll('{count}', '${data.favorites.length}'),
              divider: false,
              onTap: () => Navigator.of(context).push(_SmoothRoute(
                  builder: (_) =>
                      PlantListPage(data: data, favoritesOnly: true))),
            ),
          ]),
          _sectionLabel(l.t('preferences')),
          _group([
            _row(
              icon: Icons.language,
              title: l.t('language'),
              trailing: SegmentedButton<int>(
                style: SegmentedButton.styleFrom(
                    visualDensity: VisualDensity.compact),
                segments: const [
                  ButtonSegment(value: 0, label: Text('EN')),
                  ButtonSegment(value: 1, label: Text('বাংলা')),
                ],
                selected: {data.lang},
                onSelectionChanged: (v) => data.onLangChange(v.first),
              ),
            ),
            _row(
              icon: Icons.notifications_outlined,
              title: l.t('notificationSettings'),
              subtitle: l.t('notificationSettingsSub'),
              divider: false,
              onTap: () => Navigator.of(context).push(_SmoothRoute(
                  builder: (_) => NotificationSettingsPage(data: data))),
            ),
          ]),
          _sectionLabel(l.t('dataSection')),
          _group([
            _row(
              icon: Icons.refresh,
              title: l.t('refresh'),
              subtitle: data.queuedCount > 0
                  ? l.t('waitingSyncSub').replaceAll(
                      '{count}', '${data.queuedCount}')
                  : l.t('refreshSub'),
              onTap: () async {
                // Manual refresh once per 12 hours; live data
                // already updates in real time (item 14).
                final prefs = await SharedPreferences.getInstance();
                final last = prefs.getInt('manual_refresh_at') ?? 0;
                final next = last +
                    const Duration(hours: 12).inMilliseconds;
                final now = DateTime.now().millisecondsSinceEpoch;
                if (now < next) {
                  if (context.mounted) {
                    final left = Duration(milliseconds: next - now);
                    snack(
                        context,
                        l
                            .t('refreshWait')
                            .replaceAll(
                                '{hours}',
                                '${left.inHours}h '
                                '${left.inMinutes.remainder(60)}m'));
                  }
                  return;
                }
                await prefs.setInt('manual_refresh_at', now);
                await data.onRefresh();
                if (context.mounted) snack(context, l.t('refreshed'));
              },
            ),
            _row(
              icon: Icons.school,
              title: l.t('changeCampus'),
              subtitle: l.t('govtEdwardCollegePabna'),
              divider: false,
              onTap: data.onResetCampus,
            ),
          ]),
          if (data.isAdmin) ...[
            _sectionLabel(l.t('admin')),
            _group([
              _row(
                icon: Icons.admin_panel_settings,
                title: '${l.t('admin')} · ${l.t('pendingApprovals')}',
                subtitle: l
                    .t('adminCounts')
                    .replaceAll(
                        '{plants}',
                        '${data.adminPlants.where((p) => p.isPending || p.isNeedAttention).length}')
                    .replaceAll(
                        '{reports}',
                        '${data.adminReports.where((r) => r.status == PlantStatus.pending).length}'),
                onTap: () => Navigator.of(context).push(_SmoothRoute(
                    builder: (_) => AdminPage(data: data))),
              ),
              _row(
                icon: Icons.cloud_upload_outlined,
                title: l.t('backupNow'),
                subtitle: l.t('backupNowSub'),
                divider: false,
                onTap: () => Navigator.of(context).push(_SmoothRoute(
                    builder: (_) => BackupPage(data: data))),
              ),
            ]),
          ],
          _sectionLabel(l.t('appInfo')),
          _group([
            _row(
              icon: Icons.system_update_alt,
              title: l.t('updateApp'),
              subtitle: '${l.t('version').replaceAll('{version}', kAppVersion)}',
              onTap: () => Navigator.of(context).push(_SmoothRoute(
                  builder: (_) => UpdateAppPage(data: data))),
            ),
            _row(
              icon: Icons.info_outline,
              title: l.t('about'),
              subtitle: l
                  .t('version')
                  .replaceAll('{version}', kAppVersion),
              onTap: () => Navigator.of(context).push(_SmoothRoute(
                  builder: (_) => AboutPage(data: data))),
            ),
            _row(
              icon: Icons.person_outline,
              title: l.t('developer'),
              subtitle: 'Md Tayhid Hasan',
              onTap: () => Navigator.of(context).push(_SmoothRoute(
                  builder: (_) => DeveloperPage(data: data))),
            ),
            _row(
              icon: Icons.apps,
              title: l.t('moreApps'),
              subtitle: l.t('moreAppsSub'),
              onTap: () => Navigator.of(context).push(_SmoothRoute(
                  builder: (_) => MoreAppsPage(data: data))),
            ),
            _row(
              icon: Icons.description_outlined,
              title: l.t('license'),
              subtitle: 'PolyForm Noncommercial 1.0.0',
              onTap: () => Navigator.of(context).push(_SmoothRoute(builder: (_) => LicensePage(data: data))),
            ),
            _row(
              icon: Icons.privacy_tip_outlined,
              title: l.t('privacyPolicy'),
              divider: false,
              onTap: () => Navigator.of(context).push(_SmoothRoute(builder: (_) => PrivacyPage(data: data))),
            ),
          ]),
          const SizedBox(height: 22),
          if (data.isSignedIn)
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999)),
              ),
              onPressed: () async {
                await data.repo.signOut();
                data.onAuthChanged();
              },
              icon: const Icon(Icons.logout),
              label: Text(l.t('logout')),
            )
          else
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: kGreen700,
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999)),
              ),
              onPressed: () => Navigator.of(context).push(_SmoothRoute(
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

/// More Apps / Websites: all tayhidofficial GitHub repos except
/// tayhidofficial.github.io. Live from GitHub API, hardcoded
/// fallback when offline.
class _RepoLogo extends StatelessWidget {
  final String name; final String url;
  const _RepoLogo({required this.name, required this.url});
  @override Widget build(BuildContext context) {
    if (name.toLowerCase().contains('campus')) {
      return ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.asset('assets/icon/app_icon_1024.png', width: 44, height: 44, fit: BoxFit.cover));
    }
    final repo = url.split('/').last;
    final candidates = [
      'https://raw.githubusercontent.com/tayhidofficial/$repo/main/assets/logos/logo.png',
      'https://raw.githubusercontent.com/tayhidofficial/$repo/main/assets/icon/app_icon_1024.png',
      'https://raw.githubusercontent.com/tayhidofficial/$repo/main/docs/assets/app-icon.png',
      'https://raw.githubusercontent.com/tayhidofficial/$repo/main/assets/logos/developer.png',
      'https://opengraph.githubassets.com/1/tayhidofficial/$repo',
    ];
    Widget attempt(int i) => i >= candidates.length
        ? Container(width: 44, height: 44, color: kGreen100, child: const Icon(Icons.code, color: kGreen800))
        : Image.network(candidates[i], width: 44, height: 44, fit: BoxFit.cover, errorBuilder: (_, __, ___) => attempt(i + 1));
    return ClipRRect(borderRadius: BorderRadius.circular(10), child: attempt(0));
  }
}

class UpdateAppPage extends StatefulWidget {
  final AppData data; const UpdateAppPage({super.key, required this.data});
  @override State<UpdateAppPage> createState() => _UpdateAppPageState();
}
class _UpdateAppPageState extends State<UpdateAppPage> {
  bool _checking = true; _UpdateInfo? _info; bool _unknown = false;
  @override void initState() { super.initState(); _check(); }
  Future<void> _check() async {
    setState(() { _checking = true; _unknown = false; });
    final r = await checkForAppUpdate();
    if (!mounted) return;
    setState(() { _checking = false; _info = r.info; _unknown = r.state == _UpdateState.unknown; });
  }
  @override Widget build(BuildContext context) {
    final l = widget.data.l;
    const features = ['Flora exploration map with navigation','Photo species suggestion + GBIF/iNaturalist data','Bangla / English','Contributions with admin approval','Statistics, distribution map & taxonomy','Free, source available, no ads'];
    return Scaffold(appBar: AppBar(title: Text(l.t('updateApp'))), body: ListView(padding: const EdgeInsets.all(18), children: [
      Center(child: ClipRRect(borderRadius: BorderRadius.circular(20), child: Image.asset('assets/icon/app_icon_1024.png', width: 92, height: 92, fit: BoxFit.cover))),
      const SizedBox(height: 12),
      Text('Campus Flora Explorer v$kAppVersion', textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 16),
      Text(l.t('appFeatures'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
      for (final f in features) ListTile(dense: true, leading: const Icon(Icons.check_circle, color: kGreen700), title: Text(f)),
      const SizedBox(height: 18),
      if (_checking) const Center(child: CircularProgressIndicator(color: kGreen700))
      else if (_info != null) ...[
        Text(l.t('updateAvailableVersion').replaceAll('{version}', _info!.version), style: const TextStyle(fontWeight: FontWeight.w800, color: kGreen800)),
        if (_info!.notes.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_info!.notes.length > 600 ? '${_info!.notes.substring(0,600)}…' : _info!.notes)),
        const SizedBox(height: 14),
        FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: kGreen700, padding: const EdgeInsets.symmetric(vertical: 15)),
          onPressed: () => launchUrl(Uri.parse(_info!.downloadUrl), mode: LaunchMode.externalApplication),
          icon: const Icon(Icons.download), label: Text('${l.t('update')} v${_info!.version}')),
      ] else ...[
        Text(_unknown ? l.t('updateCheckUnavailable') : l.t('noUpdateAvailable'), style: const TextStyle(fontWeight: FontWeight.w800, color: kGreen800)),
        if (!_unknown) Text(l.t('youHaveLatest'), style: const TextStyle(color: Colors.black54)),
        const SizedBox(height: 14),
        OutlinedButton.icon(onPressed: _check, icon: const Icon(Icons.refresh), label: Text(l.t('checkAgain'))),
      ],
    ]));
  }
}

class MoreAppsPage extends StatefulWidget {
  final AppData data;
  const MoreAppsPage({super.key, required this.data});
  @override
  State<MoreAppsPage> createState() => _MoreAppsPageState();
}

class _MoreAppsPageState extends State<MoreAppsPage> {
  List<(String, String, String)> _repos = const [
    (
      'GPS Camera Pro',
      'GPS-stamped photos and videos, free and ad-free.',
      'https://github.com/tayhidofficial/gps-camera-pro'
    ),
    (
      'Campus Flora Explorer',
      'Flora exploration map of Government Edward College, Pabna.',
      'https://github.com/tayhidofficial/campus-flora-explorer'
    ),
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await http
          .get(Uri.parse(
              'https://api.github.com/users/tayhidofficial/repos?per_page=100&sort=updated'))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return;
      final list = jsonDecode(res.body) as List;
      final repos = <(String, String, String)>[];
      for (final e in list) {
        final m = Map<String, dynamic>.from(e as Map);
        final name = (m['name'] ?? '').toString();
        if (name.isEmpty || name == 'tayhidofficial.github.io') continue;
        repos.add((
          name,
          (m['description'] ?? '').toString(),
          (m['html_url'] ?? '').toString()
        ));
      }
      if (repos.isNotEmpty && mounted) setState(() => _repos = repos);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.data.l;
    return Scaffold(
      appBar: AppBar(title: Text(l.t('moreApps'))),
      body: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: _repos.length,
        itemBuilder: (context, i) {
          final (name, desc, url) = _repos[i];
          return Card(
            child: ListTile(
              leading: _RepoLogo(name: name, url: url),
              title: Text(name,
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: desc.isEmpty ? null : Text(desc),
              trailing: const Icon(Icons.open_in_new, size: 18),
              onTap: () => launchUrl(Uri.parse(url),
                  mode: LaunchMode.externalApplication),
            ),
          );
        },
      ),
    );
  }
}

class LicensePage extends StatelessWidget {
  final AppData data;
  const LicensePage({super.key, required this.data});
  @override
  Widget build(BuildContext context) {
    final l = data.l;
    const credit = 'Campus Flora Explorer by Md Tayhid Hasan — https://github.com/tayhidofficial/campus-flora-explorer — Licensed under PolyForm Noncommercial 1.0.0. Required Notice: Copyright 2026 Md Tayhid Hasan.';
    return Scaffold(appBar: AppBar(title: Text(l.t('license'))), body: ListView(padding: const EdgeInsets.all(18), children: [
      Text(l.t('licenseSummary')), const SizedBox(height: 14), Text(l.t('licenseBody')),
      const SizedBox(height: 20), const SelectableText(credit),
      const SizedBox(height: 12),
      FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: kGreen700),
        onPressed: () async { await Clipboard.setData(const ClipboardData(text: credit)); if (context.mounted) snack(context, l.t('creditCopied')); },
        icon: const Icon(Icons.copy), label: Text(l.t('copyCredit'))),
    ]));
  }
}
class PrivacyPage extends StatelessWidget {
  final AppData data;
  const PrivacyPage({super.key, required this.data});
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: Text(data.l.t('privacyPolicy'))),
    body: ListView(padding: const EdgeInsets.all(18), children: [Text(data.l.t('privacyBody'))]));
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
          Text(data.l.t('govtEdwardCollegePabna'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.black54)),
          const SizedBox(height: 16),
          Text(data.l.t('aboutBody')),
          const SizedBox(height: 18),
          Text(data.l.t('dataSourcesCredits'),
              style: const TextStyle(
                  fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          _credit(context, 'GBIF', data.l.t('gbifDesc'),
              'https://www.gbif.org'),
          _credit(context, 'iNaturalist', data.l.t('inatDesc'),
              'https://www.inaturalist.org'),
          _credit(context, 'Wikipedia', data.l.t('wikiDesc'),
              'https://www.wikipedia.org'),
          _credit(context, 'POWO — Plants of the World Online (Kew)',
              data.l.t('powoDesc'), 'https://powo.science.kew.org'),
          _credit(context, 'OpenStreetMap / Esri', data.l.t('osmDesc'),
              'https://www.openstreetmap.org'),
          _credit(context, 'CARTO', data.l.t('cartoDesc'),
              'https://carto.com/basemaps'),
          _credit(context, 'Open-Meteo', data.l.t('openMeteoDesc'),
              'https://open-meteo.com'),
          _credit(context, 'NOAA Space Weather Prediction Center',
              data.l.t('noaaDesc'), 'https://www.swpc.noaa.gov'),
          _credit(context, 'Pl@ntNet', data.l.t('plantnetDesc'),
              'https://plantnet.org'),
          _credit(context, 'OSRM', data.l.t('osrmDesc'),
              'https://project-osrm.org'),
          const SizedBox(height: 14),
          Text(data.l.t('privacyLimits'),
              style: const TextStyle(
                  fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text(data.l.t('privacyBody')),
          const SizedBox(height: 14),
          Text(data.l.t('license'),
              style: const TextStyle(
                  fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text(data.l.t('licenseBody')),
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
        onTap: () => openLink(context, url, lang: data.lang),
      );
}

class DeveloperPage extends StatelessWidget {
  final AppData data;
  const DeveloperPage({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final l = data.l;
    return Scaffold(
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          // Header (developer-v2): welcome background, green
          // overlay, hologram exactly as supplied.
          SizedBox(
            height: 350,
            width: double.infinity,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.asset('assets/images/welcome_bg.webp',
                    fit: BoxFit.cover),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        kGreen900.withOpacity(0.45),
                        kGreen900.withOpacity(0.72),
                      ],
                    ),
                  ),
                ),
                SafeArea(
                  bottom: false,
                  child: Column(
                    children: [
                      Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.arrow_back,
                                color: Colors.white),
                            onPressed: () =>
                                Navigator.of(context).maybePop(),
                          ),
                          Text(l.t('developer'),
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 19,
                                  fontWeight: FontWeight.bold)),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Image.asset('assets/logos/developer.png',
                          height: 148, fit: BoxFit.contain),
                      const SizedBox(height: 10),
                      const Text('Md Tayhid Hasan',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 27,
                              fontWeight: FontWeight.bold,
                              shadows: [
                                Shadow(color: Colors.black45, blurRadius: 6)
                              ])),
                      const SizedBox(height: 3),
                      const Text('@tayhidofficial',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: Color(0xFFB9F0C0),
                              fontSize: 16,
                              fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Text(l.t('studentDeveloperBangladesh'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 14.5)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            child: Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFFDCE8DC)),
              ),
              child: Text(
                l.t('developerBioShort'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 15.5, height: 1.5),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: Row(
              children: [
                _social(context, 'assets/logos/icon-github.png', 'GitHub',
                    'https://github.com/tayhidofficial'),
                const SizedBox(width: 10),
                _social(context, 'assets/logos/icon-linkedin.png',
                    'LinkedIn',
                    'https://www.linkedin.com/in/tayhidofficial'),
                const SizedBox(width: 10),
                _social(context, 'assets/logos/icon-orcid.png', 'ORCID',
                    'https://orcid.org/0009-0000-3300-8736'),
                const SizedBox(width: 10),
                _social(context, 'assets/logos/icon-portfolio.png',
                    'Portfolio', 'https://tayhidofficial.github.io'),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 16),
              decoration: BoxDecoration(
                color: kGreen900,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                children: [
                  Text('Campus Flora Explorer  v$kAppVersion',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.bold)),
                  const SizedBox(height: 5),
                  Text('${l.t('freeSource')}${l.t('noAds')}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: Color(0xFFB9F0C0), fontSize: 13.5)),
                ],
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 16, 20, 32),
            child: Text('© 2026 Md Tayhid Hasan',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.black54)),
          ),
        ],
      ),
    );
  }

  Widget _social(
          BuildContext context, String asset, String label, String url) =>
      Expanded(
        child: Material(
          color: const Color(0xFFEAF7EC),
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => openLink(context, url, lang: data.lang),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 2),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFCBE6CF)),
              ),
              child: Column(
                children: [
                  Image.asset(asset, width: 38, height: 38),
                  const SizedBox(height: 6),
                  Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.bold)),
                ],
              ),
            ),
          ),
        ),
      );
}
