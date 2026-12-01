import 'package:flutter/material.dart';

import '../app_store.dart';
import '../format.dart';
import '../models.dart';
import '../motion.dart';
import '../payday_notifications.dart';
import '../theme.dart';
import 'time_wheel_sheet.dart';
import 'work_settings_form.dart';

/// 급여 설정을 한 장에 하나씩 묻는 단계. 온보딩과 설정의 급여 수정이 같이 쓴다.
enum SettingsStep { job, pay, time, payday }

/// 단계가 바뀔 때 새 화면이 진행 방향에서 살짝 밀려 들어오며 나타난다.
class StepSwitcher extends StatelessWidget {
  const StepSwitcher({super.key, required this.forward, required this.child});

  final bool forward;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 380),
      reverseDuration: const Duration(milliseconds: 200),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topCenter,
        children: [...previous, ?current],
      ),
      transitionBuilder: (child, animation) {
        final incoming = child.key == this.child.key;
        final dx = forward == incoming ? 0.06 : -0.06;
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween(
              begin: Offset(dx, 0),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

/// 직업 → 급여 → 근무 시간 → 급여일을 한 장씩 넘기며 고르는 화면.
/// 위에 이전 버튼·진행 막대, 아래에 다음 버튼. 마지막 급여일 장은 "나중에 설정"도 있다.
class SettingsStepper extends StatefulWidget {
  const SettingsStepper({
    super.key,
    required this.store,
    required this.draft,
    required this.today,
    required this.doneLabel,
    required this.onDone,
    required this.onExit,
    this.steps = SettingsStep.values,
    this.initialIndex = 0,
  });

  final AppStore store;
  final SettingsDraft draft;
  final DateTime today;

  /// 마지막 장의 버튼 글자(온보딩 "설정 완료", 설정 "저장").
  final String doneLabel;

  /// 모든 장을 마쳤을 때. 입력은 이미 검사를 통과했다.
  final ValueChanged<WorkSettings> onDone;

  /// 첫 장에서 이전을 눌렀을 때.
  final VoidCallback onExit;

  /// 보여줄 장들(설정에서 급여일만 고칠 때는 급여일 한 장).
  final List<SettingsStep> steps;
  final int initialIndex;

  @override
  State<SettingsStepper> createState() => _SettingsStepperState();
}

class _SettingsStepperState extends State<SettingsStepper> {
  late int _index = widget.initialIndex;
  bool _forward = true;

  SettingsDraft get _draft => widget.draft;
  SettingsStep get _step => widget.steps[_index];
  bool get _isLast => _index == widget.steps.length - 1;

  void _go(int index, {required bool forward}) {
    FocusScope.of(context).unfocus();
    setState(() {
      _forward = forward;
      _index = index;
    });
  }

  void _next() {
    final ok = switch (_step) {
      SettingsStep.job => true,
      SettingsStep.pay => _draft.check(_draft.payError),
      SettingsStep.time => _draft.check(_draft.timeError),
      SettingsStep.payday => true,
    };
    if (!ok) return;
    if (!_isLast) {
      _go(_index + 1, forward: true);
      return;
    }
    // 앞 장에서 고친 값이 뒤 장과 어긋났을 수 있어 마지막에 한 번 더 검사한다.
    if (!_draft.check(_draft.validate)) return;
    FocusScope.of(context).unfocus();
    widget.onDone(_draft.build());
  }

  /// 급여일은 나중에 정한다. 알림도 함께 끈다.
  void _skipPayday() {
    _draft.update(() => _draft.payday = null);
    if (widget.store.paydayAlert) widget.store.setPaydayAlert(false);
    _next();
  }

  void _back() {
    _draft.update(() => _draft.error = null);
    if (_index == 0) {
      FocusScope.of(context).unfocus();
      widget.onExit();
    } else {
      _go(_index - 1, forward: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.steps.length;
    final (kicker, title, subtitle) = switch (_step) {
      SettingsStep.job => ('직업', '어떤 일을 하세요?', '직업군에 맞춰 급여 계산 방식을 골라 드려요'),
      SettingsStep.pay => ('급여', '급여를 알려주세요', '세금은 월급파밍이 알아서 떼고 계산해요'),
      SettingsStep.time => (
        '근무 시간',
        '언제 일하세요?',
        '출근부터 퇴근까지 점심시간에도 쉬지 않고 월급이 자라요.',
      ),
      SettingsStep.payday => (
        '급여일',
        '급여는 언제 받으세요?',
        '지난 급여일부터 이번 급여일까지 쌓인 월급을 보여 드리고, 그날 아침에 알려 드릴게요.',
      ),
    };

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: ListenableBuilder(
        listenable: _draft,
        builder: (context, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 20, 0),
              child: Row(
                children: [
                  IconButton(
                    tooltip: '이전',
                    onPressed: _back,
                    icon: Icon(Icons.arrow_back, color: context.colors.ink),
                  ),
                  const SizedBox(width: 4),
                  if (total > 1) ...[
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: TweenAnimationBuilder<double>(
                          tween: Tween(end: (_index + 1) / total),
                          duration: const Duration(milliseconds: 450),
                          curve: Curves.easeOutCubic,
                          builder: (context, v, _) => LinearProgressIndicator(
                            value: v,
                            minHeight: 6,
                            backgroundColor: context.colors.line,
                            color: context.colors.salary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      '${_index + 1} / $total',
                      style: TextStyle(
                        color: context.colors.inkSoft,
                        fontWeight: FontWeight.w600,
                        fontFeatures: tabular,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: StepSwitcher(
                forward: _forward,
                child: ListView(
                  key: ValueKey(_step),
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
                  children: [
                    StaggerIn(
                      index: 0,
                      child: Text(
                        kicker,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: context.colors.fieldText,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    StaggerIn(
                      index: 1,
                      child: Text(
                        title,
                        style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    StaggerIn(
                      index: 2,
                      child: Text(
                        keepWords(subtitle),
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.5,
                          color: context.colors.inkSoft,
                        ),
                      ),
                    ),
                    const SizedBox(height: 28),
                    StaggerIn(
                      index: 3,
                      child: switch (_step) {
                        SettingsStep.job => JobTypePicker(draft: _draft),
                        SettingsStep.pay => PayFields(draft: _draft),
                        SettingsStep.time => WorkTimeFields(draft: _draft),
                        SettingsStep.payday => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            PaydayFields(draft: _draft, today: widget.today),
                            if (_draft.payday != null) ...[
                              const SizedBox(height: 20),
                              _PaydayAlertSwitch(
                                store: widget.store,
                                cycle: _draft.payday!.cycle,
                              ),
                            ],
                          ],
                        ),
                      },
                    ),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 250),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: _draft.error == null
                          ? const SizedBox(width: double.infinity)
                          : Padding(
                              padding: const EdgeInsets.only(top: 16),
                              child: ErrorBox(_draft.error!),
                            ),
                    ),
                    if (_step == SettingsStep.job) ...[
                      const SizedBox(height: 20),
                      Text(
                        '입력한 내용은 이 기기에만 저장되고 어디로도 전송되지 않아요',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: context.colors.inkSoft,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: _step == SettingsStep.payday
                  ? Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: _skipPayday,
                            child: const Text('나중에 설정'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton(
                            // 급여일을 고르지 않았으면 "나중에 설정"으로 넘어간다.
                            onPressed: _draft.payday == null ? null : _next,
                            child: Text(_isLast ? widget.doneLabel : '다음'),
                          ),
                        ),
                      ],
                    )
                  : FilledButton(
                      onPressed: _next,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 200),
                        child: Text(
                          _isLast ? widget.doneLabel : '다음',
                          key: ValueKey(_isLast),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 급여일 장의 "그날 아침 알림 받기". 켤 때 알림 권한을 묻는다.
class _PaydayAlertSwitch extends StatelessWidget {
  const _PaydayAlertSwitch({required this.store, required this.cycle});

  final AppStore store;
  final PayCycle cycle;

  Future<void> _toggle(BuildContext context, bool on) async {
    if (on && !await PaydayNotifications.requestPermission()) {
      if (context.mounted) {
        showAppToast(context, '기기 설정에서 월급파밍 알림을 허용해 주세요');
      }
      return;
    }
    await store.setPaydayAlert(on);
  }

  Future<void> _pickTime(BuildContext context) async {
    final picked = await showTimeWheel(
      context,
      title: '알림 시간',
      initialMinute: store.paydayAlertMinute,
    );
    if (picked != null) await store.setPaydayAlertMinute(picked);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => Card(
        child: Column(
          children: [
            SwitchListTile(
              key: const ValueKey('paydayAlertStep'),
              contentPadding: const EdgeInsets.only(left: 16, right: 8),
              title: Text(
                '${cycle.label}날 알림',
                style: const TextStyle(fontSize: 16),
              ),
              subtitle: Text('파밍한 ${cycle.label}이 들어오는 날을 알려 드려요'),
              value: store.paydayAlert,
              onChanged: (v) => _toggle(context, v),
            ),
            // 켜면 알림 시간을 바로 고를 수 있다.
            if (store.paydayAlert) ...[
              const Divider(indent: 16, endIndent: 16),
              ListTile(
                key: const ValueKey('paydayAlertTimeStep'),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                title: const Text('알림 시간', style: TextStyle(fontSize: 16)),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      clock(store.paydayAlertMinute),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        fontFeatures: tabular,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.chevron_right, color: context.colors.inkSoft),
                  ],
                ),
                onTap: () => _pickTime(context),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
