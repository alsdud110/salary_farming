import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../motion.dart';
import '../theme.dart';

/// 아이폰 알람처럼 오전/오후·시·분을 위아래로 돌려 고르는 시간 선택 시트.
/// 고른 시각을 자정 기준 분으로 돌려주고, 취소하면 null.
Future<int?> showTimeWheel(
  BuildContext context, {
  required String title,
  required int initialMinute,
}) {
  return showModalBottomSheet<int>(
    context: context,
    sheetAnimationStyle: Motion.sheet,
    showDragHandle: false,
    backgroundColor: context.colors.card,
    builder: (_) => _TimeWheelSheet(title: title, initialMinute: initialMinute),
  );
}

/// 시간 휠과 같은 모양으로 목록에서 하나를 돌려 고르는 시트(예: 월급날 1일~말일).
/// 고른 위치를 돌려주고, 취소하면 null.
Future<int?> showListWheel(
  BuildContext context, {
  required String title,
  required List<String> items,
  required int initialIndex,
}) {
  return showModalBottomSheet<int>(
    context: context,
    sheetAnimationStyle: Motion.sheet,
    showDragHandle: false,
    backgroundColor: context.colors.card,
    builder: (_) => _ListWheelSheet(
      title: title,
      items: items,
      initialIndex: initialIndex,
    ),
  );
}

class _ListWheelSheet extends StatefulWidget {
  const _ListWheelSheet({
    required this.title,
    required this.items,
    required this.initialIndex,
  });

  final String title;
  final List<String> items;
  final int initialIndex;

  @override
  State<_ListWheelSheet> createState() => _ListWheelSheetState();
}

class _ListWheelSheetState extends State<_ListWheelSheet> {
  late int _index = widget.initialIndex;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _WheelHeader(
            title: widget.title,
            onDone: () => Navigator.pop(context, _index),
          ),
          const Divider(),
          SizedBox(
            height: 216,
            child: CupertinoPicker(
              itemExtent: 40,
              scrollController: FixedExtentScrollController(
                initialItem: widget.initialIndex,
              ),
              onSelectedItemChanged: (i) => _index = i,
              children: [
                for (final item in widget.items)
                  Center(
                    child: Text(
                      item,
                      style: TextStyle(
                        fontFamily: appFont,
                        fontSize: 22,
                        color: context.colors.ink,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

/// 취소 · 제목 · 확인 (아이폰 알람 편집 화면과 같은 배치)
class _WheelHeader extends StatelessWidget {
  const _WheelHeader({required this.title, required this.onDone});

  final String title;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      child: Row(
        children: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            style: TextButton.styleFrom(foregroundColor: context.colors.inkSoft),
            child: const Text('취소'),
          ),
          Expanded(
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
          ),
          TextButton(
            onPressed: onDone,
            child: const Text(
              '확인',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _TimeWheelSheet extends StatefulWidget {
  const _TimeWheelSheet({required this.title, required this.initialMinute});

  final String title;
  final int initialMinute;

  @override
  State<_TimeWheelSheet> createState() => _TimeWheelSheetState();
}

class _TimeWheelSheetState extends State<_TimeWheelSheet> {
  late int _minute = widget.initialMinute;

  @override
  Widget build(BuildContext context) {
    final initial = DateTime(
      2000,
      1,
      1,
      widget.initialMinute ~/ 60,
      widget.initialMinute % 60,
    );
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _WheelHeader(
            title: widget.title,
            onDone: () => Navigator.pop(context, _minute),
          ),
          const Divider(),
          SizedBox(
            height: 216,
            child: CupertinoTheme(
              data: CupertinoThemeData(
                textTheme: CupertinoTextThemeData(
                  dateTimePickerTextStyle: TextStyle(
                    fontFamily: appFont,
                    fontSize: 22,
                    color: context.colors.ink,
                  ),
                ),
              ),
              child: CupertinoDatePicker(
                mode: CupertinoDatePickerMode.time,
                initialDateTime: initial,
                use24hFormat: false,
                onDateTimeChanged: (t) => _minute = t.hour * 60 + t.minute,
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}
