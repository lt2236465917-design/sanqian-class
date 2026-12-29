import 'package:flutter/material.dart';

import '../../../Models/PersonalSchedule.dart';
import '../../../Resources/CourseCardBackground.dart';
import '../../../Resources/DesignTokens.dart';
import '../../../Utils/SavedCourseFacts.dart';
import 'ScheduleStatusBadge.dart';
import 'CourseCardSurface.dart';

Color? regularCourseCardColor(ColorScheme colors) =>
    colors.brightness == Brightness.light ? Colors.white : null;

/// The same course uses the same accent across the agenda and both grids.
/// Keep red for errors and schedule conflicts.
Color courseAccent(ColorScheme scheme, CourseOccurrence item) {
  final dark = scheme.brightness == Brightness.dark;
  final seed =
      item.course.courseId ??
      (item.course.name ?? '').runes.fold<int>(
        0,
        (hash, code) => hash * 31 + code,
      );
  final palette = dark
      ? const [
          0xFFD9C6FF,
          0xFF8BDED0,
          0xFFFFC69A,
          0xFFABCCFF,
          0xFFE6BDD6,
          0xFFBBD796,
        ]
      : const [
          0xFF5F4087,
          0xFF16635C,
          0xFF874716,
          0xFF335B90,
          0xFF844566,
          0xFF466429,
        ];
  return Color(palette[seed.abs() % palette.length]);
}

String courseTimeLabel(
  String? period,
  String? clock, {
  String separator = '  ',
}) {
  if (period == clock && clock != null) return clock;
  if (period == null || period == '时间待定') return clock ?? '时间待定';
  return "$period$separator${clock ?? '具体时间待定'}";
}

class ScheduleCourseCard extends StatelessWidget {
  final CourseOccurrence item;
  final DateTime now;
  final bool featured;
  final CourseCardBackground background;
  final String? dateLabel;
  final bool conflict;
  final VoidCallback? onTap;

  const ScheduleCourseCard({
    super.key,
    required this.item,
    required this.now,
    required this.onTap,
    this.featured = false,
    this.background = CourseCardBackground.water,
    this.dateLabel,
    this.conflict = false,
  });

