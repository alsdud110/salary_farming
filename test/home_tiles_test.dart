import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salary_farming/app_store.dart';
import 'package:salary_farming/main.dart';
import 'package:salary_farming/models.dart';
import 'package:salary_farming/screens/home_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

const office = WorkSettings(
  payAmount: 3000000,
  payBasis: PayBasis.monthlyNet,
  workWeekdays: {1, 2, 3, 4, 5},
  startMinute: 9 * 60,
  endMinute: 18 * 60,
  breakStartMinute: 12 * 60,
  breakEndMinute: 13 * 60,
);

Future<AppStore> newStore([Map<String, Object> prefs = const {}]) async {
  SharedPreferences.setMockInitialValues(prefs);
  final store = AppStore(clock: () => DateTime(2026, 11, 26, 11));
  await store.load();
  return store;
}

/// 홈 혜택 칸에 놓인 이름들(앞에서부터).
List<String> homeTiles(WidgetTester tester) => tester
    .widgetList<BenefitTile>(find.byType(BenefitTile))
    .map((t) => t.template.name)
    .toList();

void main() {
  test('고정은 저장했다 다시 읽어도 남고, 예전 데이터는 고정 안 함', () {
    final t = BenefitTemplate(
      id: 'x',
      name: '사내 헬스장',
      icon: '🏋️',
      amount: 5000,
      category: BenefitCategory.custom,
      frequency: UseFrequency.sometimes,
      pinned: true,
    );
    expect(BenefitTemplate.fromJson(t.toJson()).pinned, isTrue);
    expect(
      BenefitTemplate.fromJson(t.toJson()..remove('pinned')).pinned,
      isFalse,
    );
  });

  test('고정한 혜택이 빈도와 상관없이 맨 앞, 나머지는 빈도순 그대로', () async {
    final store = await newStore();
    final before = store.templatesByFrequency.map((t) => t.id).toList();
    final gym = store.templates.last; // 가끔
    await store.updateTemplate(gym.copyWith(pinned: true));
    final after = store.templatesByFrequency.map((t) => t.id).toList();
    expect(after.first, gym.id);
    expect(after.skip(1), before.where((id) => id != gym.id));
  });

  test('고정은 칸 수까지만: 넘치면 가장 오래 고정한 것이 풀린다', () async {
    final store = await newStore();
    List<String> pinned() =>
        store.templates.where((t) => t.pinned).map((t) => t.name).toList();
    Future<void> pin(String name) => store.updateTemplate(
      store.templates.firstWhere((t) => t.name == name).copyWith(pinned: true),
    );
    await pin('컵라면');
    await pin('안마의자');
    await pin('통근버스');
    expect(pinned(), ['통근버스', '안마의자', '컵라면']);

    // 3칸에 넷째를 고정하면 처음 고정한 컵라면이 풀린다
    await pin('회사 주차');
    expect(pinned(), ['회사 주차', '통근버스', '안마의자']);

    // 직접 추가도 같다
    await store.addTemplate(
      name: '법인카드 저녁',
      icon: '🍕',
      amount: 15000,
      frequency: UseFrequency.sometimes,
      pinned: true,
    );
    expect(pinned(), ['법인카드 저녁', '회사 주차', '통근버스']);
    expect(
      store.templatesByFrequency.take(3).map((t) => t.name),
      pinned(),
    );

    // 6칸이면 여섯까지, 다시 3칸으로 줄이면 앞의 셋만 남는다
    await store.setHomeTileCount(6);
    await pin('컵라면');
    await pin('안마의자');
    await pin('야근 식대');
    expect(pinned(), hasLength(6));
    await store.setHomeTileCount(3);
    expect(pinned(), ['야근 식대', '안마의자', '컵라면']);

    // 다시 읽어도 그대로
    final again = AppStore(clock: () => DateTime(2026, 11, 26, 11));
    await again.load();
    expect(
      again.templates.where((t) => t.pinned).map((t) => t.name),
      pinned(),
    );
  });

  test('칸 수는 3·6만, 기기 취향이라 데이터 지우기에도 남는다', () async {
    final store = await newStore();
    expect(store.homeTileCount, 3);
    await store.setHomeTileCount(6);
    await store.resetAll();
    expect((await newStore({'home_tile_count': 6})).homeTileCount, 6);
    expect((await newStore({'home_tile_count': 4})).homeTileCount, 3);
  });

  testWidgets('홈: 칸 수만큼 보이고, 고정한 혜택이 첫 칸에 온다', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final store = await newStore();
    await store.saveSettings(office);
    await tester.pumpWidget(SalaryFarmingApp(store: store));
    await tester.pump(const Duration(seconds: 1));
    expect(homeTiles(tester), hasLength(3));

    await store.setHomeTileCount(6);
    final gym = store.templates.last;
    await store.updateTemplate(gym.copyWith(pinned: true));
    await tester.pump(const Duration(seconds: 1));
    expect(homeTiles(tester), hasLength(6));
    expect(homeTiles(tester).first, gym.name);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('홈 편집: 체크하면 바로 홈 첫 칸에 오고, 6칸을 고르면 6칸', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final store = await newStore();
    await store.saveSettings(office);
    await tester.pumpWidget(SalaryFarmingApp(store: store));
    await tester.pump(const Duration(seconds: 1));

    await tester.ensureVisible(find.text('홈 편집'));
    await tester.tap(find.text('홈 편집'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 300));
    // 빈도 "자주"라 원래는 홈 4번째 뒤에 있던 혜택
    final drink = store.templates.firstWhere((t) => t.name == '음료수');
    await tester.tap(find.widgetWithText(CheckboxListTile, drink.name));
    await tester.pump();
    expect(store.templates.firstWhere((t) => t.id == drink.id).pinned, isTrue);
    await tester.tap(find.text('6칸'));
    await tester.pump();
    expect(store.homeTileCount, 6);

    await tester.tap(find.byTooltip('닫기'));
    await tester.pump(const Duration(seconds: 1));
    expect(homeTiles(tester), hasLength(6));
    expect(homeTiles(tester).first, drink.name);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('직접 추가로 등록하면 홈 첫 칸에 바로 놓이고, 누르면 적립된다', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final store = await newStore();
    await store.saveSettings(office);
    // 이미 고정한 혜택이 있어도 새로 등록한 것이 맨 앞
    await store.updateTemplate(store.templates.last.copyWith(pinned: true));
    await tester.pumpWidget(SalaryFarmingApp(store: store));
    await tester.pump(const Duration(seconds: 1));

    final add = find.widgetWithText(FilledButton, '직접 추가');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pump(const Duration(seconds: 1));
    await tester.enterText(find.widgetWithText(TextField, '이름'), '법인카드 저녁');
    await tester.enterText(find.widgetWithText(TextField, '한 번에 얼마'), '15000');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.text('추가하기'));
    await tester.pump();
    await tester.tap(find.text('추가하기'));
    await tester.pump(const Duration(seconds: 1));
    expect(homeTiles(tester).first, '법인카드 저녁');

    final tile = find.widgetWithText(BenefitTile, '법인카드 저녁');
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pump(const Duration(seconds: 1));
    expect(store.records.single.amount, 15000);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('혜택 고치기 시트의 "홈에 고정"을 켜고 저장하면 고정된다', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final store = await newStore();
    await store.saveSettings(office);
    await tester.pumpWidget(SalaryFarmingApp(store: store));
    await tester.pump(const Duration(seconds: 1));

    final first = homeTiles(tester).first;
    await tester.ensureVisible(find.widgetWithText(BenefitTile, first));
    await tester.longPress(find.widgetWithText(BenefitTile, first));
    await tester.pump(const Duration(seconds: 1));
    await tester.ensureVisible(find.text('홈에 고정'));
    await tester.tap(find.text('홈에 고정'));
    await tester.pump();
    await tester.ensureVisible(find.text('저장'));
    await tester.tap(find.text('저장'));
    await tester.pump(const Duration(seconds: 1));
    expect(store.templates.firstWhere((t) => t.name == first).pinned, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
