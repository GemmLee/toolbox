import 'package:flutter/material.dart';

/// 列表项进场：淡入 + 上浮 10dp，按 [index] 依次错开（最多错开 6 档）。
///
/// 与工具页打开动效同一套语言：easeOutCubic、时长短；系统关闭动画时直接显示。
class StaggerIn extends StatelessWidget {
  const StaggerIn({super.key, required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final start = (index * 0.07).clamp(0.0, 0.42);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 340),
      curve: Interval(start, 1, curve: Curves.easeOutCubic),
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * 10),
          child: child,
        ),
      ),
      child: child,
    );
  }
}
