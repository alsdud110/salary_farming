import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'default_templates.dart';
import 'models.dart';
import 'salary_calculator.dart';

/// 한 기간의 합계.
class PeriodTotals {
  const PeriodTotals({required this.salary, required this.benefit});
  final int salary;
  final int benefit;
  int get total => salary + benefit;
  bool get isEmpty => salary == 0 && benefit == 0;
}

/// 혜택 종류별 집계 한 줄.
class BenefitSummary {
  BenefitSummary({required this.name, required this.icon});
  final String name;
  final String icon;
  int count = 0;
  int amount = 0;
}

/// 앱의 모든 상태. 서버 없이 기기 안(SharedPreferences)에만 저장한다.
class AppStore extends ChangeNotifier {
  AppStore({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  static const _key = 'salary_farming_state_v1';
  static const _animationKey = 'farm_effect_animation';
  static const _hapticKey = 'farm_effect_haptic';
  static const _darkThemeKey = 'dark_theme';
  static const _paydayAlertKey = 'payday_alert';
  static const _paydayAlertMinuteKey = 'payday_alert_minute';
  static const _homeTileCountKey = 'home_tile_count';

  final DateTime Function() _clock;
  SharedPreferences? _prefs;

  List<SettingsEntry> _history = [];
  List<BenefitTemplate> _templates = [];
  List<BenefitRecord> _records = [];
  int _seq = 0;
  bool _farmAnimation = true;
  bool _farmHaptic = true;
  bool _darkTheme = false;
  bool _paydayAlert = false;
  int _paydayAlertMinute = defaultPaydayAlertMinute;
  int _homeTileCount = homeTileCounts.first;

  /// 홈 "무엇을 파밍했나요?"에 놓을 수 있는 칸 수(한 줄 3칸, 두 줄 6칸).
  static const homeTileCounts = [3, 6];

  /// 급여일 알림 기본 시각(오전 9시).
  static const defaultPaydayAlertMinute = 9 * 60;

  DateTime now() => _clock();

  bool get isSetupDone => _history.isNotEmpty;
  WorkSettings? get currentSettings =>
      _history.isEmpty ? null : _history.last.settings;
  List<BenefitTemplate> get templates => List.unmodifiable(_templates);
  List<BenefitRecord> get records => List.unmodifiable(_records);

  /// 적립할 때 동전·금액 효과와 금액이 올라가는 애니메이션을 보여줄지. 기본 켜짐.
  /// 기기의 "동작 줄이기"가 켜져 있으면 이 값과 상관없이 효과를 끈다(화면에서 판단).
  bool get farmAnimation => _farmAnimation;

  /// 적립할 때 가볍게 진동할지. 기본 켜짐.
  bool get farmHaptic => _farmHaptic;

  /// 다크 테마를 쓰는지. 기본은 라이트(기기 설정을 따르지 않고 사용자가 고른다).
  bool get darkTheme => _darkTheme;

  /// 급여일 아침에 "파밍한 월급이 들어오는 날" 알림을 보낼지. 기본 꺼짐(켤 때 권한을 묻는다).
  /// 급여일을 지정하지 않았으면 켜져 있어도 보내지 않는다.
  bool get paydayAlert => _paydayAlert;

  /// 급여일 알림 시각(자정 기준 분).
  int get paydayAlertMinute => _paydayAlertMinute;

  /// 홈에 놓는 순서: 홈에 고정한 것 먼저(목록 순서, 새로 등록한 것이 맨 앞), 그다음 사용 빈도가 높은 것부터(같으면 만든 순서).
  List<BenefitTemplate> get templatesByFrequency {
    final list = [..._templates];
    mergeSort<BenefitTemplate>(
      list,
      compare: (a, b) => a.pinned != b.pinned
          ? (a.pinned ? -1 : 1)
          : a.pinned
          ? 0
          : a.frequency.index.compareTo(b.frequency.index),
    );
    return list;
  }

  /// 홈에 보일 혜택 칸 수(3 또는 6). 기본 3.
  int get homeTileCount => _homeTileCount;

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    _farmAnimation = _prefs!.getBool(_animationKey) ?? true;
    _farmHaptic = _prefs!.getBool(_hapticKey) ?? true;
    _darkTheme = _prefs!.getBool(_darkThemeKey) ?? false;
    _paydayAlert = _prefs!.getBool(_paydayAlertKey) ?? false;
    _paydayAlertMinute =
        _prefs!.getInt(_paydayAlertMinuteKey) ?? defaultPaydayAlertMinute;
    final tiles = _prefs!.getInt(_homeTileCountKey);
    _homeTileCount = homeTileCounts.contains(tiles)
        ? tiles!
        : homeTileCounts.first;
    final raw = _prefs!.getString(_key);
    if (raw == null) {
      _templates = [...defaultTemplates];
      return;
    }
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      _history = (j['history'] as List)
          .map((e) => SettingsEntry.fromJson(e as Map<String, dynamic>))
          .toList();
      _templates = (j['templates'] as List)
          .map((e) => BenefitTemplate.fromJson(e as Map<String, dynamic>))
          .toList();
      _records = (j['records'] as List)
          .map((e) => BenefitRecord.fromJson(e as Map<String, dynamic>))
          .toList();
      _seq = j['seq'] as int? ?? 0;
    } catch (e) {
      // 읽을 수 없는 데이터면 덮어쓰지 않고 따로 남겨 둔 뒤 새로 시작한다.
      debugPrint('저장 데이터를 읽지 못했습니다: $e');
      await _prefs!.setString('${_key}_broken', raw);
      _history = [];
      _records = [];
      _templates = [...defaultTemplates];
    }
  }

