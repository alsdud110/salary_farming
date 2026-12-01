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

/// 홈 화면 위젯이 앱을 열지 않아도 계산할 수 있게 넘기는 주기별 예상 실수령.
/// 세금 계산은 앱에서 끝내고, 위젯은 홈의 누적 카드와 같은
/// "예상 실수령 × 주기가 지난 비율"만 계산한다.
/// 주기는 급여일을 따른다(지정 안 함이면 달력의 한 달). 앞으로 몇 주기를 미리 넘기므로
/// 주기가 바뀌어도 앱을 열지 않고 이어서 오른다(월급·한 달 3주기, 주급 13주기).
List<Map<String, Object>> widgetMonths(AppStore store, {int? count}) {
  final s = store.currentSettings;
  if (s == null) return [];
  final now = store.now();
  int sec(DateTime d) => d.millisecondsSinceEpoch ~/ 1000;
  final n = count ?? (s.payday?.cycle == PayCycle.weekly ? 13 : 3);
  var period = PayPeriod.of(s.payday, now);
  final list = <Map<String, Object>>[];
  for (var i = 0; i < n; i++) {
    list.add({
      'start': sec(period.start),
      'end': sec(period.end),
      'expected': SalaryCalculator.expectedInPeriod(s, period).round(),
      'title': periodTitleOf(period),
    });
    period = period.next;
  }
  return list;
}

/// 위젯 데이터를 iOS 공유 저장소에 쓰고 위젯을 다시 그리게 한다.
Future<void> syncHomeWidget(AppStore store) async {
  if (defaultTargetPlatform != TargetPlatform.iOS) return;
  try {
    await _channel.invokeMethod('update', jsonEncode(widgetMonths(store)));
  } on MissingPluginException {
    // 테스트 등 위젯이 없는 환경.
  } on PlatformException catch (e) {
    debugPrint('위젯 데이터를 쓰지 못했습니다: $e');
  }
}
