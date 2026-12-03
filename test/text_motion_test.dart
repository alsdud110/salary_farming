import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salary_farming/widgets/text_motion.dart';

Widget host(Widget child, {bool reduce = false}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: reduce),
    child: Scaffold(body: Center(child: child)),
  ),
);

void main() {
  // 각 효과: 도는 중에도 원문 Text 를 찾을 수 있고 낭독은 문장 전체, 끝나면 원문 하나만 남는다.
  final cases = <String, Widget Function()>{
    'BlurIn': () => const BlurIn(child: Text('월급파밍')),
    'MarkText 형광펜': () =>
        const MarkText('월급이 자라는 걸', mark: '자라는', color: Colors.amber),
    'MarkText 밑줄': () => const MarkText(
      '월급이 자라는 걸',
      mark: '자라는',
      kind: MarkKind.underline,
      color: Colors.amber,
    ),
    'ShimmerText': () => const ShimmerText('월급이 자라는 걸', color: Colors.amber),
    'PopInText': () => const PopInText('월급이 자라는 걸'),
    'WaveText': () => const WaveText('월급이 자라는 걸'),
  };

  for (final MapEntry(key: name, value: build) in cases.entries) {
    testWidgets('$name: 도는 중에도 원문을 찾고 끝나면 그대로', (tester) async {
      final semantics = tester.ensureSemantics();
      final text = name == 'BlurIn' ? '월급파밍' : '월급이 자라는 걸';
      await tester.pumpWidget(host(build()));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text(text), findsOneWidget);
      expect(find.bySemanticsLabel(text), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text(text), findsOneWidget);
      expect(find.byType(Text), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('$name: 움직임 줄이기면 첫 프레임부터 끝난 모습', (tester) async {
      await tester.pumpWidget(host(build(), reduce: true));
      expect(tester.hasRunningAnimations, isFalse);
      expect(find.byType(Text), findsOneWidget);
      expect(
        find
            .byType(ImageFiltered)
            .evaluate()
            .where((e) => (e.widget as ImageFiltered).enabled),
        isEmpty,
      );
      expect(find.byType(ShaderMask), findsNothing);
    });
  }

  testWidgets('PopInText: 도는 중에는 글자별로 겹쳐 그린다', (tester) async {
    await tester.pumpWidget(host(const PopInText('커피 한 잔')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('커'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('커'), findsNothing);
  });

  testWidgets('MarkText: 표시어가 없으면 그냥 글자', (tester) async {
    await tester.pumpWidget(
      host(const MarkText('같아요', mark: '', color: Colors.amber)),
    );
    expect(tester.hasRunningAnimations, isFalse);
    expect(
      find
          .byType(CustomPaint)
          .evaluate()
          .where((e) => (e.widget as CustomPaint).painter != null),
      isEmpty,
    );
  });

  testWidgets('CountUpText: 0부터 올라가고 끝 값의 글자는 늘 있다', (tester) async {
    String fmt(int v) => '+$v원';
    await tester.pumpWidget(host(CountUpText(value: 1000, format: fmt)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('+1000원'), findsOneWidget);
    final rolling = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data)
        .firstWhere((d) => d != '+1000원');
    expect(
      int.parse(rolling!.substring(1, rolling.length - 1)),
      lessThan(1000),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Text), findsOneWidget);

    await tester.pumpWidget(
      host(CountUpText(value: 1000, format: fmt), reduce: true),
    );
    expect(find.byType(Text), findsOneWidget);
  });
}
