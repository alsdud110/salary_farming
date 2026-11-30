// 안드로이드 알림 아이콘(상태 표시줄용 흰 실루엣)을 만든다.
//
//   dart run tool/make_notification_icon.dart
//
// 입력: android/app/src/main/res/mipmap-xxxhdpi/ic_launcher_foreground.png (적응형 아이콘 앞 그림, 투명 배경)
// 출력: android/app/src/main/res/drawable-{m,h,xh,xxh,xxxh}dpi/ic_notification.png
//
// 적응형 아이콘 앞 그림은 108dp 캔버스 가운데 그림이 있다. 가운데를 잘라 24dp 로 줄이고,
// 색은 모두 흰색으로 바꾸고 투명도만 남긴다(안드로이드가 알림 아이콘을 실루엣으로 그린다).
import 'dart:io';

import 'package:image/image.dart' as img;

const res = 'android/app/src/main/res';
const densities = {'mdpi': 1.0, 'hdpi': 1.5, 'xhdpi': 2.0, 'xxhdpi': 3.0, 'xxxhdpi': 4.0};

void main() {
  final src = img.decodePng(
    File('$res/mipmap-xxxhdpi/ic_launcher_foreground.png').readAsBytesSync(),
  )!;
  // 그림이 실제로 있는 영역(투명하지 않은 픽셀)만 잘라 정사각형으로 맞춘다.
  var minX = src.width, minY = src.height, maxX = 0, maxY = 0;
  for (final p in src) {
    if (p.a > 24) {
      if (p.x < minX) minX = p.x;
      if (p.y < minY) minY = p.y;
      if (p.x > maxX) maxX = p.x;
      if (p.y > maxY) maxY = p.y;
    }
  }
  final side = [maxX - minX, maxY - minY].reduce((a, b) => a > b ? a : b) + 1;
  final cx = (minX + maxX) ~/ 2, cy = (minY + maxY) ~/ 2;
  final square = img.Image(width: side, height: side, numChannels: 4);
  img.compositeImage(square, src, dstX: side ~/ 2 - cx, dstY: side ~/ 2 - cy);
  for (final p in square) {
    p
      ..r = 255
      ..g = 255
      ..b = 255;
  }
  for (final MapEntry(key: name, value: scale) in densities.entries) {
    // 24dp 캔버스에 2dp 여백.
    final full = (24 * scale).round();
    final inner = (20 * scale).round();
    final small = img.copyResize(
      square,
      width: inner,
      height: inner,
      interpolation: img.Interpolation.average,
    );
    final out = img.Image(width: full, height: full, numChannels: 4);
    img.compositeImage(out, small, dstX: (full - inner) ~/ 2, dstY: (full - inner) ~/ 2);
    Directory('$res/drawable-$name').createSync(recursive: true);
    File('$res/drawable-$name/ic_notification.png').writeAsBytesSync(img.encodePng(out));
    stdout.writeln('drawable-$name/ic_notification.png ${full}x$full');
  }
}