  Future<void> _save() async {
    notifyListeners();
    await _prefs?.setString(
      _key,
      jsonEncode({
        'history': _history.map((e) => e.toJson()).toList(),
        'templates': _templates.map((e) => e.toJson()).toList(),
        'records': _records.map((e) => e.toJson()).toList(),
        'seq': _seq,
      }),
    );
  }

  String _newId(String prefix) =>
      '${prefix}_${now().microsecondsSinceEpoch}_${_seq++}';

  // ---- 설정 ----

  /// 설정 저장. 오늘부터 새 설정으로 계산하고 지난 날은 예전 설정대로 둔다.
  /// 맨 처음 설정은 이번 달 1일부터 적용해 이번 달 누적 월급이 바로 보이게 한다.
  Future<void> saveSettings(WorkSettings settings) async {
    final n = now();
    final today = dateOnly(n);
    final from = _history.isEmpty ? DateTime(n.year, n.month, 1) : today;
    _history.removeWhere((e) => !e.effectiveFrom.isBefore(from));
    _history.add(SettingsEntry(effectiveFrom: from, settings: settings));
    await _save();
  }

  /// [date] 에 적용되는 설정. 첫 설정 이전 날짜면 null.
  WorkSettings? settingsFor(DateTime date) {
    final day = dateOnly(date);
    WorkSettings? found;
    for (final e in _history) {
      if (e.effectiveFrom.isAfter(day)) break;
      found = e.settings;
    }
    return found;
  }

  // ---- 급여 ----

  double salaryOn(DateTime date, DateTime now) {
    final s = settingsFor(date);
    if (s == null) return 0;
    return SalaryCalculator.earnedOn(s, date, now);
  }

  /// 이번 달 1일부터 [now] 까지 쌓인 급여.
  double monthSalary(DateTime now) =>
      _salaryBetween(DateTime(now.year, now.month, 1), now, now);

  double _salaryBetween(DateTime from, DateTime to, DateTime now) {
    var sum = 0.0;
    final today = dateOnly(now);
    final last = to.isAfter(today) ? today : dateOnly(to);
    for (
      var d = dateOnly(from);
      !d.isAfter(last);
      d = DateTime(d.year, d.month, d.day + 1)
    ) {
      sum += salaryOn(d, now);
    }
    return sum;
  }

  // ---- 혜택 기록 ----

  List<BenefitRecord> recordsBetween(DateTime from, DateTime to) {
    final start = dateOnly(from);
    final end = DateTime(to.year, to.month, to.day + 1);
    return _records
        .where((r) => !r.at.isBefore(start) && r.at.isBefore(end))
        .toList();
  }

  List<BenefitRecord> recordsOn(DateTime date) {
    final list = recordsBetween(date, date);
    list.sort((a, b) => b.at.compareTo(a.at));
    return list;
  }

  int benefitBetween(DateTime from, DateTime to) =>
      recordsBetween(from, to).fold(0, (sum, r) => sum + r.amount);

  /// [from]~[to](둘 다 포함) 기간의 급여·혜택 합계.
  PeriodTotals totals(DateTime from, DateTime to, {DateTime? at}) {
    final n = at ?? now();
    return PeriodTotals(
      salary: _salaryBetween(from, to, n).floor(),
      benefit: benefitBetween(from, to),
    );
  }

  /// 월간 결산 합계. 기본 수익을 홈의 "n월 누적 월급"과 같은 방식으로 센다.
  /// - 진행 중인 달: 예상 실수령 × 이번 달이 지난 비율(24시간 고르게, 홈 월 누적과 같은 값)
  /// - 끝난 달: 근무일 하루치 합(달이 끝나면 두 방식이 같은 금액이 된다)
  /// - 앞으로 올 달: 0
  PeriodTotals monthTotals(DateTime month, {DateTime? at}) {
    final n = at ?? now();
    final from = DateTime(month.year, month.month);
    final to = DateTime(month.year, month.month + 1, 0);
    final full = totals(from, to, at: n);
    final s = currentSettings;
    final current = n.year == from.year && n.month == from.month;
    if (!current || s == null) return full;
    // shortcut: 홈과 같게 지금 설정으로 이번 달 전체를 계산함(설정 이력을 나누지 않음)
    final accrued =
        SalaryCalculator.expectedInMonth(s, n) *
        SalaryCalculator.monthElapsedRatio(n);
    return PeriodTotals(salary: accrued.floor(), benefit: full.benefit);
  }

