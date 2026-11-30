import 'models.dart';
import 'tax.dart';

export 'tax.dart' show PayrollDeduction;

/// 지금 근무 상태.
enum WorkPhase {
  dayOff('쉬는 날'),
  beforeWork('출근 전'),
  working('근무 중'),
  onBreak('휴게 중'),
  afterWork('퇴근');

  const WorkPhase(this.label);
  final String label;
}

/// 급여가 쌓이는 한 주기. [start] 0시부터 [end] 0시 직전까지 고르게 쌓인다.
///
/// - 급여일 지정 안 함: 달력의 한 달(11/01 0시 ~ 12/01 0시), 표시는 11/01~11/30.
/// - 월급 10일: 지난 월급날 0시 ~ 이번 월급날 0시(11/10 ~ 12/10). 월급날 0시에 다 차고
///   그날부터 다음 주기가 시작된다. 표시는 11/10~12/10.
/// - 주급 목요일: 지난 목요일 0시 ~ 이번 목요일 0시(11/26 ~ 12/03).
class PayPeriod {
  const PayPeriod._(this.start, this.end, this.payday);

  /// 시작 시각(그날 0시).
  final DateTime start;

  /// 끝 시각(다음 주기 첫날 0시). 급여일을 지정했으면 이 날이 급여일.
  final DateTime end;

  /// 급여일을 지정하지 않았으면 null.
  final Payday? payday;

  PayCycle? get cycle => payday?.cycle;

  /// 화면에 보이는 마지막 날. 급여일이 있으면 급여일, 없으면 그 달 말일.
  DateTime get lastShownDay =>
      payday == null ? DateTime(end.year, end.month, end.day - 1) : end;

  factory PayPeriod.calendarMonth(DateTime now) => PayPeriod._(
    DateTime(now.year, now.month),
    DateTime(now.year, now.month + 1),
    null,
  );

  /// [now] 가 속한 주기. 급여일 당일은 새 주기의 첫날이다.
  factory PayPeriod.of(Payday? payday, DateTime now) {
    if (payday == null) return PayPeriod.calendarMonth(now);
    final today = dateOnly(now);
    switch (payday.cycle) {
      case PayCycle.weekly:
        final back = (today.weekday - payday.day) % 7;
        final start = DateTime(today.year, today.month, today.day - back);
        return PayPeriod._(
          start,
          DateTime(start.year, start.month, start.day + 7),
          payday,
        );
      case PayCycle.monthly:
        final thisMonth = paydayIn(payday, today.year, today.month);
        final start = today.isBefore(thisMonth)
            ? paydayIn(payday, today.year, today.month - 1)
            : thisMonth;
        return PayPeriod._(
          start,
          paydayIn(payday, start.year, start.month + 1),
          payday,
        );
    }
  }

  /// 월급날이 [year]년 [month]월의 며칠인지. 그 달에 없는 날이면 말일.
  static DateTime paydayIn(Payday payday, int year, int month) {
    final last = DateTime(year, month + 1, 0);
    return DateTime(
      last.year,
      last.month,
      payday.day < last.day ? payday.day : last.day,
    );
  }

  /// 바로 다음 주기. 끝 날(급여일)은 다음 주기의 첫날이다.
  PayPeriod get next => PayPeriod.of(payday, end);

  /// [now] 까지 이 주기가 지난 비율 0~1.
  double elapsedRatio(DateTime now) {
    final r =
        now.difference(start).inMicroseconds /
        end.difference(start).inMicroseconds;
    return r.clamp(0.0, 1.0);
  }

  /// 급여일(끝 날)까지 남은 날 수. 오늘이 시작일(=지난 급여일)이면 주기 길이.
  int daysUntilEnd(DateTime now) {
    final today = dateOnly(now);
    return DateTime.utc(end.year, end.month, end.day)
        .difference(DateTime.utc(today.year, today.month, today.day))
        .inDays;
  }
}

