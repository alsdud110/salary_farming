import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../motion.dart';

/// 글자 애니메이션. 보상·축하·첫인상 순간에만 쓴다.
///
/// 모두 원래 [Text] 를 그대로 두고 그 위·아래에 효과만 더한다.
/// 그래서 화면 낭독기는 문장 전체를 한 번에 읽고, 테스트의 find.text 도 그대로 찾는다.
/// 기기의 "움직임 줄이기"가 켜져 있으면 끝난 모습으로 바로 보인다.

/// [delay] 뒤에 [duration] 동안 0→1 로 가는 값을 [builder] 에 넘긴다. 움직임 줄이기면 바로 1.
class _Progress extends StatelessWidget {
  const _Progress({
    required this.duration,
    required this.builder,
    this.delay = Duration.zero,
    this.curve = Curves.linear,
  });

  final Duration duration;
  final Duration delay;
  final Curve curve;
  final Widget Function(BuildContext context, double t) builder;

  @override
  Widget build(BuildContext context) {
    if (Motion.reduced(context)) return builder(context, 1);
    final total = delay + duration;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: total,
      curve: Interval(
        delay.inMicroseconds / total.inMicroseconds,
        1,
        curve: curve,
      ),
      builder: (context, t, _) => builder(context, t),
    );
  }
}

// ---------------------------------------------------------------------------
// 흐림 → 또렷

/// 흐릿하게 시작해 또렷해진다(스플래시의 앱 이름).
class BlurIn extends StatelessWidget {
  const BlurIn({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 600),
    this.sigma = 8,
  });

  final Widget child;
  final Duration duration;
  final double sigma;

  @override
  Widget build(BuildContext context) => _Progress(
    duration: duration,
    curve: Curves.easeOut,
    builder: (context, t) {
      final s = sigma * (1 - t);
      return ImageFiltered(
        enabled: s > 0.01,
        imageFilter: ImageFilter.blur(sigmaX: s, sigmaY: s),
        child: child,
      );
    },
  );
}

// ---------------------------------------------------------------------------
// 형광펜 · 밑줄

enum MarkKind { highlight, underline }

/// [text] 안의 [mark] 부분에 형광펜(또는 밑줄)이 왼쪽부터 칠해진다.
/// 글자 위치는 실제로 그린 [Text] 에서 그대로 읽는다(줄이 바뀌어도 맞는다).
class MarkText extends StatefulWidget {
  const MarkText(
    this.text, {
    super.key,
    required this.mark,
    required this.color,
    this.kind = MarkKind.highlight,
    this.style,
    this.delay = Duration.zero,
    this.duration = const Duration(milliseconds: 450),
  });

  final String text;
  final String mark;
  final Color color;
  final MarkKind kind;
  final TextStyle? style;
  final Duration delay;
  final Duration duration;

  @override
  State<MarkText> createState() => _MarkTextState();
}

class _MarkTextState extends State<MarkText> {
  final _textKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final start = widget.text.indexOf(widget.mark);
    final text = Text(widget.text, key: _textKey, style: widget.style);
    if (widget.mark.isEmpty || start < 0) return text;
    return _Progress(
      duration: widget.duration,
      delay: widget.delay,
      curve: Curves.easeOutCubic,
      builder: (context, t) => CustomPaint(
        painter: _MarkPainter(
          textKey: _textKey,
          start: start,
          end: start + widget.mark.length,
          progress: t,
          kind: widget.kind,
          color: widget.color,
        ),
        child: text,
      ),
    );
  }
}

class _MarkPainter extends CustomPainter {
  _MarkPainter({
    required this.textKey,
    required this.start,
    required this.end,
    required this.progress,
    required this.kind,
    required this.color,
  });

  final GlobalKey textKey;
  final int start;
  final int end;
  final double progress;
  final MarkKind kind;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;
    final box = textKey.currentContext?.findRenderObject();
    final paragraph = box == null ? null : _findParagraph(box);
    if (paragraph == null || !paragraph.hasSize) return;
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: start, extentOffset: end),
    );
    final total = boxes.fold<double>(0, (w, b) => w + b.right - b.left);
    var left = total * progress;
    final paint = Paint()..color = color;
    for (final b in boxes) {
      if (left <= 0) break;
      final w = math.min(left, b.right - b.left);
      left -= w;
      final h = b.bottom - b.top;
      final rect = kind == MarkKind.highlight
          ? Rect.fromLTRB(
              b.left - 2,
              b.top + h * 0.52,
              b.left + w + 2,
              b.bottom - h * 0.06,
            )
          : Rect.fromLTRB(b.left, b.bottom - 1, b.left + w, b.bottom + 1);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(2)),
        paint,
      );
    }
  }

  static RenderParagraph? _findParagraph(RenderObject o) {
    if (o is RenderParagraph) return o;
    RenderParagraph? found;
    o.visitChildren((c) => found ??= _findParagraph(c));
    return found;
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.progress != progress || old.start != start || old.end != end;
}

// ---------------------------------------------------------------------------
// 그라데이션 훑기

/// 글자 위로 빛줄기가 왼쪽에서 오른쪽으로 한 번 지나가고 멈춘다(세팅 완료).
class ShimmerText extends StatelessWidget {
  const ShimmerText(
    this.text, {
    super.key,
    required this.color,
    this.style,
    this.delay = Duration.zero,
    this.duration = const Duration(milliseconds: 1100),
  });

