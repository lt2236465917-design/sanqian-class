import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../Components/ScheduleDesign.dart';
import '../../../Models/CourseModel.dart';
import '../../../Models/PersonalSchedule.dart';
import '../../../Resources/DesignTokens.dart';
import '../../../Utils/SavedCourseFacts.dart';

class WeekScheduleDetailPage extends StatelessWidget {
  final PersonalSchedule schedule;
  final int week;
  final DateTime now;
  final Color Function(CourseOccurrence) colorForCourse;
  final ValueChanged<Course> onCourseTap;
  final ValueChanged<int>? onWeekChanged;

  const WeekScheduleDetailPage({
    super.key,
    required this.schedule,
    required this.week,
    required this.now,
    required this.colorForCourse,
    required this.onCourseTap,
    this.onWeekChanged,
  });

  static const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];
  static const _timeWidth = 46.0;
  static String _date(DateTime date) => '${date.month}/${date.day}';

  @override
  Widget build(BuildContext context) =>
      scheduleGridScaling(Builder(builder: _buildGrid));

  Widget _buildGrid(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    // Size the grid for the whole term, but never merge courses across weeks.
    final axis = _TimeAxis.fromSchedule(
      schedule.periods,
      schedule.occurrences,
      MediaQuery.textScalerOf(context).scale(1),
    );
    final byWeek = <int, List<_TimeCourse>>{};
    for (final item in schedule.occurrences) {
      final bounds = axis.boundsFor(
        item.course.startTime ?? 0,
        item.course.timeCount ?? 0,
      );
      if (bounds == null) continue;
      (byWeek[item.week] ??= []).add(_TimeCourse(item, bounds.$1, bounds.$2));
    }
    final term = byWeek.map((key, entries) => MapEntry(key, _blocks(entries)));
    final blocks = term[week] ?? const <_CourseBlock>[];
    final today = schedule.weekAt(now) == week ? now.weekday : 0;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: Theme.of(context).brightness == Brightness.dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
                child: Row(
                  children: [
                    if (onWeekChanged != null)
                      IconButton(
                        tooltip: '上一周',
                        onPressed: () => onWeekChanged!(week - 1),
                        icon: const Icon(Icons.chevron_left_rounded),
                      ),
                    Expanded(
                      child: Column(
                        children: [
                          Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 10,
                            children: [
                              const Text(
                                '完整周表',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                week < 1 ? '开学前' : '第 $week 周',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: colors.primary,
                                ),
                              ),
                            ],
                          ),
                          Text(
                            '${_date(schedule.dateFor(week, 1))} — ${_date(schedule.dateFor(week, 7))}',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (onWeekChanged != null)
                      IconButton(
                        tooltip: '下一周',
                        onPressed: () => onWeekChanged!(week + 1),
                        icon: const Icon(Icons.chevron_right_rounded),
                      ),
                    IconButton(
                      tooltip: '关闭完整周表',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded, size: 22),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    SizedBox(
                      width: _timeWidth,
                      child: Text(
                        '时间',
                        style: TextStyle(
                          fontSize: DesignTokens.fontCaption,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                    for (var day = 1; day <= 7; day++)
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          decoration: BoxDecoration(
                            color: day == today
                                ? colors.primaryContainer.withValues(alpha: .6)
                                : null,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(8),
                            ),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Column(
                              children: [
                                Text(
                                  '周${_weekdays[day - 1]}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: day == today
                                        ? colors.primary
                                        : colors.onSurfaceVariant,
                                  ),
                                ),
                                Text(
                                  '${schedule.dateFor(week, day).day}',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: day == today
                                        ? colors.primary
                                        : colors.onSurface,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: ScrollConfiguration(
                  behavior: ScrollConfiguration.of(
                    context,
                  ).copyWith(scrollbars: false),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      if (term.isEmpty) {
                        return Center(
                          child: Text(
                            '这一周暂无课程',
                            style: TextStyle(color: colors.onSurfaceVariant),
                          ),
                        );
                      }
                      final dayWidth = math.max(
                        0.0,
                        (constraints.maxWidth - 24 - _timeWidth) / 7,
                      );
                      axis.fitCourseText(
                        term.values.expand((entries) => entries),
                        dayWidth,
                        context,
                      );
                      final first = blocks.isEmpty
                          ? 0.0
                          : axis.y(
                              blocks
                                  .map((entry) => entry.startRow)
                                  .reduce(math.min),
                            );
                      final viewport = constraints.maxHeight;
                      // Keep the morning visible if the first class already fits.
                      // On a late start, reveal the first class with some context.
                      final offset = first > viewport * .60
                          ? (first - viewport * .12).clamp(
                              0.0,
                              math.max(0.0, axis.height - viewport + 16),
                            )
                          : 0.0;
                      return _WeekViewport(
                        key: ValueKey((schedule.tableId, week)),
                        initialOffset: offset.toDouble(),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: _timeWidth,
                              height: axis.height,
                              child: Stack(
                                children: [
                                  for (var i = 0; i < axis.rows.length; i++)
                                    Positioned(
                                      top: axis.y(i),
                                      height: axis.rows[i].height,
                                      left: 0,
                                      right: 4,
                                      child: _periodLabel(
                                        context,
                                        axis.rows[i],
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            SizedBox(
                              width: math.max(0, dayWidth * 7),
                              height: axis.height,
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Positioned.fill(
                                    child: CustomPaint(
                                      painter: _WeekGridPainter(
                                        axis: axis,
                                        lineColor: colors.outlineVariant
                                            .withValues(alpha: .5),
                                        today: today,
                                        todayColor: colors.primary.withValues(
                                          alpha: .035,
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (blocks.isEmpty)
                                    Positioned(
                                      top: 0,
                                      left: 0,
                                      right: 0,
                                      height: math.min(viewport, axis.height),
                                      child: Center(
                                        child: ColoredBox(
                                          color: colors.surface,
                                          child: Padding(
                                            padding: const EdgeInsets.all(
                                              DesignTokens.spaceSm,
                                            ),
                                            child: Text(
                                              '这一周暂无课程',
                                              style: TextStyle(
                                                color: colors.onSurfaceVariant,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  for (final block in blocks)
                                    Positioned(
                                      left: (block.day - 1) * dayWidth + 2,
                                      width: math.max(0, dayWidth - 4),
                                      top: axis.y(block.startRow) + 2,
                                      height: math.max(
                                        0,
                                        axis.y(block.endRow) -
                                            axis.y(block.startRow) -
                                            4,
                                      ),
                                      child: _courseBlock(context, block),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _periodLabel(BuildContext context, _TimeRow row) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    if (row.isBreak) return const SizedBox.shrink();
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(
        row.start.isEmpty && row.end.isEmpty
            ? row.label
            : row.start.isNotEmpty
            ? row.start
            : row.end,
        style: TextStyle(
          fontSize: DesignTokens.fontCaption,
          height: 1.15,
          color: color,
        ),
      ),
    );
  }

  Widget _courseBlock(BuildContext context, _CourseBlock block) {
    final item = block.courses.first.item;
    final color = colorForCourse(item);
    final multiple = block.courses.length > 1;
    final lines = [
      for (final entry in block.courses)
        (_courseName(entry.item.course), _courseRoom(entry.item.course)),
    ];
    return Semantics(
      button: true,
      label:
          '周${_weekdays[block.day - 1]}，${block.courses.map((entry) => entry.item.clockRange ?? entry.item.period).toSet().join('、')}，${lines.map((line) => '${line.$1}，${line.$2}').join('；')}',
      child: Material(
        color: Color.alphaBlend(
          color.withValues(alpha: .16),
          Theme.of(context).colorScheme.surface,
        ),
        borderRadius: BorderRadius.circular(7),
        clipBehavior: Clip.none,
        child: InkWell(
          onTap: () {
            if (!multiple) {
              onCourseTap(item.course);
              return;
            }
            showModalBottomSheet<void>(
              context: context,
              useSafeArea: true,
              isScrollControlled: true,
              builder: (sheetContext) => SafeArea(
                top: false,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * .7,
                  ),
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                    children: [
                      const Padding(
                        padding: EdgeInsets.all(12),
                        child: Text(
                          '这个时段有多门课程',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      for (final entry in block.courses)
                        ListTile(
                          title: Text(_courseName(entry.item.course)),
                          subtitle: Text(
                            '${entry.item.clockRange ?? entry.item.period}\n${_courseRoom(entry.item.course)}',
                          ),
                          isThreeLine: true,
                          onTap: () {
                            Navigator.pop(sheetContext);
                            onCourseTap(entry.item.course);
                          },
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
          child: ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < lines.length; i++) ...[
                    if (i > 0) const SizedBox(height: 6),
                    Text(
                      lines[i].$1,
                      softWrap: true,
                      style: _courseNameStyle.copyWith(color: color),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      lines[i].$2,
                      softWrap: true,
                      style: _courseRoomStyle.copyWith(color: color),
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
}

class _WeekViewport extends StatefulWidget {
  final double initialOffset;
  final Widget child;

  const _WeekViewport({
    super.key,
    required this.initialOffset,
    required this.child,
  });

  @override
  State<_WeekViewport> createState() => _WeekViewportState();
}

class _WeekViewportState extends State<_WeekViewport> {
  late final _controller = ScrollController(
    initialScrollOffset: widget.initialOffset,
    keepScrollOffset: false,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    controller: _controller,
    key: const ValueKey('week-detail-scroll'),
    padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
    child: widget.child,
  );
}

const _courseNameStyle = TextStyle(
  fontSize: 12,
  height: 1.25,
  fontWeight: FontWeight.w600,
);
const _courseRoomStyle = TextStyle(
  fontSize: DesignTokens.fontCaption,
  height: 1.25,
);

String _courseName(Course course) {
  final name = course.name?.trim() ?? '';
  return name.isEmpty ? '未命名课程' : name;
}

String _courseRoom(Course course) =>
    SavedCourseFacts.fromCourse(course).classroomLabel;

class _TimeCourse {
  final CourseOccurrence item;
  final int startRow;
  final int endRow;
  const _TimeCourse(this.item, this.startRow, this.endRow);
}

class _TimeRow {
  final String start;
  final String end;
  final String label;
  double height;
  final bool isBreak;

  _TimeRow({
    required this.start,
    required this.end,
    required this.height,
    required this.isBreak,
    this.label = '时间待定',
  });
}

class _TimeAxis {
  final List<_TimeRow> rows;
  final List<int> _index;
  late List<double> offsets;

  _TimeAxis(this.rows, this._index);

  static _TimeAxis fromSchedule(
    List<Map> periods,
    List<CourseOccurrence> occurrences,
    double scale,
  ) {
    final used = <int>{};
    final spanned = <int>{};
    for (final occurrence in occurrences) {
      final start = (occurrence.course.startTime ?? 0) - 1;
      final end = start + (occurrence.course.timeCount ?? 0);
      for (var i = start; i <= end && i < periods.length; i++) {
        used.add(i);
        if (end > start) spanned.add(i);
      }
    }
    // Exact clock slots are append-only in storage so edits never renumber
    // another course. Include the term's used slots even on weeks off, while
    // retaining the original order of named bands and multi-period rows.
    final order = <int>[];
    final custom = <int>[];
    final clockAxis = periods.every((p) => '${p['start'] ?? ''}'.isNotEmpty);
    for (var i = 0; i < periods.length; i++) {
      final slot = periods[i];
      if (slot['manual_clock'] == true) {
        if (used.contains(i)) custom.add(i);
      } else if (slot['import_time_kind'] == 'clock' &&
          slot['source_period'] == null &&
          !spanned.contains(i) &&
          clockAxis) {
        custom.add(i);
      } else {
        order.add(i);
      }
    }
    for (final i in custom) {
      final start = '${periods[i]['start'] ?? ''}';
      final position = order.indexWhere((j) {
        final other = '${periods[j]['start'] ?? ''}';
        return other.isNotEmpty && other.compareTo(start) > 0;
      });
      order.insert(position < 0 ? order.length : position, i);
    }
    final indexes = List.filled(periods.length, -1);
    final rows = <_TimeRow>[];
    String latestEnd = '';
    for (final i in order) {
      final p = periods[i];
      final start = '${p['start'] ?? ''}';
      final end = '${p['end'] ?? ''}';
      if (rows.isNotEmpty &&
          start.isNotEmpty &&
          latestEnd.isNotEmpty &&
          _minutes(start) - _minutes(latestEnd) > 5) {
        rows.add(
          _TimeRow(
            start: latestEnd,
            end: start,
            height: 22 * scale,
            isBreak: true,
          ),
        );
      }
      if (end.isEmpty || end.compareTo(latestEnd) > 0) latestEnd = end;
      indexes[i] = rows.length;
      rows.add(
        _TimeRow(
          start: start,
          end: end,
          label: '${p['label'] ?? '第 ${i + 1} 节'}',
          height: 68 * scale,
          isBreak: false,
        ),
      );
    }
    return _TimeAxis(rows, indexes);
  }

  static int _minutes(String value) {
    final parts = value.split(':');
    if (parts.length != 2) return 0;
    return (int.tryParse(parts[0]) ?? 0) * 60 + (int.tryParse(parts[1]) ?? 0);
  }

  (int, int)? boundsFor(int startPeriod, int count) {
    final source = startPeriod - 1;
    final endSource = source + count;
    if (source < 0 ||
        count < 0 ||
        endSource >= _index.length ||
        _index[source] < 0 ||
        _index[endSource] < _index[source]) {
      return null;
    }
    return (_index[source], _index[endSource] + 1);
  }

  /// Every class row uses the tallest cell, so the grid stays even.
  void fitCourseText(
    Iterable<_CourseBlock> blocks,
    double dayWidth,
    BuildContext context,
  ) {
    final textWidth = math.max(8.0, dayWidth - 12);
    final heights = <Course, double>{};
    var uniform = 0.0;
    for (final row in rows) {
      if (!row.isBreak) uniform = math.max(uniform, row.height);
    }
    for (final block in blocks) {
      final teaching = <int>[
        for (var i = block.startRow; i < block.endRow && i < rows.length; i++)
          if (!rows[i].isBreak) i,
      ];
      if (teaching.isEmpty) continue;
      var breakHeight = 0.0;
      for (var i = block.startRow; i < block.endRow && i < rows.length; i++) {
        if (rows[i].isBreak) breakHeight += rows[i].height;
      }
      var needed = 20.0 + 6 * (block.courses.length - 1);
      for (final entry in block.courses) {
        final course = entry.item.course;
        needed += heights.putIfAbsent(
          course,
          () => _courseTextHeight(course, textWidth, context),
        );
      }
      final perRow = math.max(0.0, (needed - breakHeight) / teaching.length);
      uniform = math.max(uniform, perRow);
    }
    offsets = [0];
    for (final row in rows) {
      if (!row.isBreak) row.height = uniform;
      offsets.add(offsets.last + row.height);
    }
  }

  double get height => offsets.last;
  double y(int row) => offsets[row];
}

class _CourseBlock {
  final List<_TimeCourse> courses;
  final int day;
  final int startRow;
  int endRow;
  _TimeCourse lastMergedCourse;

  _CourseBlock(_TimeCourse course)
    : courses = [course],
      lastMergedCourse = course,
      day = course.item.date.weekday,
      startRow = course.startRow,
      endRow = course.endRow;
}

List<_CourseBlock> _blocks(List<_TimeCourse> courses) {
  final sorted = [...courses]
    ..sort((a, b) {
      final day = a.item.date.weekday.compareTo(b.item.date.weekday);
      return day == 0 ? a.startRow.compareTo(b.startRow) : day;
    });
  final result = <_CourseBlock>[];
  for (final course in sorted) {
    if (result.isNotEmpty && result.last.day == course.item.date.weekday) {
      final touches = course.startRow <= result.last.endRow;
      final overlaps = course.startRow < result.last.endRow;
      final sameSession =
          result.last.courses.length == 1 &&
          touches &&
          _sameSession(result.last.lastMergedCourse, course);
      if (sameSession) {
        if (course.item.end!.isAfter(result.last.lastMergedCourse.item.end!)) {
          result.last.lastMergedCourse = course;
        }
        result.last.endRow = math.max(result.last.endRow, course.endRow);
        continue;
      }
      if (overlaps) {
        result.last.courses.add(course);
        result.last.endRow = math.max(result.last.endRow, course.endRow);
        continue;
      }
    }
    result.add(_CourseBlock(course));
  }
  return result;
}

double _courseTextHeight(
  Course course,
  double textWidth,
  BuildContext context,
) =>
    _textHeight(_courseName(course), _courseNameStyle, textWidth, context) +
    2 +
    _textHeight(_courseRoom(course), _courseRoomStyle, textWidth, context);

double _textHeight(
  String text,
  TextStyle style,
  double width,
  BuildContext context,
) {
  // Match the Text inside the card's Material. Font and letter spacing
  // can change the number of lines in a narrow day column.
  final effective = Theme.of(context).textTheme.bodyMedium!.merge(style);
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: MediaQuery.boldTextOf(context)
          ? effective.copyWith(fontWeight: FontWeight.bold)
          : effective,
    ),
    textDirection: Directionality.of(context),
    locale: Localizations.maybeLocaleOf(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: null,
  )..layout(maxWidth: math.max(1, width));
  final height = painter.height;
  painter.dispose();
  return height;
}

bool _sameSession(_TimeCourse a, _TimeCourse b) {
  // Adjacent display rows do not establish continuity for named time bands
  // or source section numbers. Only known clocks can join separate rows.
  final start = a.item.start, end = a.item.end, nextStart = b.item.start;
  if (start == null || end == null || nextStart == null || b.item.end == null) {
    return false;
  }
  if (nextStart.isBefore(start) ||
      nextStart.isAfter(end.add(const Duration(minutes: 5)))) {
    return false;
  }
  if (!PersonalSchedule.sameDay(a.item.date, b.item.date)) return false;
  final left = a.item.course;
  final right = b.item.course;
  // Renaming one arrangement keeps its original courseId. Compare the
  // current course and section before folding consecutive periods together.
  final name = (left.name ?? '').trim();
  if (name.isEmpty || name != right.name?.trim()) return false;
  final leftFacts = SavedCourseFacts.fromCourse(left);
  final rightFacts = SavedCourseFacts.fromCourse(right);
  return leftFacts.courseCode == rightFacts.courseCode &&
      leftFacts.section == rightFacts.section &&
      leftFacts.teacher == rightFacts.teacher &&
      leftFacts.classroom == rightFacts.classroom;
}

class _WeekGridPainter extends CustomPainter {
  final _TimeAxis axis;
  final Color lineColor;
  final int today;
  final Color todayColor;
  const _WeekGridPainter({
    required this.axis,
    required this.lineColor,
    required this.today,
    required this.todayColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final dayWidth = size.width / 7;
    if (today > 0) {
      canvas.drawRect(
        Rect.fromLTWH((today - 1) * dayWidth, 0, dayWidth, size.height),
        Paint()..color = todayColor,
      );
    }
    final paint = Paint()
      ..color = lineColor
      ..strokeWidth = .6;
    for (var day = 0; day <= 7; day++) {
      canvas.drawLine(
        Offset(day * dayWidth, 0),
        Offset(day * dayWidth, size.height),
        paint,
      );
    }
    for (final y in axis.offsets) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _WeekGridPainter oldDelegate) =>
      oldDelegate.axis != axis ||
      oldDelegate.lineColor != lineColor ||
      oldDelegate.today != today ||
      oldDelegate.todayColor != todayColor;
}
