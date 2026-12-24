import 'package:flutter/material.dart';

import '../../../Models/PersonalSchedule.dart';
import '../../../Utils/SavedCourseFacts.dart';
import 'ScheduleStatusBadge.dart';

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
  final String? dateLabel;
  final bool conflict;
  final VoidCallback onTap;

  const ScheduleCourseCard({
    super.key,
    required this.item,
    required this.now,
    required this.onTap,
    this.featured = false,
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
    final dark = colors.brightness == Brightness.dark;
    final facts = SavedCourseFacts.fromCourse(item.course);
    final active = item.isOngoing(now);
    final ended = item.end?.isAfter(now) == false;
    final accent = courseAccent(colors, item);
    final ink = featured ? Colors.white : colors.onSurface;
    final muted = featured ? const Color(0xFFF0EAFD) : colors.onSurfaceVariant;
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

    return Card(
      clipBehavior: Clip.antiAlias,
      shape: featured
          ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(24))
          : null,
      child: Semantics(
        button: true,
        child: Ink(
          decoration: featured
              ? BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: dark
                        ? const [Color(0xFF503C72), Color(0xFF30263E)]
                        : const [Color(0xFF553979), Color(0xFF705394)],
                  ),
                )
              : null,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.all(featured ? 20 : 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (featured) ...[
                    Row(
                      children: [
                        Expanded(
                          child: Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 10,
                            runSpacing: 8,
                            children: [
                              ScheduleStatusBadge(status!, inverse: true),
                              if (countdown != null)
                                Text(
                                  countdown,
                                  style: TextStyle(
                                    color: ink,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          color: muted,
                          size: 22,
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      item.course.name ?? '未命名课程',
                      style: TextStyle(
                        fontSize: 23,
                        height: 1.32,
                        fontWeight: FontWeight.w700,
                        color: ink,
                      ),
                    ),
                    const SizedBox(height: 14),
                    _line(
                      Icons.access_time_rounded,
                      dateLabel == null ? time : '$dateLabel · $time',
                      ink,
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
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            time,
                            style: TextStyle(
                              fontSize: 15,
                              height: 1.4,
                              color: accent,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (status != null) ...[
                          const SizedBox(width: 8),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 116),
                            child: ScheduleStatusBadge(
                              status,
                              emphasized: active,
                            ),
                          ),
                        ] else
                          Icon(
                            Icons.chevron_right_rounded,
                            color: colors.outline,
                            size: 20,
                          ),
                      ],
                    ),
                    const SizedBox(height: 9),
                    Text(
                      item.course.name ?? '未命名课程',
                      style: TextStyle(
                        fontSize: 18,
                        height: 1.38,
                        fontWeight: FontWeight.w600,
                        color: ink,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  _line(
                    Icons.place_outlined,
                    facts.classroomLabel,
                    featured ? ink : muted,
                    strong: featured,
                  ),
                  if (facts.teacher != null) ...[
                    const SizedBox(height: 5),
                    _line(Icons.person_outline_rounded, facts.teacher!, muted),
                  ],
                  if (conflict) ...[
                    const SizedBox(height: 10),
                    _line(
                      Icons.event_busy_outlined,
                      '与其他课程时间重叠',
                      featured ? ink : colors.error,
                    ),
                  ],
                  if (active && featured) ...[
                    const SizedBox(height: 18),
                    LinearProgressIndicator(
                      value:
                          now.difference(item.start!).inMilliseconds /
                          item.end!.difference(item.start!).inMilliseconds,
                      semanticsLabel: '本节课进度',
                      color: Colors.white,
                      backgroundColor: Colors.white24,
                      minHeight: 4,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _line(
    IconData icon,
    String text,
    Color color, {
    bool strong = false,
  }) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Icon(icon, size: 18, color: color),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          text,
          style: TextStyle(
            height: 1.42,
            fontSize: strong ? 17 : 15,
            color: color,
            fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    ],
  );
}