  String _remaining(DateTime boundary) {
    final minutes = (boundary.difference(now).inMilliseconds / 60000).ceil();
    if (minutes < 60) return '$minutes 分钟';
    final remainder = minutes % 60;
    return '${minutes ~/ 60} 小时${remainder == 0 ? '' : ' $remainder 分钟'}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final facts = SavedCourseFacts.fromCourse(item.course);
    final active = item.isOngoing(now);
    final ended = item.end?.isAfter(now) == false;
    final accent = courseAccent(colors, item);
    final ink = colors.onSurface;
    final muted = colors.onSurfaceVariant;
    final time = courseTimeLabel(item.period, item.clockRange);
    final status = active
        ? '正在上课'
        : featured
        ? '下一节课'
        : ended
        ? '已结束'
        : null;
    final countdown = featured && dateLabel == null && item.start != null
        ? active
              ? '还有 ${_remaining(item.end!)} 下课'
              : '${_remaining(item.start!)}后上课'
        : null;

    final progress = featured && active
        ? (now.difference(item.start!).inMilliseconds /
                  item.end!.difference(item.start!).inMilliseconds)
              .clamp(0.0, 1.0)
        : null;
    final timeText = Text(
      time,
      style: TextStyle(
        fontSize: DesignTokens.fontMeta,
        height: 1.4,
        color: muted,
        fontWeight: FontWeight.w500,
      ),
    );
    final title = Text(
      item.course.name ?? '未命名课程',
      style: TextStyle(
        fontSize: featured ? DesignTokens.fontTitle : DesignTokens.fontHeadline,
        height: 1.35,
        fontWeight: FontWeight.w600,
        color: ink,
      ),
    );
    final content = Semantics(
      button: onTap != null,
      child: InkWell(
        onTap: onTap,
        child: Opacity(
          opacity: ended ? .65 : 1,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: DesignTokens.spaceLg,
              vertical: featured ? DesignTokens.spaceMd : DesignTokens.spaceLg,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (featured) ...[
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: DesignTokens.spaceSm,
                    runSpacing: DesignTokens.spaceXs,
                    children: [
                      ScheduleStatusBadge(status!, translucent: true),
                      if (dateLabel != null || countdown != null)
                        Text(
                          dateLabel ?? countdown!,
                          style: TextStyle(
                            fontSize: DesignTokens.fontMeta,
                            fontWeight: FontWeight.w500,
                            color: ink,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: DesignTokens.spaceSm),
                  _pair(
                    timeText,
                    Icons.place_outlined,
                    facts.classroomLabel,
                    muted,
                  ),
                  const SizedBox(height: DesignTokens.spaceXs),
                  _pair(
                    title,
                    Icons.person_outline_rounded,
                    facts.teacher,
                    muted,
                  ),
                ] else ...[
                  Row(
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: accent,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const SizedBox(width: 4, height: 16),
                      ),
                      const SizedBox(width: DesignTokens.spaceSm),
                      Expanded(child: timeText),
                      if (status != null) ...[
                        const SizedBox(width: DesignTokens.spaceSm),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 116),
                          child: ScheduleStatusBadge(
                            status,
                            emphasized: active,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: DesignTokens.spaceSm),
                  title,
                  const SizedBox(height: DesignTokens.spaceXs),
                  _line(Icons.place_outlined, facts.classroomLabel, muted),
                  if (facts.teacher != null) ...[
                    const SizedBox(height: DesignTokens.spaceXs),
                    _line(Icons.person_outline_rounded, facts.teacher!, muted),
                  ],
                ],
                if (conflict) ...[
                  const SizedBox(height: DesignTokens.spaceSm),
                  _line(Icons.event_busy_outlined, '与其他课程时间重叠', colors.error),
                ],
                if (progress != null) ...[
                  const SizedBox(height: DesignTokens.spaceMd),
                  LinearProgressIndicator(
                    value: progress,
                    semanticsLabel: '本节课进度',
                    color: colors.primary,
                    backgroundColor: colors.primary.withValues(alpha: .15),
                    minHeight: 4,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    final shape = CardTheme.of(context).shape;
    return Card(
      shape:
          !featured &&
              colors.brightness == Brightness.light &&
              shape is OutlinedBorder
          ? shape.copyWith(
              side: shape.side.copyWith(
                color: shape.side.color.withValues(alpha: .60),
              ),
            )
          : null,
      color: featured
          ? colors.surface.withValues(alpha: .42)
          : regularCourseCardColor(colors),
      clipBehavior: Clip.antiAlias,
      child: featured
          ? Stack(
              children: [
                Positioned.fill(child: CourseCardSurface(background)),
                content,
              ],
            )
          : content,
    );
  }

  Widget _pair(Widget leading, IconData icon, String? detail, Color color) {
    if (detail == null) return leading;
    return LayoutBuilder(
      builder: (context, bounds) => Row(
        children: [
          Expanded(child: leading),
          const SizedBox(width: DesignTokens.spaceSm),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: bounds.maxWidth * .46),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: color),
                const SizedBox(width: DesignTokens.spaceXs),
                Flexible(
                  child: Text(
                    detail,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontSize: DesignTokens.fontMeta,
                      height: 1.4,
                      fontWeight: FontWeight.w500,
                      color: color,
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

  Widget _line(IconData icon, String text, Color color) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Icon(icon, size: 18, color: color),
      ),
      const SizedBox(width: DesignTokens.spaceSm),
      Expanded(
        child: Text(
          text,
          style: TextStyle(
            height: 1.45,
            fontSize: DesignTokens.fontBody,
            color: color,
            fontWeight: FontWeight.w400,
          ),
        ),
      ),
    ],
  );
}