  /// 혜택 종류별 횟수·금액. 금액이 큰 순.
  List<BenefitSummary> summarize(DateTime from, DateTime to) {
    final map = <String, BenefitSummary>{};
    for (final r in recordsBetween(from, to)) {
      final s = map.putIfAbsent(
        r.name,
        () => BenefitSummary(name: r.name, icon: r.icon),
      );
      s.count++;
      s.amount += r.amount;
    }
    return map.values.toList()..sort((a, b) => b.amount.compareTo(a.amount));
  }

  Future<BenefitRecord> credit(BenefitTemplate t) async {
    final record = BenefitRecord(
      id: _newId('r'),
      templateId: t.id,
      name: t.name,
      icon: t.icon,
      amount: t.amount,
      at: now(),
    );
    _records.add(record);
    await _save();
    return record;
  }

  Future<void> removeRecord(String id) async {
    _records.removeWhere((r) => r.id == id);
    await _save();
  }

  // ---- 템플릿 ----

  Future<void> addTemplate({
    required String name,
    required String icon,
    required int amount,
    required UseFrequency frequency,
    bool pinned = false,
  }) async {
    // 고정해 등록한 혜택은 목록 맨 앞에 넣어 홈 첫 칸에 바로 보이게 한다.
    _templates.insert(
      pinned ? 0 : _templates.length,
      BenefitTemplate(
        id: _newId('t'),
        name: name,
        icon: icon,
        amount: amount,
        category: BenefitCategory.custom,
        frequency: frequency,
        pinned: pinned,
      ),
    );
    _trimPins();
    await _save();
  }

  Future<void> updateTemplate(BenefitTemplate t) async {
    final i = _templates.indexWhere((e) => e.id == t.id);
    if (i < 0) return;
    if (t.pinned && !_templates[i].pinned) {
      // 새로 고정한 혜택은 맨 앞으로(홈 첫 칸)
      _templates
        ..removeAt(i)
        ..insert(0, t);
    } else {
      _templates[i] = t;
    }
    _trimPins();
    await _save();
  }

  /// 고정은 홈 칸 수까지만. 넘치면 목록 뒤쪽(가장 오래 고정한 것)부터 푼다.
  bool _trimPins() {
    var kept = 0;
    var changed = false;
    for (final (i, t) in _templates.indexed) {
      if (!t.pinned) continue;
      if (++kept <= _homeTileCount) continue;
      _templates[i] = t.copyWith(pinned: false);
      changed = true;
    }
    return changed;
  }

  Future<void> removeTemplate(String id) async {
    _templates.removeWhere((t) => t.id == id);
    await _save();
  }

  // ---- 파밍 효과 ----

  /// 기기 취향이라 급여·기록과 따로 저장하고, 모든 데이터 지우기에도 남긴다.
  Future<void> setFarmAnimation(bool on) async {
    _farmAnimation = on;
    notifyListeners();
    await _prefs?.setBool(_animationKey, on);
  }

  Future<void> setFarmHaptic(bool on) async {
    _farmHaptic = on;
    notifyListeners();
    await _prefs?.setBool(_hapticKey, on);
  }

  /// 홈 칸 수. 기기 취향이라 모든 데이터 지우기에도 남긴다.
  Future<void> setHomeTileCount(int count) async {
    assert(homeTileCounts.contains(count));
    _homeTileCount = count;
    if (_trimPins()) {
      await _save();
    } else {
      notifyListeners();
    }
    await _prefs?.setInt(_homeTileCountKey, count);
  }

  /// 라이트 ↔ 다크. 기기 취향이라 모든 데이터 지우기에도 남긴다.
  Future<void> toggleTheme() async {
    _darkTheme = !_darkTheme;
    notifyListeners();
    await _prefs?.setBool(_darkThemeKey, _darkTheme);
  }

  // ---- 급여일 알림 ----

  /// 알림 켜고 끄기. 권한은 화면에서 먼저 받는다.
  Future<void> setPaydayAlert(bool on) async {
    _paydayAlert = on;
    notifyListeners();
    await _prefs?.setBool(_paydayAlertKey, on);
  }

  Future<void> setPaydayAlertMinute(int minute) async {
    _paydayAlertMinute = minute;
    notifyListeners();
    await _prefs?.setInt(_paydayAlertMinuteKey, minute);
  }

  // ---- 초기화 ----

  Future<void> resetAll() async {
    _history = [];
    _records = [];
    _templates = [...defaultTemplates];
    _seq = 0;
    notifyListeners();
    await _prefs?.remove(_key);
  }
}
