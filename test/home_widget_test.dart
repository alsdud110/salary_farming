import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salary_farming/app_store.dart';
import 'package:salary_farming/format.dart';
import 'package:salary_farming/home_widget_sync.dart';
import 'package:salary_farming/main.dart';
import 'package:salary_farming/models.dart';
import 'package:salary_farming/salary_calculator.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// iOS 위젯(SalaryWidget.swift)과 같은 계산: 하루치 × 출근~퇴근 중 지난 비율 + 오늘 파밍 수익.
double widgetTotal(List<Map<String, Object>> days, DateTime t) {
  final now = t.millisecondsSinceEpoch / 1000;
  final d = days.firstWhere(
    (d) => (d['day'] as int) <= now && now < (d['day'] as int) + 86400,
  );
  final start = d['start'] as int, end = d['end'] as int;
  final ratio = ((now - start) / (end - start)).clamp(0.0, 1.0);
  return (d['pay'] as int) * ratio + (d['bonus'] as int);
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
  test('위젯 금액은 홈의 오늘의 총 수확과 같고, 앱을 열지 않아도 날이 바뀌면 이어진다', () async {
    SharedPreferences.setMockInitialValues({});
    var clock = DateTime(2026, 12, 23, 10);
    final store = AppStore(clock: () => clock);
    await store.load();
    await store.saveSettings(_office);
    await store.credit(store.templates.first); // 오늘 파밍 2,000원
    final days = widgetDays(store);
    expect(days, hasLength(14));
    // 하루치 = 300만 ÷ 12월 근무일 22일
    expect(days.first['pay'], (3000000 / 22).round());
    expect(days.first['bonus'], 2000);
    for (final t in [
      DateTime(2026, 12, 23, 8), // 출근 전: 파밍 수익만
      DateTime(2026, 12, 23, 12, 30), // 점심에도 오른다
      DateTime(2026, 12, 23, 19), // 퇴근 후: 하루치 + 파밍 수익
    ]) {
      clock = t;
      final home = store.totals(t, t, at: t);
      expect(widgetTotal(days, t), closeTo(home.salary + home.benefit, 1));
    }
    // 앱을 열지 않고 다음 날: 파밍 수익은 오늘만이라 0부터
    expect(
      widgetTotal(days, DateTime(2026, 12, 24, 13, 30)),
      closeTo((days[1]['pay'] as int) * 0.5, 0.01),
    );
    // 성탄절·주말은 쉬는 날
    expect(days[2]['pay'], 0);
    expect(days[3]['pay'], 0);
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
    expect(
      find.textContaining(keepWords('오늘의 총 수확보다 적게 보일 수 있어요')),
      findsOneWidget,
    );
    await tester.tap(find.text('확인'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('누적 월급은 이렇게 쌓여요'), findsNothing);
  });
}