/// 실제 급여 계산.
///
/// 기준:
/// - 한 달 금액(세전 연봉·세후 월급·월 계약금)은 세금·공제를 뗀 월 실수령액을
///   그 달 근무일 수로 똑같이 나눠 하루치로 삼는다.
/// - 시급은 급여가 쌓이는 시간(휴게시간 포함 여부는 설정)만큼, 일당은 그대로 하루치가 된다.
/// - 하루치는 급여가 쌓이는 시간 동안 고르게 쌓인다. 휴게시간을 급여에 포함하면
///   출근부터 퇴근까지 쭉, 포함하지 않으면 휴게시간에는 멈춘다.
class SalaryCalculator {
  const SalaryCalculator._();

  static bool isWorkday(WorkSettings s, DateTime date) =>
      s.workWeekdays.contains(date.weekday);

  /// [date] 가 속한 달의 근무일 수.
  static int workdaysInMonth(WorkSettings s, DateTime date) {
    final days = DateTime(date.year, date.month + 1, 0).day;
    var count = 0;
    for (var d = 1; d <= days; d++) {
      if (s.workWeekdays.contains(DateTime(date.year, date.month, d).weekday)) {
        count++;
      }
    }
    return count;
  }

  /// 세전 연봉일 때의 월 공제 내역. 다른 급여 방식이면 null.
  static PayrollDeduction? payroll(WorkSettings s) {
    if (!s.payBasis.usesPayrollTax) return null;
    return TaxCalculator.fromAnnual(
      annualGross: s.payAmount,
      nonTaxableMonthly: s.nonTaxableMonthly,
      dependents: s.dependents,
    );
  }

  /// 3.3% 원천징수 뒤 남는 비율.
  static double _keepRatio(WorkSettings s) =>
      s.appliesWithholding ? 1 - TaxCalculator.withholdingRate : 1;

  /// 한 달 금액 방식의 월 실수령액. 시급·일당이면 null.
  static double? monthlyNet(WorkSettings s) {
    switch (s.payBasis) {
      case PayBasis.annualGross:
        return payroll(s)!.net.toDouble();
      case PayBasis.monthlyNet:
        return s.payAmount.toDouble();
      case PayBasis.monthlyGross:
        return s.payAmount * _keepRatio(s);
      case PayBasis.hourly:
      case PayBasis.daily:
        return null;
    }
  }

  /// 근무일 하루를 다 일했을 때의 실수령 급여. 근무일이 아니면 0.
  static double dailyPay(WorkSettings s, DateTime date) {
    if (!isWorkday(s, date)) return 0;
    switch (s.payBasis) {
      case PayBasis.hourly:
        // 휴게시간을 급여에 포함하면 휴게시간도 시급으로 친다.
        return s.payAmount * s.paidMinutesPerDay / 60 * _keepRatio(s);
      case PayBasis.daily:
        return s.payAmount * _keepRatio(s);
      case PayBasis.annualGross:
      case PayBasis.monthlyNet:
      case PayBasis.monthlyGross:
        final workdays = workdaysInMonth(s, date);
        if (workdays == 0) return 0;
        return monthlyNet(s)! / workdays;
    }
  }

  /// [date] 가 속한 달을 다 일했을 때의 예상 실수령액.
  static double expectedInMonth(WorkSettings s, DateTime date) {
    final monthly = monthlyNet(s);
    if (monthly != null) return monthly;
    final days = DateTime(date.year, date.month + 1, 0).day;
    var sum = 0.0;
    for (var d = 1; d <= days; d++) {
      sum += dailyPay(s, DateTime(date.year, date.month, d));
    }
    return sum;
  }

  /// [now] 가 속한 달이 1일 0시부터 얼마나 지났는지 0~1. 근무 시간과 상관없이 고르게 오른다.
  static double monthElapsedRatio(DateTime now) =>
      PayPeriod.calendarMonth(now).elapsedRatio(now);

