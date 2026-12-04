import AppIntents
import SwiftUI
import WidgetKit

/// 위젯의 새로고침 버튼. 실행이 끝나면 WidgetKit이 타임라인을 다시 받아 지금 시각 금액을 그린다.
/// 실행되는 동안 금액이 흐려진다(invalidatableContent). 너무 빨리 끝나면 불러오는 느낌이 안 나서 잠깐 기다린다.
struct RefreshIntent: AppIntent {
  static var title: LocalizedStringResource = "새로고침"
  func perform() async throws -> some IntentResult {
    try? await Task.sleep(for: .milliseconds(500))
    return .result()
  }
}

// 앱(lib/home_widget_sync.dart widgetDays)이 공유 저장소에 써 두는 하루별 데이터.
let appGroup = "group.com.salaryfarming.app"

struct WorkDay: Decodable {
  let day: Double
  let start: Double
  let end: Double
  /// 그날 하루치 실수령. 쉬는 날은 0.
  let pay: Double
  /// 오늘 파밍 수익(앱이 넘긴 시점까지). 오늘이 아닌 날은 0.
  let bonus: Double

  var startDate: Date { Date(timeIntervalSince1970: start) }
  var endDate: Date { Date(timeIntervalSince1970: end) }
  var isWorkday: Bool { pay > 0 && end > start }

  func contains(_ t: Date) -> Bool {
    let s = t.timeIntervalSince1970
    return day <= s && s < day + 86400
  }

  /// [t] 까지 출근~퇴근 중 지난 비율 0~1. 점심에도 멈추지 않는다(앱과 같음).
  func ratio(at t: Date) -> Double {
    guard isWorkday else { return 0 }
    return min(max((t.timeIntervalSince1970 - start) / (end - start), 0), 1)
  }

  /// [t] 까지의 오늘의 총 수확 = 기본 수익(하루치 × 지난 비율) + 파밍 수익. 앱 홈과 같은 계산.
  func total(at t: Date) -> Double { pay * ratio(at: t) + bonus }
}

func loadDays() -> [WorkDay]? {
  guard let json = UserDefaults(suiteName: appGroup)?.string(forKey: "days"),
        let data = json.data(using: .utf8)
  else { return nil }
  return try? JSONDecoder().decode([WorkDay].self, from: data)
}

struct HarvestEntry: TimelineEntry {
  let date: Date
  let days: [WorkDay]?

  /// 오늘 데이터. 앱을 한 번도 열지 않았거나 넘겨 둔 날을 다 썼으면 nil.
  var today: WorkDay? { days?.first { $0.contains(date) } }
}

struct Provider: TimelineProvider {
  func placeholder(in context: Context) -> HarvestEntry {
    HarvestEntry(date: Date(), days: [])
  }

  func getSnapshot(in context: Context, completion: @escaping (HarvestEntry) -> Void) {
    completion(HarvestEntry(date: Date(), days: loadDays()))
  }

  /// 위젯은 실시간으로 숫자를 세지 못해서 1분마다 금액을 바꿔 끼운다(막대·근무 시간은 시스템이 매끄럽게 그림).
  /// 3시간치를 미리 넣고, 다 쓰면 iOS가 다시 요청한다.
  func getTimeline(in context: Context, completion: @escaping (Timeline<HarvestEntry>) -> Void) {
    let days = loadDays()
    let now = Date()
    let minute = Calendar.current.dateInterval(of: .minute, for: now)!.start
    let entries = (0..<180).map {
      HarvestEntry(date: $0 == 0 ? now : minute.addingTimeInterval(Double($0) * 60), days: days)
    }
    completion(Timeline(entries: entries, policy: .atEnd))
  }
}

extension Color {
  init(hex: UInt32) {
    self.init(
      red: Double((hex >> 16) & 0xFF) / 255,
      green: Double((hex >> 8) & 0xFF) / 255,
      blue: Double(hex & 0xFF) / 255)
  }
}

/// 위젯 색(앱 AppPalette 와 같은 값). 위젯은 UIColor 동적 색을 저장하지 못해서 colorScheme 으로 고른다.
struct Palette {
  let ink, inkSoft, salary, track: Color
  /// 배경: 왼쪽 위에서 오른쪽 아래로 옅게 번지는 그라데이션.
  let background: LinearGradient

