import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salary_farming/app_store.dart';
import 'package:salary_farming/format.dart';
import 'package:salary_farming/home_widget_sync.dart';
import 'package:salary_farming/main.dart';
import 'package:salary_farming/models.dart';
import 'package:salary_farming/salary_calculator.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// iOS 위젯(SalaryWidget.swift)과 같은 계산: 예상 실수령 × 주기가 지난 비율.
double widgetEarned(List<Map<String, Object>> months, DateTime t) {
  final now = t.millisecondsSinceEpoch / 1000;
  final m = months.firstWhere(
    (m) => (m['start'] as int) <= now && now < (m['end'] as int),
  );
  final start = m['start'] as int, end = m['end'] as int;
  return (m['expected'] as int) * (now - start) / (end - start);
}

const _office = WorkSettings(
  payAmount: 3000000,
  payBasis: PayBasis.monthlyNet,
  workWeekdays: {1, 2, 3, 4, 5},
  startMinute: 9 * 60,
  endMinute: 18 * 60,
  breakStartMinute: 12 * 60,
  breakEndMinute: 13 * 60,
);

void main() {
  test('위젯 금액은 홈의 월 누적 월급과 같고, 다음 달로 넘어가도 이어진다', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore(clock: () => DateTime(2026, 11, 26, 9));
    await store.load();
    await store.saveSettings(_office);
    final months = widgetMonths(store);
    expect(months, hasLength(3));
    for (final t in [
      DateTime(2026, 11, 26, 3), // 근무 전 새벽에도 오른다
      DateTime(2026, 11, 26, 15),
      DateTime(2026, 12, 25, 22), // 앱을 열지 않고 다음 달
    ]) {
      expect(
        widgetEarned(months, t),
        closeTo(3000000 * SalaryCalculator.monthElapsedRatio(t), 0.01),
      );
    }
  });

  test('월간 결산·결산 이미지의 기본 수익은 홈의 월 누적 월급과 같다', () async {
    SharedPreferences.setMockInitialValues({});
    // 11월에 설정해 11/1부터 적용, 지금은 12/1 16:05.
    var clock = DateTime(2026, 11, 26, 9);
    final store = AppStore(clock: () => clock);
    await store.load();
    await store.saveSettings(_office);
    final now = DateTime(2026, 12, 1, 16, 5);
    clock = now;
    final home =
        SalaryCalculator.expectedInMonth(_office, now) *
        SalaryCalculator.monthElapsedRatio(now);
    expect(store.monthTotals(now).salary, home.floor());
    // 끝난 달은 근무일 하루치 합(= 그 달 실수령 전부)이다.
    expect(
      store.monthTotals(DateTime(2026, 11, 1)).salary,
      closeTo(3000000, 1),
    );
  });

  testWidgets('누적 월급 제목 옆 ⓘ 를 누르면 오늘의 총 수확보다 적을 수 있는 이유를 알려 준다', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final store = AppStore(clock: () => DateTime(2026, 12, 1, 16, 5));
    await store.load();
    await store.saveSettings(_office);
    await tester.pumpWidget(SalaryFarmingApp(store: store));
    await tester.pump(const Duration(seconds: 1));

    expect(find.byIcon(Icons.info_outline), findsOneWidget);
    await tester.tap(find.byIcon(Icons.info_outline));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('누적 월급은 이렇게 쌓여요'), findsOneWidget);
    expect(find.textContaining(keepWords('31일 동안 24시간 고르게')), findsOneWidget);
    expect(find.textContaining(keepWords('오늘의 총 수확보다 적게 보일 수 있어요')), findsOneWidget);
    await tester.tap(find.text('확인'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('누적 월급은 이렇게 쌓여요'), findsNothing);
  });
}