  /// [period] 동안 다 일했을 때의 예상 실수령액(누적 카드·위젯의 목표 금액).
  /// - 달력의 한 달이나 월급 주기: 한 달 금액 방식이면 월 실수령 그대로,
  ///   시급·일당이면 기간 안 근무일의 하루치를 더한다.
  /// - 주급 주기: 기간 안 근무일의 하루치를 더한다(한 달 금액이면 그 달 하루치).
  static double expectedInPeriod(WorkSettings s, PayPeriod period) {
    final monthly = monthlyNet(s);
    if (monthly != null && period.cycle != PayCycle.weekly) return monthly;
    var sum = 0.0;
    for (
      var d = period.start;
      d.isBefore(period.end);
      d = DateTime(d.year, d.month, d.day + 1)
    ) {
      sum += dailyPay(s, d);
    }
    return sum;
  }

  /// 하루에 급여가 쌓이는 시간(초).
  static int workSecondsPerDay(WorkSettings s) => s.paidMinutesPerDay * 60;

  /// [now] 시각까지 그날 급여가 쌓인 시간(초).
  /// 휴게시간을 급여에 포함하지 않으면 휴게시간은 빠진다.
  /// 화면에서 금액이 끊김 없이 오르도록 1초보다 작은 단위까지 센다.
  static double workedSeconds(WorkSettings s, DateTime now) {
    if (!isWorkday(s, now)) return 0;
    final sec =
        now.hour * 3600 +
        now.minute * 60 +
        now.second +
        now.millisecond / 1000 +
        now.microsecond / 1e6;
    final start = s.startMinute * 60.0;
    final end = s.endMinute * 60.0;
    if (sec <= start) return 0;
    final clamped = sec < end ? sec : end;
    var worked = clamped - start;
    if (s.hasBreak && !s.paidBreak) {
      final bStart = s.breakStartMinute * 60.0;
      final bEnd = s.breakEndMinute * 60.0;
      if (clamped > bStart) {
        worked -= (clamped < bEnd ? clamped : bEnd) - bStart;
      }
    }
    return worked;
  }

  /// [date] 에 번 급여. 오늘이면 [now] 까지, 지난 날이면 하루치 전부, 앞날이면 0.
  static double earnedOn(WorkSettings s, DateTime date, DateTime now) {
    final day = dateOnly(date);
    final today = dateOnly(now);
    if (day.isAfter(today)) return 0;
    final pay = dailyPay(s, day);
    if (pay == 0) return 0;
    if (day.isBefore(today)) return pay;
    final total = workSecondsPerDay(s);
    if (total <= 0) return 0;
    return pay * workedSeconds(s, now) / total;
  }

  /// 오늘 근무 진행률 0~1.
  static double progress(WorkSettings s, DateTime now) {
    final total = workSecondsPerDay(s);
    if (total <= 0 || !isWorkday(s, now)) return 0;
    return workedSeconds(s, now) / total;
  }

  static WorkPhase phase(WorkSettings s, DateTime now) {
    if (!isWorkday(s, now)) return WorkPhase.dayOff;
    final sec = now.hour * 3600 + now.minute * 60 + now.second;
    if (sec < s.startMinute * 60) return WorkPhase.beforeWork;
    if (sec >= s.endMinute * 60) return WorkPhase.afterWork;
    if (s.hasBreak &&
        sec >= s.breakStartMinute * 60 &&
        sec < s.breakEndMinute * 60) {
      return WorkPhase.onBreak;
    }
    return WorkPhase.working;
  }

  /// 지금 급여가 쌓이고 있는지. 근무 중이거나, 휴게시간을 급여에 포함한 휴게 중.
  static bool isGrowing(WorkSettings s, DateTime now) {
    final p = phase(s, now);
    return p == WorkPhase.working || (p == WorkPhase.onBreak && s.paidBreak);
  }

  /// 근무 중 1초에 쌓이는 금액.
  static double perSecond(WorkSettings s, DateTime date) {
    final total = workSecondsPerDay(s);
    if (total <= 0) return 0;
    return dailyPay(s, date) / total;
  }
}
