import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_store.dart';
import '../format.dart';
import '../holidays.dart';
import '../home_widget_sync.dart' show periodTitleOf;
import '../models.dart';
import '../motion.dart';
import '../salary_calculator.dart';
import '../theme.dart';
import '../widgets/benefit_glyph.dart';
import '../widgets/brand_symbol.dart';
import '../widgets/farm_burst.dart';
import '../widgets/live_amount.dart';
import '../widgets/template_sheet.dart';
import '../widgets/text_motion.dart';
import '../widgets/work_settings_form.dart' show ChoiceButtons;

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.store, this.onOpenSettings});

  final AppStore store;

  /// 오른쪽 위 설정 버튼.
  final VoidCallback? onOpenSettings;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  Timer? _timer;

  /// "전체 보기" 시트에서 방금 적립한 기록. 칸이 사라진 뒤라 수확 카드에서 금액을 띄운다.
  BenefitRecord? _justCredited;

  /// 동전이 날아갈 곳: 수확 카드의 파밍 수익 금액.
  final _benefitTargetKey = GlobalKey();

  /// 파밍 효과를 보여줄지. 설정을 끄거나 기기의 동작 줄이기가 켜져 있으면 끈다.
  bool get _effects => store.farmAnimation && !Motion.reduced(context);

  AppStore get store => widget.store;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    store.addListener(_onStore);
    _startTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();
    store.removeListener(_onStore);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _onStore() {
    if (mounted) setState(() {});
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 화면이 꺼져 있는 동안에는 굳이 매초 그리지 않는다.
    if (state == AppLifecycleState.resumed) {
      _startTimer();
      setState(() {});
    } else if (state == AppLifecycleState.paused) {
      _timer?.cancel();
    }
  }

  /// 적립. 저장은 [AppStore.credit]이 하고, 여기서는 반응(진동·효과·알림)만 붙인다.
  /// 효과는 저장을 기다리지 않고 바로 시작하며 터치를 막지 않아 연속으로 눌러도 늦어지지 않는다.
  /// [tile]은 누른 칸(시트에서 고른 경우 null).
  Future<void> _credit(BenefitTemplate t, [BuildContext? tile]) async {
    if (store.farmHaptic) HapticFeedback.lightImpact();
    final tileBox = tile?.findRenderObject() as RenderBox?;
    if (_effects && tileBox != null) {
      FarmBurst.show(
        context,
        from: tileBox,
        to: _benefitTargetKey.currentContext?.findRenderObject() as RenderBox?,
        amount: t.amount,
      );
    }
    final record = await store.credit(t);
    if (!mounted) return;
    if (tileBox == null) setState(() => _justCredited = record);
    showAppSnackBar(
      context,
      farmMessage(t),
      actionLabel: '취소',
      onAction: () => store.removeRecord(record.id),
    );
  }

  Future<void> _removeRecord(BenefitRecord r) async {
    await store.removeRecord(r.id);
    if (!mounted) return;
    showAppToast(context, '${r.name} 기록을 지웠어요');
  }

  void _edit(BenefitTemplate t) =>
      showTemplateSheet(context, store, template: t);
  void _add() => showTemplateSheet(context, store);

  /// 홈 칸에 놓을 혜택 고르기(홈에 고정)와 칸 수.
  void _openHomeTilesSheet() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    sheetAnimationStyle: Motion.sheet,
    builder: (_) => _HomeTilesSheet(store: store),
  );

  Future<void> _openFarmSheet() async {
    final picked = await showModalBottomSheet<BenefitTemplate>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      sheetAnimationStyle: Motion.sheet,
      builder: (_) => _FarmSheet(store: store, onAdd: _add, onEdit: _edit),
    );
    if (picked != null) await _credit(picked);
  }

  @override
  Widget build(BuildContext context) {
    final now = store.now();
    final settings = store.currentSettings!;
    // 오늘 급여는 화면이 그려질 때마다 지금 시각으로 다시 계산해 끊김 없이 오르게 한다.
    double salaryAt() {
      final n = store.now();
      return store.salaryOn(n, n);
    }

    // 누적 기간: 급여일을 정했으면 지난 급여일 ~ 이번 급여일, 아니면 이번 달 1일 ~ 말일.
    final period = PayPeriod.of(settings.payday, now);
    final periodExpected = SalaryCalculator.expectedInPeriod(
      settings,
      period,
    ).round();
    final todayRecords = store.recordsOn(now);
    final benefit = todayRecords.fold(0, (sum, r) => sum + r.amount);
    final phase = SalaryCalculator.phase(settings, now);
    final tiles = store.templatesByFrequency.take(store.homeTileCount).toList();

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          StaggerIn(
            index: 0,
            child: _Header(
              now: now,
              phase: phase,
              onOpenSettings: widget.onOpenSettings,
            ),
          ),
          const SizedBox(height: 16),
          StaggerIn(
            index: 1,
            child: _HarvestCard(
              settings: settings,
              now: now,
              phase: phase,
              salaryAt: salaryAt,
              benefit: benefit,
              justCredited: _justCredited,
              animate: _effects,
              benefitKey: _benefitTargetKey,
            ),
          ),
          const SizedBox(height: 24),
          StaggerIn(
            index: 2,
            child: _WorkProgress(settings: settings, now: now, phase: phase),
          ),
          const SizedBox(height: 24),
          StaggerIn(
            index: 3,
            child: _MonthCard(
              now: now,
              period: period,
              // 누적은 근무 시간과 상관없이 기간 내내 고르게 쌓인다(제목 옆 ⓘ 에서 설명).
              // 그래서 달 초에는 근무 시간에만 쌓이는 오늘의 총 수확보다 작을 수 있다.
              // shortcut: 기간 중간에 급여 설정을 바꾸면 바뀐 설정으로 기간 전체를 다시 계산함, 지난 날을 지키려면 설정 이력으로 나눠 계산
              valueAt: () => periodExpected * period.elapsedRatio(store.now()),
              expected: periodExpected,
              growing: true,
            ),
          ),
          const SizedBox(height: 28),
          _SectionTitle(
            '무엇을 파밍했나요?',
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(
                  onPressed: _openHomeTilesSheet,
                  child: const Text('홈 편집'),
                ),
                TextButton(
                  onPressed: _openFarmSheet,
                  child: const Text('전체 보기'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '누르면 바로 적립돼요. 길게 누르면 고칠 수 있어요.',
            style: TextStyle(fontSize: 13, color: context.colors.inkSoft),
          ),
          const SizedBox(height: 12),
          _BenefitGrid(templates: tiles, onTap: _credit, onLongPress: _edit),
          const SizedBox(height: 16),
          _AddButton(onPressed: _add),
          const SizedBox(height: 32),
          _SectionTitle(
            '오늘의 파밍 일지',
            trailing: todayRecords.isEmpty
                ? null
                : Text(
                    '${todayRecords.length}건',
                    style: TextStyle(
                      fontSize: 14,
                      color: context.colors.inkSoft,
                    ),
                  ),
          ),
          const SizedBox(height: 12),
          if (todayRecords.isEmpty)
            const _EmptyRecords()
          else
            Card(
              child: Column(
                children: [
                  for (var i = 0; i < todayRecords.length; i++) ...[
                    if (i > 0) const Divider(indent: 72, endIndent: 16),
                    _RecordRow(
                      record: todayRecords[i],
                      onDelete: () => _removeRecord(todayRecords[i]),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 상단

class _Header extends StatelessWidget {
  const _Header({required this.now, required this.phase, this.onOpenSettings});

  final DateTime now;
  final WorkPhase phase;
  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 8),
              const Row(
                children: [
                  BrandSymbol(size: 30),
                  SizedBox(width: 8),
                  Text(
                    '월급파밍',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '${now.month}월 ${now.day}일 ${weekdayLabels[now.weekday - 1]}요일',
                style: TextStyle(fontSize: 14, color: context.colors.inkSoft),
              ),
            ],
          ),
        ),
        if (onOpenSettings != null)
          IconButton(
            tooltip: '설정',
            onPressed: onOpenSettings,
            iconSize: 26,
            icon: Icon(Icons.settings_outlined, color: context.colors.ink),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 메인 카드: 오늘의 총 수확

class _HarvestCard extends StatelessWidget {
  const _HarvestCard({
    required this.settings,
    required this.now,
    required this.phase,
    required this.salaryAt,
    required this.benefit,
    required this.justCredited,
    required this.animate,
    required this.benefitKey,
  });

  final WorkSettings settings;
  final DateTime now;
  final WorkPhase phase;
  final double Function() salaryAt;
  final int benefit;
  final BenefitRecord? justCredited;

  /// 파밍 수익이 바뀔 때 이전 금액에서 새 금액까지 올라가게 할지.
  final bool animate;
  final Key benefitKey;

  String get _hint {
    switch (phase) {
      case WorkPhase.working:
        final perSec = SalaryCalculator.perSecond(settings, now);
        return '매초 +${perSec.toStringAsFixed(2)}원씩 자라는 중';
      case WorkPhase.beforeWork:
        return '${clock(settings.startMinute)}부터 자라기 시작해요';
      case WorkPhase.onBreak:
        final perSec = SalaryCalculator.perSecond(settings, now);
        return '휴게 중에도 매초 +${perSec.toStringAsFixed(2)}원씩 자라는 중';
      case WorkPhase.afterWork:
        return '오늘 수확을 모두 거뒀어요';
      case WorkPhase.dayOff:
        return '쉬는 날에도 파밍 수익은 쌓을 수 있어요';
    }
  }

  @override
  Widget build(BuildContext context) {
    // 파밍 수익만 이전 값에서 새 값으로 올라가게 하고, 기본 수익은 지금 시각으로 매 프레임
    // 계산한 값을 그대로 더한다. 그래서 효과 중에도 실시간 급여와 어긋나지 않고, 끝나면
    // 저장된 금액과 정확히 같아진다.
    return TweenAnimationBuilder<double>(
      tween: Tween(end: benefit.toDouble()),
      duration: animate ? const Duration(milliseconds: 600) : Duration.zero,
      curve: Curves.easeOutCubic,
      builder: (context, shown, _) => _build(shown),
    );
  }

  Widget _build(double shownBenefit) {
    final growing = SalaryCalculator.isGrowing(settings, now);
    final counting = shownBenefit != benefit;
    final shownWon = shownBenefit.floor();
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
      decoration: surfaceBox(color: AppColors.field, radius: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                '오늘의 총 수확',
                style: TextStyle(
                  color: AppColors.fieldMuted,
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 8),
              LiveDot(live: growing),
              const Spacer(),
              if (animate) _CreditPop(record: justCredited),
            ],
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: LiveAmount(
              valueAt: () => salaryAt() + shownBenefit,
              running: growing || counting,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 40,
                height: 1.15,
                fontWeight: FontWeight.w600,
                fontFeatures: tabular,
                letterSpacing: -1,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _hint,
            style: const TextStyle(color: AppColors.fieldMuted, fontSize: 14),
          ),
          const SizedBox(height: 20),
          const Divider(color: AppColors.darkTrack),
          const SizedBox(height: 16),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _SplitValue(
                    label: '기본 수익',
                    child: LiveAmount(
                      valueAt: salaryAt,
                      running: growing,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                        fontFeatures: tabular,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _SplitValue(
                    label: '파밍 수익',
                    child: Text(
                      '${shownWon > 0 ? '+' : ''}${won(shownWon)}',
                      key: benefitKey,
                      maxLines: 1,
                      semanticsLabel:
                          '${benefit > 0 ? '+' : ''}${won(benefit)}',
                      style: const TextStyle(
                        color: AppColors.benefitOnDark,
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                        fontFeatures: tabular,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SplitValue extends StatelessWidget {
  const _SplitValue({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(color: AppColors.fieldMuted, fontSize: 14),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: child,
        ),
      ],
    );
  }
}

/// 적립 직후 "+2,000" 이 잠깐 떠올랐다 사라진다.
class _CreditPop extends StatelessWidget {
  const _CreditPop({required this.record});

  final BenefitRecord? record;

  @override
  Widget build(BuildContext context) {
    final r = record;
    if (r == null || MediaQuery.disableAnimationsOf(context)) {
      return const SizedBox.shrink();
    }
    return TweenAnimationBuilder<double>(
      key: ValueKey(r.id),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOut,
      builder: (context, t, _) {
        final opacity = t < 0.6 ? 1.0 : 1 - (t - 0.6) / 0.4;
        return Opacity(
          opacity: opacity,
          child: Transform.translate(
            offset: Offset(0, -14 * t),
            child: ExcludeSemantics(
              child: Text(
                '+${won(r.amount)}',
                style: const TextStyle(
                  color: AppColors.benefitOnDark,
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// 오늘의 근무

class _WorkProgress extends StatelessWidget {
  const _WorkProgress({
    required this.settings,
    required this.now,
    required this.phase,
  });

  final WorkSettings settings;
  final DateTime now;
  final WorkPhase phase;

  String _left(int seconds) {
    final m = (seconds / 60).ceil();
    return duration(m < 1 ? 1 : m);
  }

  String get _status {
    final sec = now.hour * 3600 + now.minute * 60 + now.second;
    switch (phase) {
      case WorkPhase.working:
      case WorkPhase.onBreak:
        return '퇴근까지 ${_left(settings.endMinute * 60 - sec)}';
      case WorkPhase.beforeWork:
        return '출근까지 ${_left(settings.startMinute * 60 - sec)}';
      case WorkPhase.afterWork:
        return '오늘 근무 끝, 수고했어요';
      case WorkPhase.dayOff:
        final holiday = holidayName(now);
        return holiday == null ? '오늘은 근무가 없는 날이에요' : '오늘은 $holiday이라 쉬는 날이에요';
    }
  }

  @override
  Widget build(BuildContext context) {
    return _ProgressSection(
      title: '오늘의 근무',
      chip: _PhaseChip(phase: phase),
      progress: SalaryCalculator.progress(settings, now),
      primary: Text(
        _status,
        style: TextStyle(fontSize: 14, color: context.colors.ink),
      ),
      secondary: phase == WorkPhase.dayOff
          ? null
          : '${clock(settings.startMinute)} ~ ${clock(settings.endMinute)}',
    );
  }
}

/// 제목·% 줄, 막대, 아래 한 줄로 된 진행 묶음. 오늘의 근무와 이번 달 누적 월급이
/// 같은 틀을 써서 두 막대의 굵기·간격·글자가 늘 같다.
class _ProgressSection extends StatelessWidget {
  const _ProgressSection({
    required this.title,
    required this.progress,
    required this.primary,
    required this.secondary,
    this.chip,
    this.onInfo,
  });

  final String title;
  final Widget? chip;

  /// 있으면 제목 옆에 작은 ⓘ 를 붙이고, 제목·ⓘ 를 누르면 부른다(계산 방법 안내).
  final VoidCallback? onInfo;
  final double progress;

  /// 아래 줄 왼쪽(진한 글자).
  final Widget primary;

  /// 아래 줄 오른쪽(흐린 글자). 없으면 비운다.
  final String? secondary;

  @override
  Widget build(BuildContext context) {
    final titleText = Text(
      title,
      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            // 좁은 화면·큰 글자에서는 상태 칩이 다음 줄로 내려간다.
            Expanded(
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (onInfo == null)
                    titleText
                  else
                    // 제목과 ⓘ 를 한 덩어리로 눌러지게 해 터치 영역을 48dp 로 맞춘다.
                    Semantics(
                      button: true,
                      label: '$title 계산 방법',
                      excludeSemantics: true,
                      child: InkWell(
                        onTap: onInfo,
                        borderRadius: BorderRadius.circular(8),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 48),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // 좁은 화면·큰 글자에서는 제목이 줄바꿈되고 ⓘ 는 옆에 남는다.
                              Flexible(child: titleText),
                              const SizedBox(width: 4),
                              Icon(
                                Icons.info_outline,
                                size: 18,
                                color: context.colors.inkSoft,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ?chip,
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${(progress * 100).floor()}%',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: context.colors.fieldText,
                fontFeatures: tabular,
              ),
            ),
          ],
        ),
        // ⓘ 제목은 48dp 높이라 글자 아래 여백이 이미 있다. 막대까지 거리를 오늘의 근무와 맞춘다.
        SizedBox(height: onInfo == null ? 12 : 0),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          // 1초마다 바뀌는 진행률 사이를 고르게 이어 막대도 멈칫하지 않게 한다.
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: progress),
            duration: const Duration(seconds: 1),
            builder: (context, v, _) => LinearProgressIndicator(
              value: v,
              minHeight: 10,
              backgroundColor: context.colors.secondary,
              color: context.colors.salary,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 12,
          runSpacing: 2,
          children: [
            primary,
            if (secondary != null)
              Text(
                secondary!,
                style: TextStyle(fontSize: 13, color: context.colors.inkSoft),
              ),
          ],
        ),
      ],
    );
  }
}

class _PhaseChip extends StatelessWidget {
  const _PhaseChip({required this.phase});
  final WorkPhase phase;

  @override
  Widget build(BuildContext context) {
    final active = phase == WorkPhase.working;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: active ? context.colors.secondary : context.colors.shade,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        phase.label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: active ? context.colors.fieldText : context.colors.inkSoft,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 이번 달

/// 11/01 처럼 두 자리 월/일.
String _mmdd(int month, int day) =>
    '${month.toString().padLeft(2, '0')}/${day.toString().padLeft(2, '0')}';

class _MonthCard extends StatelessWidget {
  const _MonthCard({
    required this.now,
    required this.period,
    required this.valueAt,
    required this.expected,
    required this.growing,
  });

  final DateTime now;
  final PayPeriod period;
  final double Function() valueAt;
  final int expected;
  final bool growing;

  /// 누적 월급이 어떻게 쌓이는지 안내. 달 초에 오늘의 총 수확보다 작아 보이는 이유를 설명한다.
  void _showPeriodInfo(BuildContext context) {
    final days = DateTime.utc(period.end.year, period.end.month, period.end.day)
        .difference(
          DateTime.utc(period.start.year, period.start.month, period.start.day),
        )
        .inDays;
    final word = period.cycle == PayCycle.weekly ? '주급' : '월급';
    showAppDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('누적 $word은 이렇게 쌓여요'),
        content: Text(
          keepWords(
            '예상 실수령을 출퇴근 시간과 상관없이 $days일 동안 24시간 고르게 나눠 쌓아요. '
            '그래서 오늘의 총 수확보다 적게 보일 수 있어요.',
          ),
          style: const TextStyle(height: 1.55),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('확인'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ratio = expected <= 0 ? 0.0 : (valueAt() / expected).clamp(0.0, 1.0);
    final last = period.lastShownDay;
    // 오늘의 근무와 같은 틀: 제목·% 줄, 같은 굵기의 막대, 아래 한 줄.
    return _ProgressSection(
      // 위젯과 같은 제목. 급여일을 정하지 않았으면 "11월 누적 월급".
      title: periodTitleOf(period),
      onInfo: () => _showPeriodInfo(context),
      // 제목 옆에 기간을 흐리게 붙인다. 예: (11/01~11/30), (11/10~12/10)
      // 급여일을 정했으면 급여일까지 남은 날도 붙인다.
      chip: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            '(${_mmdd(period.start.month, period.start.day)}~${_mmdd(last.month, last.day)})',
            style: TextStyle(
              fontSize: 13,
              color: context.colors.inkSoft,
              fontFeatures: tabular,
            ),
          ),
          if (period.cycle != null) _PaydayChip(period: period, now: now),
        ],
      ),
      progress: ratio,
      primary: LiveAmount(
        valueAt: valueAt,
        running: growing,
        suffix: '원 쌓였어요',
        style: TextStyle(
          fontSize: 14,
          color: context.colors.ink,
          fontFeatures: tabular,
        ),
      ),
      secondary: '예상 실수령 ${won(expected)}',
    );
  }
}

/// 급여일까지 남은 날. 급여일 당일(=새 주기 첫날)은 "오늘 월급날"을 진하게 보여준다.
class _PaydayChip extends StatelessWidget {
  const _PaydayChip({required this.period, required this.now});

  final PayPeriod period;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final isPayday = dateOnly(now) == period.start;
    final word = period.cycle!.label;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: isPayday ? context.colors.secondary : context.colors.shade,
        borderRadius: BorderRadius.circular(20),
      ),
      child: isPayday
          ? WaveText(
              '오늘 $word날',
              delay: const Duration(milliseconds: 400),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: context.colors.fieldText,
              ),
            )
          : Text(
              '$word날 D-${period.daysUntilEnd(now)}',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: context.colors.inkSoft,
                fontFeatures: tabular,
              ),
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// 혜택 그리드

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text, {this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// 3열 혜택 그리드. 칸 높이는 글자 크기 설정에 맞춰 늘어난다.
class _BenefitGrid extends StatelessWidget {
  const _BenefitGrid({
    required this.templates,
    required this.onTap,
    required this.onLongPress,
  });

  final List<BenefitTemplate> templates;

  /// 누른 칸의 context도 넘겨 효과가 그 칸에서 시작하게 한다.
  final void Function(BenefitTemplate, BuildContext) onTap;
  final ValueChanged<BenefitTemplate> onLongPress;

  @override
  Widget build(BuildContext context) {
    return GridView(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: benefitGridDelegate(context),
      children: [
        for (final t in templates)
          Builder(
            builder: (tile) => BenefitTile(
              template: t,
              onTap: () => onTap(t, tile),
              onLongPress: () => onLongPress(t),
            ),
          ),
      ],
    );
  }
}

/// 3열 혜택 그리드 배치. 칸 높이는 아이콘·여백(고정)과 글자 두 줄(글자 크기 설정에
/// 따라 늘어남)을 더해 정하므로, 큰 글자에서도 칸 안이 넘치지 않는다.
SliverGridDelegate benefitGridDelegate(BuildContext context) {
  final scaler = MediaQuery.textScalerOf(context);
  // 이름 14px·금액 13px 한 줄씩(글꼴마다 줄 높이가 달라 넉넉히 1.6배) + 아이콘 44
  // + 여백 24 + 간격 10. 그래도 모자라면 칸 안 내용이 살짝 줄어든다(_TileBody).
  final text = scaler.scale(14) * 1.6 + scaler.scale(13) * 1.6;
  return SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: 3,
    mainAxisSpacing: 10,
    crossAxisSpacing: 10,
    mainAxisExtent: 44 + 24 + 10 + text + 8,
  );
}

/// 혜택 칸 하나. 홈 그리드와 "파밍하기" 시트에서 같이 쓴다.
class BenefitTile extends StatelessWidget {
  const BenefitTile({
    super.key,
    required this.template,
    required this.onTap,
    this.onLongPress,
  });

  final BenefitTemplate template;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final t = template;
    return SpringPress(
      child: Semantics(
        button: true,
        label: '${t.name} ${won(t.amount)} 파밍하기',
        child: Material(
          color: context.colors.card,
          borderRadius: BorderRadius.circular(AppRadius.tile),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.tile),
            splashColor: context.colors.benefitSoft,
            highlightColor: context.colors.benefitSoft,
            onTap: onTap,
            onLongPress: onLongPress,
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 12,
                ),
                child: _TileBody(
                  children: [
                    BenefitGlyph(t.icon, size: 44, bare: true),
                    const SizedBox(height: 8),
                    Text(
                      t.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '+${won(t.amount)}',
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: context.colors.benefitInk,
                        fontFeatures: tabular,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 칸 내용. 아주 큰 글자 설정에서 칸보다 커지면 넘치지 않고 비율대로 줄어든다.
class _TileBody extends StatelessWidget {
  const _TileBody({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 120),
          child: Column(mainAxisSize: MainAxisSize.min, children: children),
        ),
      ),
    );
  }
}

class AddBenefitTile extends StatelessWidget {
  const AddBenefitTile({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SpringPress(
      child: Material(
        color: context.colors.card,
        borderRadius: BorderRadius.circular(AppRadius.tile),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.tile),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 8, vertical: 12),
            child: _TileBody(
              children: [
                Icon(Icons.add_circle, size: 40, color: context.colors.salary),
                SizedBox(height: 8),
                Text(
                  '직접 추가',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                ),
                SizedBox(height: 2),
                Text(
                  '등록',
                  style: TextStyle(fontSize: 13, color: context.colors.inkSoft),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 골드 "직접 추가" 버튼. 파밍 등록 시트를 바로 연다(등록하면 홈 첫 칸에 고정)(전체 혜택은 '전체 보기').
class _AddButton extends StatelessWidget {
  const _AddButton({required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.coin,
        // 골드 면 위 글자는 테마와 상관없이 짙게
        foregroundColor: AppColors.ink,
      ),
      icon: const Icon(Icons.add_circle_outline),
      label: const Text('직접 추가'),
    );
  }
}

/// 모든 혜택을 분류별로 보고 골라 적립하는 시트. 고른 혜택을 돌려준다.
/// 홈 칸 수(3·6) 고르기. 급여 주기(월급·주급)와 같은 반반 선택 버튼.
class HomeTileCountButtons extends StatelessWidget {
  const HomeTileCountButtons({super.key, required this.store});

  final AppStore store;

  @override
  Widget build(BuildContext context) => ChoiceButtons<int>(
    options: [for (final n in AppStore.homeTileCounts) (n, '$n칸')],
    selected: store.homeTileCount,
    onChanged: (v) => store.setHomeTileCount(v!),
  );
}

/// 홈 편집: 혜택마다 "홈에 고정"을 켜고 끄고, 홈 칸 수(3·6)를 고른다.
/// 고른 혜택이 홈 앞쪽에 오고, 남은 칸은 자주 받는 순서로 채운다.
/// 고정은 칸 수까지만이고, 넘치면 가장 오래 고정한 것이 풀린다(AppStore).
class _HomeTilesSheet extends StatefulWidget {
  const _HomeTilesSheet({required this.store});

  final AppStore store;

  @override
  State<_HomeTilesSheet> createState() => _HomeTilesSheetState();
}

class _HomeTilesSheetState extends State<_HomeTilesSheet> {
  AppStore get store => widget.store;

  // 체크하면 고정한 혜택이 목록 맨 앞으로 옮겨지지만, 시트를 연 동안에는 줄이 움직이지 않게 연 순서를 쓴다.
  late final _order = {for (final (i, t) in store.templates.indexed) t.id: i};

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.9,
      builder: (context, scroll) => ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final pinned = store.templates.where((t) => t.pinned).length;
          final rows = [...store.templates]
            ..sort((a, b) => _order[a.id]!.compareTo(_order[b.id]!));
          return ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      '홈 편집',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '닫기',
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(Icons.close, color: context.colors.inkSoft),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '칸 수만큼 고를 수 있어요. 더 고르면 가장 먼저 고른 혜택이 풀리고, 남은 칸은 자주 받는 순서로 채워요',
                style: TextStyle(fontSize: 14, color: context.colors.inkSoft),
              ),
              const SizedBox(height: 16),
              const Text(
                '홈에 보일 칸',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              HomeTileCountButtons(store: store),
              const SizedBox(height: 16),
              Text(
                '홈에 고정 $pinned / ${store.homeTileCount}',
                style: TextStyle(fontSize: 13, color: context.colors.inkSoft),
              ),
              const SizedBox(height: 8),
              Card(
                child: Column(
                  children: [
                    for (final (i, t) in rows.indexed) ...[
                      if (i > 0) const Divider(indent: 16, endIndent: 16),
                      CheckboxListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                        ),
                        secondary: BenefitGlyph(t.icon, size: 40),
                        title: Text(
                          t.name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          '${t.frequency.label} · ${won(t.amount)}',
                        ),
                        value: t.pinned,
                        onChanged: (v) =>
                            store.updateTemplate(t.copyWith(pinned: v)),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _FarmSheet extends StatefulWidget {
  const _FarmSheet({
    required this.store,
    required this.onAdd,
    required this.onEdit,
  });

  final AppStore store;
  final VoidCallback onAdd;
  final ValueChanged<BenefitTemplate> onEdit;

  @override
  State<_FarmSheet> createState() => _FarmSheetState();
}

class _FarmSheetState extends State<_FarmSheet> {
  BenefitCategory? _filter;

  /// 닫히는 동안 한 번 더 눌러도 두 번 닫히거나(아래 화면까지 닫힘) 두 번 적립되지 않게.
  bool _closing = false;

  void _close([BenefitTemplate? picked, VoidCallback? then]) {
    if (_closing) return;
    _closing = true;
    Navigator.pop(context, picked);
    then?.call();
  }

  @override
  Widget build(BuildContext context) {
    final templates = widget.store.templatesByFrequency
        .where((t) => _filter == null || t.category == _filter)
        .toList();
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.92,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  '무엇을 파밍했나요?',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                ),
              ),
              IconButton(
                tooltip: '닫기',
                onPressed: _close,
                icon: Icon(Icons.close, color: context.colors.inkSoft),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '하나를 고르면 바로 오늘 파밍 수익에 더해져요',
            style: TextStyle(fontSize: 14, color: context.colors.inkSoft),
          ),
          const SizedBox(height: 16),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _FilterChip(
                  label: '전체',
                  selected: _filter == null,
                  onTap: () => setState(() => _filter = null),
                ),
                for (final c in BenefitCategory.values)
                  _FilterChip(
                    label: c.label,
                    selected: _filter == c,
                    onTap: () => setState(() => _filter = c),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          GridView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: benefitGridDelegate(context),
            children: [
              for (final t in templates)
                BenefitTile(
                  template: t,
                  onTap: () => _close(t),
                  onLongPress: () => _close(null, () => widget.onEdit(t)),
                ),
              AddBenefitTile(onTap: () => _close(null, widget.onAdd)),
            ],
          ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected ? AppColors.field : context.colors.card,
          borderRadius: BorderRadius.circular(24),
          child: InkWell(
            borderRadius: BorderRadius.circular(24),
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              padding: const EdgeInsets.symmetric(horizontal: 20),
              alignment: Alignment.center,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: selected ? Colors.white : context.colors.inkSoft,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 오늘의 파밍 일지

class _RecordRow extends StatelessWidget {
  const _RecordRow({required this.record, required this.onDelete});

  final BenefitRecord record;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final r = record;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
      child: Row(
        children: [
          BenefitGlyph(r.icon, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  r.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  clock(r.at.hour * 60 + r.at.minute),
                  style: TextStyle(fontSize: 13, color: context.colors.inkSoft),
                ),
              ],
            ),
          ),
          Text(
            '+${won(r.amount)}',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w500,
              color: context.colors.benefitInk,
              fontFeatures: tabular,
            ),
          ),
          IconButton(
            tooltip: '${r.name} 기록 지우기',
            icon: Icon(Icons.close, size: 20, color: context.colors.inkSoft),
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}

class _EmptyRecords extends StatelessWidget {
  const _EmptyRecords();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
      decoration: surfaceBox(color: context.colors.shade),
      child: Column(
        children: [
          Icon(Icons.eco_outlined, size: 32, color: context.colors.salary),
          SizedBox(height: 8),
          Text(
            '아직 파밍한 게 없어요',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
          ),
          SizedBox(height: 4),
          Text(
            '탕비실 커피 한 잔부터 파밍해 볼까요?',
            style: TextStyle(fontSize: 13, color: context.colors.inkSoft),
          ),
        ],
      ),
    );
  }
}