  final String text;
  final Color color;
  final TextStyle? style;
  final Duration delay;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final child = Text(text, style: style);
    return _Progress(
      duration: duration,
      delay: delay,
      curve: Curves.easeInOut,
      builder: (context, t) {
        if (t <= 0 || t >= 1) return child;
        final x = -1.6 + 3.2 * t; // 빛줄기 가운데(정렬 좌표)
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (rect) => LinearGradient(
            begin: Alignment(x - 0.6, 0),
            end: Alignment(x + 0.6, 0),
            colors: [
              color.withValues(alpha: 0),
              color,
              color.withValues(alpha: 0),
            ],
          ).createShader(rect),
          child: child,
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// 글자별 움직임(튀어오르기 · 물결)

/// 글자 하나하나를 [transform] 대로 움직인다. 원문 [Text] 는 투명하게 깔아 크기·낭독·검색을 맡기고,
/// 움직이는 글자는 그 위에 겹쳐 그린다. 끝나면 원문 [Text] 하나만 남는다.
class _CharsMotion extends StatelessWidget {
  const _CharsMotion({
    required this.text,
    required this.style,
    required this.duration,
    required this.delay,
    required this.charSpan,
    required this.transform,
  });

  final String text;
  final TextStyle? style;
  final Duration duration;
  final Duration delay;

  /// 글자 하나가 움직이는 시간 비율(0~1). 나머지는 글자 사이 시차.
  final double charSpan;

  /// 글자 하나의 진행도(0~1)를 받아 그 글자를 감싼다.
  final Widget Function(double t, Widget char) transform;

  @override
  Widget build(BuildContext context) {
    final whole = Text(text, style: style);
    final chars = text.characters.toList();
    return _Progress(
      duration: duration,
      delay: delay,
      builder: (context, t) {
        if (t >= 1) return whole;
        final base = DefaultTextStyle.of(context).style.merge(style);
        final step = chars.length > 1 ? (1 - charSpan) / (chars.length - 1) : 0;
        return Stack(
          children: [
            Text(text, style: base.copyWith(color: Colors.transparent)),
            Positioned.fill(
              child: ExcludeSemantics(
                child: Text.rich(
                  TextSpan(
                    children: [
                      for (final (i, c) in chars.indexed)
                        WidgetSpan(
                          alignment: PlaceholderAlignment.baseline,
                          baseline: TextBaseline.alphabetic,
                          child: transform(
                            ((t - i * step) / charSpan).clamp(0.0, 1.0),
                            Text(c, style: base),
                          ),
                        ),
                    ],
                  ),
                  softWrap: false,
                  overflow: TextOverflow.visible,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 글자가 앞에서부터 차례로 톡 튀어오른다(적립 직후 한마디).
class PopInText extends StatelessWidget {
  const PopInText(
    this.text, {
    super.key,
    this.style,
    this.delay = Duration.zero,
    this.duration = const Duration(milliseconds: 450),
  });

  final String text;
  final TextStyle? style;
  final Duration delay;
  final Duration duration;

  @override
  Widget build(BuildContext context) => _CharsMotion(
    text: text,
    style: style,
    duration: duration,
    delay: delay,
    charSpan: 0.55,
    transform: (t, char) {
      final v = Curves.easeOutBack.transform(t);
      return Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(0, 8 * (1 - v)),
          child: Transform.scale(scale: 0.6 + 0.4 * v, child: char),
        ),
      );
    },
  );
}

/// 글자가 앞에서부터 한 번 물결치고 멈춘다(오늘 월급날).
class WaveText extends StatelessWidget {
  const WaveText(
    this.text, {
    super.key,
    this.style,
    this.delay = Duration.zero,
    this.duration = const Duration(milliseconds: 1200),
    this.height = 4,
  });

  final String text;
  final TextStyle? style;
  final Duration delay;
  final Duration duration;
  final double height;

  @override
  Widget build(BuildContext context) => _CharsMotion(
    text: text,
    style: style,
    duration: duration,
    delay: delay,
    charSpan: 0.45,
    transform: (t, char) => Transform.translate(
      offset: Offset(0, -height * math.sin(math.pi * t)),
      child: char,
    ),
  );
}

// ---------------------------------------------------------------------------
// 숫자 세기

/// 처음에는 0부터, 값이 바뀌면 이전 값에서 새 값까지 숫자가 굴러간다(결산 파밍 수익).
/// 도는 동안에도 최종 문구의 [Text] 를 투명하게 깔아 두어 크기·낭독·검색은 최종 값 기준이다.
class CountUpText extends StatelessWidget {
  const CountUpText({
    super.key,
    required this.value,
    required this.format,
    this.style,
    this.duration = const Duration(milliseconds: 700),
  });

  final int value;
  final String Function(int value) format;
  final TextStyle? style;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final whole = Text(format(value), style: style, maxLines: 1);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value.toDouble()),
      duration: Motion.reduced(context) ? Duration.zero : duration,
      curve: Curves.easeOutCubic,
      builder: (context, v, _) {
        final shown = v.round();
        if (shown == value) return whole;
        final base = DefaultTextStyle.of(context).style.merge(style);
        return Stack(
          children: [
            Text(
              format(value),
              style: base.copyWith(color: Colors.transparent),
              maxLines: 1,
            ),
            Positioned.fill(
              child: ExcludeSemantics(
                child: Text(
                  format(shown),
                  style: base,
                  softWrap: false,
                  overflow: TextOverflow.visible,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