  init(_ scheme: ColorScheme) {
    let dark = scheme == .dark
    background = LinearGradient(
      colors: dark ? [Color(hex: 0x1F2D25), Color(hex: 0x111A15)] : [Color(hex: 0xFFFFFF), Color(hex: 0xE6F4EB)],
      startPoint: .topLeading, endPoint: .bottomTrailing)
    ink = Color(hex: dark ? 0xE4EEE6 : 0x20382B)
    inkSoft = Color(hex: dark ? 0xA3B5A8 : 0x607565)
    salary = Color(hex: dark ? 0x5CC793 : 0x27875C)
    track = Color(hex: dark ? 0x2C5A43 : 0xBCE8C8)
  }
}

func won(_ v: Double) -> String {
  let f = NumberFormatter()
  f.numberStyle = .decimal
  return (f.string(from: NSNumber(value: Int(v))) ?? "0") + "원"
}

/// 동전 한 닢(옆에서 본 납작한 원기둥). 옆면·윗면에 금속 그라데이션. [face] 면 윗면에 ₩.
struct Coin: View {
  let size: CGFloat
  let face: Bool

  static let side = LinearGradient(
    colors: [0xA87720, 0xE9BE55, 0xF6D37A, 0xC8952E, 0x946715].map { Color(hex: $0) },
    startPoint: .leading, endPoint: .trailing)
  static let top = LinearGradient(
    colors: [0xFBE08E, 0xEDBF4F, 0xD9A23A].map { Color(hex: $0) },
    startPoint: .topLeading, endPoint: .bottomTrailing)

  var body: some View {
    let h = size * 0.36, t = size * 0.14
    ZStack(alignment: .top) {
      Ellipse().fill(Self.side).frame(width: size, height: h).offset(y: t)
      Rectangle().fill(Self.side).frame(width: size, height: t).offset(y: h / 2)
      // 아래 테두리. 위 동전이 윗부분을 덮어 닢 사이 경계만 남는다.
      Ellipse().stroke(Color(hex: 0x7E5612).opacity(0.7), lineWidth: 0.8).frame(width: size, height: h).offset(y: t)
      Ellipse().fill(Self.top).frame(width: size, height: h)
      Ellipse().stroke(Color(hex: 0xFFF0B8).opacity(0.8), lineWidth: 0.8)
        .frame(width: size * 0.74, height: h * 0.64).offset(y: h * 0.18)
      if face {
        Text("₩")
          .font(.system(size: h * 0.55, weight: .bold))
          .foregroundStyle(Color(hex: 0xB07D22))
          .frame(height: h)
      }
    }
    .frame(width: size, height: h + t, alignment: .top)
  }
}

/// 오늘 진행률만큼 쌓이는 동전(0~10닢). 실제로 쌓은 것처럼 닢마다 조금씩 어긋나고, 바닥에 그림자가 진다.
/// 출근 전·쉬는 날은 흐린 동전 한 닢(빈 자리), 퇴근하면 10닢.
struct CoinStack: View {
  let count: Int
  let size: CGFloat
  static let max = 10
  /// 닢마다 좌우로 어긋나는 정도(동전 폭 대비). 안드로이드와 같은 값.
  static let jitter: [CGFloat] = [0, 0.09, -0.06, 0.12, -0.1, 0.04, -0.13, 0.08, -0.03, 0.11]

  var body: some View {
    let step = size * 0.14
    ZStack(alignment: .bottom) {
      Ellipse()
        .fill(RadialGradient(colors: [.black.opacity(0.22), .clear], center: .center, startRadius: 0, endRadius: size * 0.85))
        .frame(width: size * 1.7, height: size * 0.42)
      if count == 0 {
        Coin(size: size, face: true).opacity(0.25).offset(y: -size * 0.1)
      }
      ForEach(0..<count, id: \.self) { i in
        Coin(size: size, face: i == count - 1)
          .offset(x: Self.jitter[i] * size, y: -size * 0.1 - CGFloat(i) * step)
      }
    }
    .frame(height: size * 0.42 + size * 0.1 + CGFloat(Self.max) * step + size * 0.4, alignment: .bottom)
    .accessibilityHidden(true)
  }
}

struct HarvestWidgetView: View {
  let entry: HarvestEntry
  @Environment(\.colorScheme) var scheme
  @Environment(\.widgetFamily) var family

