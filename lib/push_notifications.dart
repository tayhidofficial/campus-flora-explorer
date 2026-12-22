import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Free banner push notifications via Firebase Cloud Messaging
/// (Spark plan, no card). Broadcast topics only — no device-token
/// table needed. Everything is guarded: until google-services.json
/// is committed and the send-push Edge Function is deployed, this
/// silently does nothing and in-app notifications still work.
@pragma('vm:entry-point')
Future<void> _backgroundHandler(RemoteMessage message) async {
  // Notification-payload messages are shown by Android itself
  // when the app is closed/background; nothing to do here.
}

final FlutterLocalNotificationsPlugin _local =
    FlutterLocalNotificationsPlugin();

Future<void> initPushNotifications() async {
  try {
    await Firebase.initializeApp();
    FirebaseMessaging.onBackgroundMessage(_backgroundHandler);
    final messaging = FirebaseMessaging.instance;
    await messaging.requestPermission(alert: true, badge: true, sound: true);

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    await _local.initialize(
        const InitializationSettings(android: androidInit));
    const channel = AndroidNotificationChannel(
      'campus_flora',
      'Campus Flora Explorer',
      description: 'New plants and flowering season alerts',
      importance: Importance.high,
    );
    await _local
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(channel);

    // Foreground: show a banner ourselves (FCM does not display
    // notification messages while the app is open).
    FirebaseMessaging.onMessage.listen((message) {
      final n = message.notification;
      if (n == null) return;
      _local.show(
        message.hashCode,
        n.title,
        n.body,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'campus_flora',
            'Campus Flora Explorer',
            importance: Importance.high,
            priority: Priority.high,
          ),
        ),
      );
    });

    await syncPushTopics();
  } catch (_) {
    // Firebase not configured yet: in-app notifications only.
  }
}

/// Subscribe/unsubscribe broadcast topics from the same toggles as
/// Settings > Notifications.
Future<void> syncPushTopics() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final all = prefs.getBool('notifications_all_enabled') ?? true;
    final newPlant =
        prefs.getBool('notifications_new_plant_enabled') ?? true;
    final flowering =
        prefs.getBool('notifications_flowering_enabled') ?? true;
    final messaging = FirebaseMessaging.instance;
    if (all && newPlant) {
      await messaging.subscribeToTopic('new_plants');
    } else {
      await messaging.unsubscribeFromTopic('new_plants');
    }
    if (all && flowering) {
      await messaging.subscribeToTopic('flowering');
    } else {
      await messaging.unsubscribeFromTopic('flowering');
    }
  } catch (_) {}
}
