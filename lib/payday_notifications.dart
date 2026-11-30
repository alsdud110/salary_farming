import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'app_store.dart';
import 'models.dart';
import 'salary_calculator.dart';

/// 앞으로 울릴 급여일 알림 시각들. 급여일 [minute] 분(자정 기준)에 울린다.
/// 이미 지난 시각은 빼고 [count]개까지. 급여일을 지정하지 않았으면 빈 목록.
List<DateTime> upcomingPaydayAlerts(
  Payday? payday,
  DateTime now,
  int minute, {
  int count = 6,
}) {
  if (payday == null) return [];
  DateTime at(DateTime day) =>
      DateTime(day.year, day.month, day.day, minute ~/ 60, minute % 60);
  final list = <DateTime>[];
  var period = PayPeriod.of(payday, now);
  // 오늘이 급여일이면 이번 주기의 첫날(=오늘)도 후보다.
  final today = at(period.start);
  if (today.isAfter(now)) list.add(today);
  while (list.length < count) {
    list.add(at(period.end));
    period = period.next;
  }
  return list;
}

/// 알림 제목·본문. 금액은 잠금 화면에 보일 수 있어 넣지 않는다.
({String title, String body}) paydayMessage(PayCycle cycle) => (
  title: '오늘은 ${cycle.label}날이에요',
  // 사용자가 정한 문구라 느낌표를 남긴다.
  body: '파밍한 ${cycle.label}이 들어오는 날이에요!',
);

/// 급여일 알림. 서버 없이 기기 안에서 미리 예약해 둔다.
/// 앱을 열 때와 급여일·알림 설정이 바뀔 때마다 앞으로 몇 번치를 다시 예약한다.
class PaydayNotifications {
  PaydayNotifications._();

  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;
  static String? _lastKey;

  static const _channelId = 'payday';
  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      _channelId,
      '급여일 알림',
      channelDescription: '월급날·주급날 아침에 알려 드려요',
      icon: 'ic_notification',
      importance: Importance.high,
      priority: Priority.high,
    ),
    iOS: DarwinNotificationDetails(),
  );

  static bool get _supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static Future<bool> _init() async {
    if (_ready) return true;
    if (!_supported) return false;
    try {
      tzdata.initializeTimeZones();
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_notification'),
          // 권한은 앱을 열 때가 아니라 알림을 켤 때 묻는다.
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestSoundPermission: false,
            requestBadgePermission: false,
          ),
        ),
      );
      _ready = true;
    } on MissingPluginException {
      // 테스트 등 알림 플러그인이 없는 환경.
    } catch (e) {
      debugPrint('알림을 준비하지 못했습니다: $e');
    }
    return _ready;
  }

  /// 알림 권한을 묻는다. 허락했으면 true. 알림을 쓸 수 없는 환경(테스트)도 true 로 둔다.
  static Future<bool> requestPermission() async {
    if (!_supported) return true;
    if (!await _init()) return true;
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        return await _plugin
                .resolvePlatformSpecificImplementation<
                  AndroidFlutterLocalNotificationsPlugin
                >()
                ?.requestNotificationsPermission() ??
            false;
      }
      return await _plugin
              .resolvePlatformSpecificImplementation<
                IOSFlutterLocalNotificationsPlugin
              >()
              ?.requestPermissions(alert: true, sound: true, badge: false) ??
          false;
    } catch (e) {
      debugPrint('알림 권한을 묻지 못했습니다: $e');
      return false;
    }
  }

  /// 지금 설정대로 알림을 다시 예약한다. 설정과 날짜가 그대로면 건너뛴다
  /// (앱을 오래 켜 둬도 하루에 한 번은 앞으로 몇 번치를 다시 채운다).
  static Future<void> sync(AppStore store) async {
    final payday = store.currentSettings?.payday;
    final on = store.paydayAlert && payday != null;
    final key = on
        ? '${payday.toJson()}/${store.paydayAlertMinute}/${dateOnly(store.now())}'
        : 'off';
    if (key == _lastKey) return;
    _lastKey = key;
    if (!await _init()) return;
    try {
      await _plugin.cancelAll();
      if (!on) return;
      final message = paydayMessage(payday.cycle);
      final times = upcomingPaydayAlerts(
        payday,
        store.now(),
        store.paydayAlertMinute,
      );
      for (var i = 0; i < times.length; i++) {
        await _plugin.zonedSchedule(
          id: 100 + i,
          // 기기 시각으로 정한 순간을 그대로 예약한다(UTC 로 바꿔도 같은 순간).
          scheduledDate: tz.TZDateTime.from(times[i], tz.UTC),
          notificationDetails: _details,
          // 정확한 알람 권한 없이 예약한다. 몇 분 늦을 수 있지만 급여일 아침 알림에는 충분하다.
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          title: message.title,
          body: message.body,
        );
      }
    } catch (e) {
      // 다음에 다시 시도하게 한다.
      _lastKey = null;
      debugPrint('급여일 알림을 예약하지 못했습니다: $e');
    }
  }
}
