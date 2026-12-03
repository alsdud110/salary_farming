import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salary_farming/app_store.dart';
import 'package:salary_farming/format.dart';
import 'package:salary_farming/home_widget_sync.dart';
import 'package:salary_farming/main.dart';
import 'package:salary_farming/models.dart';
import 'package:salary_farming/payday_notifications.dart';
import 'package:salary_farming/salary_calculator.dart';
import 'package:shared_preferences/shared_preferences.dart';

WorkSettings _settings({
  PayBasis basis = PayBasis.monthlyNet,
  int amount = 3000000,
  Payday? payday,
}) => WorkSettings(
  jobType: basis == PayBasis.hourly ? JobType.partTime : JobType.fullTime,
  payBasis: basis,
  payAmount: amount,
  workWeekdays: const {1, 2, 3, 4, 5},
  startMinute: 9 * 60,
  endMinute: 18 * 60,
  breakStartMinute: 12 * 60,
  breakEndMinute: 13 * 60,
  payday: payday,
);

void main() {
  group('급여 주기', () {
    test('지정 안 함은 달력의 한 달(1일~말일)', () {
      final p = PayPeriod.of(null, DateTime(2026, 11, 30, 15));
      expect(p.start, DateTime(2026, 11, 1));
      expect(p.end, DateTime(2026, 12, 1));
      expect(p.lastShownDay, DateTime(2026, 11, 30));
    });

    test('월급 10일: 지난 월급날 ~ 이번 월급날, 월급날 당일은 새 주기', () {
      const payday = Payday.monthly(10);
      final p = PayPeriod.of(payday, DateTime(2026, 11, 30, 15));
      expect(p.start, DateTime(2026, 11, 10));
      expect(p.end, DateTime(2026, 12, 10));
      expect(p.lastShownDay, DateTime(2026, 12, 10));
      expect(p.daysUntilEnd(DateTime(2026, 11, 30, 15)), 10);

      final payDay = PayPeriod.of(payday, DateTime(2026, 12, 10, 9));
      expect(payDay.start, DateTime(2026, 12, 10));
      expect(payDay.end, DateTime(2027, 1, 10));

      // 월급날 전날 밤에는 거의 다 찼다.
      expect(
        p.elapsedRatio(DateTime(2026, 12, 9, 23, 59)),
        greaterThan(0.99),
      );
    });

    test('말일 지정은 달마다 마지막 날로 맞춘다', () {
      const payday = Payday.monthly(Payday.lastDay);
      final p = PayPeriod.of(payday, DateTime(2027, 2, 15));
      expect(p.start, DateTime(2027, 1, 31));
      expect(p.end, DateTime(2027, 2, 28));
      expect(p.next.start, DateTime(2027, 2, 28));
      expect(p.next.end, DateTime(2027, 3, 31));
      expect(payday.label, '매달 말일');
    });

    test('월급 31일이 없는 달은 말일, 다음 달은 다시 31일', () {
      const payday = Payday.monthly(31);
      final p = PayPeriod.of(payday, DateTime(2026, 11, 30));
      expect(p.start, DateTime(2026, 11, 30));
      expect(p.end, DateTime(2026, 12, 31));
    });

    test('주급 목요일: 11/26 ~ 12/03', () {
      const payday = Payday.weekly(4);
      final p = PayPeriod.of(payday, DateTime(2026, 11, 30, 15));
      expect(p.start, DateTime(2026, 11, 26));
      expect(p.end, DateTime(2026, 12, 3));
      expect(p.daysUntilEnd(DateTime(2026, 11, 30, 15)), 3);
      // 목요일 당일은 새 주기의 첫날.
      expect(PayPeriod.of(payday, DateTime(2026, 12, 3)).start,
          DateTime(2026, 12, 3));
      expect(p.next.end, DateTime(2026, 12, 10));
    });

    test('주기 예상 실수령: 월급 주기는 월 실수령, 주급 주기는 근무일 하루치 합', () {
      final monthly = _settings(payday: const Payday.monthly(10));
      final p = PayPeriod.of(monthly.payday, DateTime(2026, 11, 30));
      expect(SalaryCalculator.expectedInPeriod(monthly, p), 3000000);

      final hourly = _settings(
        basis: PayBasis.hourly,
        amount: 10000,
        payday: const Payday.weekly(4),
      );
      final w = PayPeriod.of(hourly.payday, DateTime(2026, 11, 30));
      // 11/26(목)~12/02(수) 중 평일 5일 × 8시간(점심 제외) × 10,000원
      expect(SalaryCalculator.expectedInPeriod(hourly, w), 5 * 8 * 10000);
    });
  });

  group('저장', () {
    test('급여일은 저장했다 그대로 읽고, 예전 데이터는 지정 안 함', () {
      final s = _settings(payday: const Payday.weekly(5));
      expect(WorkSettings.fromJson(s.toJson()).payday, const Payday.weekly(5));
      final old = _settings().toJson()..remove('payday');
      expect(WorkSettings.fromJson(old).payday, isNull);
      expect(Payday.fromJson({'cycle': 'weekly', 'day': 9}), isNull);
    });
  });

  group('급여일 알림', () {
    test('급여일 당일 알림 시각 전이면 오늘부터, 지났으면 다음 급여일부터', () {
      const payday = Payday.monthly(10);
      final before = upcomingPaydayAlerts(payday, DateTime(2026, 12, 10, 8), 540);
      expect(before.first, DateTime(2026, 12, 10, 9));
      expect(before.length, 6);
      final after = upcomingPaydayAlerts(payday, DateTime(2026, 12, 10, 10), 540);
      expect(after.first, DateTime(2027, 1, 10, 9));
      expect(after[1], DateTime(2027, 2, 10, 9));
    });

    test('주급은 매주, 급여일이 없으면 알림도 없음', () {
      final list = upcomingPaydayAlerts(
        const Payday.weekly(4),
        DateTime(2026, 11, 30),
        9 * 60,
        count: 3,
      );
      expect(list, [
        DateTime(2026, 12, 3, 9),
        DateTime(2026, 12, 10, 9),
        DateTime(2026, 12, 17, 9),
      ]);
      expect(upcomingPaydayAlerts(null, DateTime(2026, 11, 30), 540), isEmpty);
    });

    test('알림 문구', () {
      expect(paydayMessage(PayCycle.monthly).body, '파밍한 월급이 들어오는 날이에요!');
      expect(paydayMessage(PayCycle.weekly).title, '오늘은 주급날이에요');
    });

    test('알림 설정은 저장했다 다시 읽는다', () async {
      SharedPreferences.setMockInitialValues({});
      final store = AppStore();
      await store.load();
      expect(store.paydayAlert, isFalse);
      expect(store.paydayAlertMinute, 9 * 60);
      await store.setPaydayAlert(true);
      await store.setPaydayAlertMinute(8 * 60 + 30);
      final again = AppStore();
      await again.load();
      expect(again.paydayAlert, isTrue);
      expect(again.paydayAlertMinute, 8 * 60 + 30);
    });
  });

  testWidgets('설정에서 월급날을 고르면 홈 누적이 급여일 기준으로 바뀌고 알림을 켤 수 있다', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final store = AppStore(clock: () => DateTime(2026, 11, 30, 11));
    await store.load();
    await store.saveSettings(_settings());
    await tester.pumpWidget(SalaryFarmingApp(store: store));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('11월 누적 월급'), findsOneWidget);

    // 설정 탭 → 급여와 근무 시간
    await tester.tap(find.text('설정').last);
    await tester.pump(const Duration(seconds: 1));
    // 급여일이 없으면 알림을 켤 수 없다.
    final alert = find.byKey(const ValueKey('paydayAlert'));
    // 설정 목록이 길어 알림 줄은 내려야 만들어진다.
    await tester.scrollUntilVisible(alert, 300);
    expect(tester.widget<SwitchListTile>(alert).onChanged, isNull);
    await tester.ensureVisible(find.text('급여 받는 날'));
    await tester.pump();

    // 급여 받는 날 → 급여일 한 장만 열린다. 고르기 전에는 저장할 수 없다.
    expect(find.text('아직 정하지 않았어요'), findsOneWidget);
    await tester.tap(find.text('급여 받는 날'));
    await tester.pumpAndSettle();
    expect(find.text('급여는 언제 받으세요?'), findsOneWidget);
    expect(find.text('1 / 1'), findsNothing);
    final save = find.widgetWithText(FilledButton, '저장');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    expect(find.text('나중에 설정'), findsOneWidget);

    await tester.tap(find.text('월급'));
    await tester.pumpAndSettle();
    expect(find.text('매달 25일'), findsOneWidget);
    expect(find.textContaining(keepWords('11/25~12/25')), findsOneWidget);
    // 이 장에서 바로 알림도 켤 수 있다.
    expect(find.byKey(const ValueKey('paydayAlertStep')), findsOneWidget);
    await tester.tap(save);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(store.currentSettings!.payday, const Payday.monthly(25));
    expect(find.text('매달 25일'), findsOneWidget);

    // 알림 켜기 → 알림 시간이 보인다(설정 목록이 길어 화면 밖일 수 있다).
    await tester.ensureVisible(alert);
    await tester.pump();
    await tester.tap(alert);
    await tester.pump(const Duration(seconds: 1));
    expect(store.paydayAlert, isTrue);
    expect(find.text('알림 시간'), findsOneWidget);
    expect(find.text('월급날 알림'), findsOneWidget);

    // 홈: 이번 달 누적 월급(11/25~12/25), 월급날까지 25일.
    await tester.tap(find.text('오늘'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('이번 달 누적 월급'), findsOneWidget);
    expect(find.text('(11/25~12/25)'), findsOneWidget);
    expect(find.text('월급날 D-25'), findsOneWidget);
  });

  testWidgets('급여와 근무 시간 수정은 한 장씩 넘기고 마지막 장에서 저장한다', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final store = AppStore(clock: () => DateTime(2026, 11, 30, 11));
    await store.load();
    await store.saveSettings(_settings());
    await tester.pumpWidget(SalaryFarmingApp(store: store));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('설정').last);
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.text('급여와 근무 시간'));
    await tester.pumpAndSettle();
    expect(find.text('어떤 일을 하세요?'), findsOneWidget);
    expect(find.text('1 / 4'), findsOneWidget);
    await tester.tap(find.text('다음'));
    await tester.pumpAndSettle();
    expect(find.text('급여를 알려주세요'), findsOneWidget);
    await tester.tap(find.text('다음'));
    await tester.pumpAndSettle();
    expect(find.text('언제 일하세요?'), findsOneWidget);
    await tester.tap(find.text('다음'));
    await tester.pumpAndSettle();
    expect(find.text('급여는 언제 받으세요?'), findsOneWidget);
    expect(find.text('4 / 4'), findsOneWidget);

    // 이전으로 한 장 돌아갔다 다시 온다.
    await tester.tap(find.byTooltip('이전'));
    await tester.pumpAndSettle();
    expect(find.text('언제 일하세요?'), findsOneWidget);
    await tester.tap(find.text('다음'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('주급'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('목'));
    await tester.pumpAndSettle();
    expect(find.textContaining(keepWords('11/26~12/03')), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '저장'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(store.currentSettings!.payday, const Payday.weekly(4));
    expect(find.text('매주 목요일'), findsOneWidget);
  });

  test('위젯 데이터도 급여 주기를 따르고 빈틈없이 이어진다', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore(clock: () => DateTime(2026, 11, 30, 15));
    await store.load();
    await store.saveSettings(_settings(payday: const Payday.weekly(4)));
    final list = widgetMonths(store);
    expect(list.length, 13);
    expect(
      list.first['start'],
      DateTime(2026, 11, 26).millisecondsSinceEpoch ~/ 1000,
    );
    expect(list.first['title'], '이번 주 누적 주급');
    for (var i = 1; i < list.length; i++) {
      expect(list[i]['start'], list[i - 1]['end']);
    }
  });
}
