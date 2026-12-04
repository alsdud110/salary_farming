import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'app_store.dart';
import 'models.dart';
import 'salary_calculator.dart';

const _channel = MethodChannel('salary_farming/widget');

/// 누적 카드·위젯 제목.
String periodTitleOf(PayPeriod period) => switch (period.cycle) {
  null => '${period.start.month}월 누적 월급',
  PayCycle.monthly => '이번 달 누적 월급',
  PayCycle.weekly => '이번 주 누적 주급',
};

/// 홈 화면 위젯(오늘의 총 수확)이 앱을 열지 않아도 계산할 수 있게 넘기는 하루별 데이터.
/// 세금·근무일·공휴일 계산은 앱에서 끝내고, 위젯은 홈과 같은
/// "하루치 × 출근~퇴근 중 지난 비율 + 오늘 파밍 수익"만 계산한다.
/// 오늘부터 [days]일치를 미리 넘기므로 앱을 열지 않아도 날이 바뀌면 이어서 계산한다.
/// 쉬는 날은 pay 0. 파밍 수익(bonus)은 오늘만 넣는다(적립할 때마다 다시 넘긴다).
List<Map<String, Object>> widgetDays(AppStore store, {int days = 14}) {
  final current = store.currentSettings;
  if (current == null) return [];
  final now = store.now();
  final today = dateOnly(now);
  int sec(DateTime d) => d.millisecondsSinceEpoch ~/ 1000;
  return [
    for (var i = 0; i < days; i++)
      () {
        final day = DateTime(today.year, today.month, today.day + i);
        final s = store.settingsFor(day) ?? current;
        return <String, Object>{
          'day': sec(day),
          'start': sec(
            DateTime(day.year, day.month, day.day, 0, s.startMinute),
          ),
          'end': sec(DateTime(day.year, day.month, day.day, 0, s.endMinute)),
          'pay': SalaryCalculator.dailyPay(s, day).round(),
          'bonus': i == 0 ? store.benefitBetween(day, day) : 0,
        };
      }(),
  ];
}

/// 위젯 데이터를 iOS 공유 저장소(AppDelegate)·안드로이드 SharedPreferences(MainActivity)에 쓰고 위젯을 다시 그리게 한다.
Future<void> syncHomeWidget(AppStore store) async {
  if (defaultTargetPlatform != TargetPlatform.iOS &&
      defaultTargetPlatform != TargetPlatform.android) {
    return;
  }
  try {
    await _channel.invokeMethod('update', jsonEncode(widgetDays(store)));
  } on MissingPluginException {
    // 테스트 등 위젯이 없는 환경.
  } on PlatformException catch (e) {
    debugPrint('위젯 데이터를 쓰지 못했습니다: $e');
  }
}