  /// 쌓인 동전 수. 근무를 시작했으면 적어도 1닢.
  var coins: Int {
    let r = entry.today?.ratio(at: entry.date) ?? 0
    return r <= 0 ? 0 : Swift.max(1, Int((r * Double(CoinStack.max)).rounded(.up)))
  }

  var body: some View {
    let c = Palette(scheme)
    Group {
      if family == .systemMedium {
        HStack(spacing: 12) {
          info(c)
          CoinStack(count: coins, size: 44)
            .frame(width: 70)
        }
      } else {
        // 작은 칸은 동전 탑을 둘 자리가 없어(글자와 겹침) 금액·막대·문구만.
        info(c)
      }
    }
    .containerBackground(c.background, for: .widget)
  }

  func info(_ c: Palette) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("오늘의 총 수확")
        .font(.custom("Pretendard-Regular", size: 13))
        .foregroundStyle(c.inkSoft)
      Spacer(minLength: 4)
      HStack(spacing: 4) {
        let total = entry.today?.total(at: entry.date) ?? 0
        Text(won(total))
          .font(.custom("Pretendard-SemiBold", size: 26))
          .monospacedDigit()
          .foregroundStyle(c.ink)
          .minimumScaleFactor(0.5)
          .lineLimit(1)
          // 새로고침 중에는 흐려지고, 새 금액은 숫자가 굴러 올라가며 바뀐다.
          .invalidatableContent()
          .contentTransition(.numericText(value: total))
        // 새로고침은 금액 바로 옆(사용자 요청).
        Button(intent: RefreshIntent()) {
          Image(systemName: "arrow.clockwise")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(c.inkSoft)
            .frame(width: 28, height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("새로고침")
        Spacer(minLength: 0)
      }
      Spacer(minLength: 8)
      bar
        .background(Capsule().fill(c.track))
        .clipShape(Capsule())
      Spacer(minLength: 8)
      status
        .font(.custom("Pretendard-Regular", size: 12))
        .monospacedDigit()
        .foregroundStyle(c.inkSoft)
        .minimumScaleFactor(0.7)
        .lineLimit(1)
    }
  }

  var working: WorkDay? {
    guard let d = entry.today, d.isWorkday,
          d.startDate <= entry.date, entry.date < d.endDate
    else { return nil }
    return d
  }

  /// 오늘 근무 진행 막대. 근무 중에는 시스템이 출근~퇴근 사이를 끊김 없이 채운다.
  @ViewBuilder var bar: some View {
    if let d = working {
      ProgressView(timerInterval: d.startDate...d.endDate, countsDown: false) {
        EmptyView()
      } currentValueLabel: {
        EmptyView()
      }
      .tint(Palette(scheme).salary)
    } else {
      ProgressView(value: entry.today?.ratio(at: entry.date) ?? 0)
        .tint(Palette(scheme).salary)
    }
  }

  /// 아래 한 줄(사용자가 정한 문구). 근무 중에는 퇴근까지 남은 시간이 1초마다 줄어든다.
  @ViewBuilder var status: some View {
    if let d = working {
      // 타이머 Text 는 폭을 정하지 않아 HStack 에 넣으면 그리기가 실패한다. 한 줄로 이어 붙인다.
      Text("퇴근까지 ") + Text(timerInterval: d.startDate...d.endDate, countsDown: true) + Text(" 남음")
    } else if let d = entry.today {
      if !d.isWorkday {
        Text("오늘은 쉬는 날이에요!")
      } else if entry.date < d.startDate {
        Text("아직 출근 전, 커피 한 잔 어때요?")
      } else {
        Text("오늘 하루도 고생하셨어요!")
      }
    } else {
      Text("앱을 열면 다시 계산해요")
    }
  }
}

@main
struct SalaryWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "SalaryWidget", provider: Provider()) { entry in
      HarvestWidgetView(entry: entry)
    }
    .configurationDisplayName("오늘의 총 수확")
    .description("출근부터 퇴근까지 오늘 번 돈이 쌓이는 걸 보여 줘요")
    .supportedFamilies([.systemSmall, .systemMedium])
  }
}

#Preview(as: .systemSmall) {
  SalaryWidget()
} timeline: {
  HarvestEntry(date: Date(), days: [])
}
