import 'package:flutter/material.dart';

import '../../Components/ScheduleDesign.dart';
import '../../Models/CourseModel.dart';
import '../../Models/PersonalSchedule.dart';
import '../../Models/ScreenshotSchedule.dart';
import '../../Resources/Constant.dart';
import '../../Utils/CourseWeeks.dart';
import '../../Utils/SavedCourseFacts.dart';
import 'Widgets/ScheduleCourseCard.dart';

typedef CourseSearchSelection = ({Course course, DateTime? date});

/// Search one saved arrangement at a time. A course can meet in different
/// buildings on different weeks, so its matching rows must remain distinct.
class CourseSearchView extends StatefulWidget {
  final PersonalSchedule schedule;
  final DateTime now;
  final bool pendingOnly;
  const CourseSearchView({
    super.key,
    required this.schedule,
    required this.now,
    this.pendingOnly = false,
  });

  @override
  State<CourseSearchView> createState() => _CourseSearchViewState();
}

enum _Filter { all, week, pending, exams }

class _CourseSearchViewState extends State<CourseSearchView> {
  final _query = TextEditingController();
  final _focus = FocusNode();
  final _results = ScrollController();
  var _filter = _Filter.all;
  late final List<_Entry> _entries;

  @override
  void initState() {
    super.initState();
    if (widget.pendingOnly) _filter = _Filter.pending;
    final schedule = widget.schedule;
    final dates = <Course, List<CourseOccurrence>>{};
    for (final item in schedule.occurrences) {
      (dates[item.course] ??= []).add(item);
    }
    final week = schedule.weekAt(widget.now);
    _entries =
        [
          for (final course in schedule.courses)
            _Entry(course, dates[course] ?? const [], widget.now, week),
        ]..sort((a, b) {
          final order = a.rank.compareTo(b.rank);
          if (order != 0) return order;
          final date = a.nextDate?.compareTo(b.nextDate!) ?? 0;
          if (date != 0) return a.rank == 2 ? -date : date;
          return a.title.compareTo(b.title);
        });
  }

  @override
  void dispose() {
    _results.dispose();
    _focus.dispose();
    _query.dispose();
    super.dispose();
  }

  void _updateResults(VoidCallback update) {
    if (_results.hasClients && _results.offset != 0) _results.jumpTo(0);
    setState(update);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final words = _query.text.trim().toLowerCase().split(RegExp(r'\s+'));
    final results = _entries.where((item) {
      if (_filter == _Filter.week && item.thisWeek == null) return false;
      if (_filter == _Filter.pending && item.meeting != null) return false;
      if (_filter == _Filter.exams && item.exam.isEmpty) return false;
      return words.every(item.keywords.contains);
    }).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('搜索课程')),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  child: TextField(
                    controller: _query,
                    focusNode: _focus,
                    autofocus: !widget.pendingOnly,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search_rounded),
                      hintText: '课程、教师、教室或课程代码',
                      suffixIcon: _query.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: '清空搜索',
                              onPressed: () {
                                _updateResults(_query.clear);
                                _focus.requestFocus();
                              },
                              icon: const Icon(Icons.cancel_rounded),
                            ),
                    ),
                    onChanged: (_) => _updateResults(() {}),
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    controller: _results,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                    itemCount: results.isEmpty ? 2 : results.length + 1,
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return scheduleGridScaling(
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 8,
                                children: [
                                  for (final value in _Filter.values.where(
                                    (value) =>
                                        value != _Filter.exams ||
                                        _entries.any(
                                          (item) => item.exam.isNotEmpty,
                                        ),
                                  ))
                                    ChoiceChip(
                                      showCheckmark: false,
                                      label: Text(
                                        const [
                                          '全部',
                                          '本周',
                                          '待安排',
                                          '考试',
                                        ][value.index],
                                      ),
                                      selected: value == _filter,
                                      onSelected: (_) =>
                                          _updateResults(() => _filter = value),
                                    ),
                                ],
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                child: Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    '${widget.schedule.name} · ${results.length} 条安排',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }
                      if (results.isEmpty) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 28),
                          child: Column(
                            children: [
                              Icon(
                                Icons.search_off_rounded,
                                color: colors.primary,
                                size: 38,
                              ),
                              const SizedBox(height: 12),
                              const Text('没有匹配的课程'),
                              TextButton(
                                onPressed: () => _updateResults(() {
                                  _query.clear();
                                  _filter = _Filter.all;
                                }),
                                child: const Text('查看全部安排'),
                              ),
                            ],
                          ),
                        );
                      }
                      final entry = results[index - 1];
                      final item = _filter == _Filter.week
                          ? entry.thisWeek
                          : entry.meeting;
                      return Card(
                        color: regularCourseCardColor(colors),
                        clipBehavior: Clip.antiAlias,
                        margin: const EdgeInsets.only(bottom: 10),
                        child: Semantics(
                          button: true,
                          child: InkWell(
                            onTap: () => Navigator.pop<CourseSearchSelection>(
                              context,
                              (course: entry.course, date: item?.date),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          entry.title,
                                          style: Theme.of(
                                            context,
                                          ).textTheme.titleMedium,
                                        ),
                                      ),
                                      Icon(
                                        Icons.chevron_right_rounded,
                                        size: 20,
                                        color: colors.outline,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    item == null
                                        ? '安排待定'
                                        : '${item.date.month}月${item.date.day}日 ${Constant.WEEK_WITH_BIAS[item.date.weekday]} · ${item.clockRange ?? item.period}',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: item == null
                                          ? colors.primary
                                          : courseAccent(colors, item),
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    entry.information,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                  if (entry.exam.isNotEmpty) ...[
                                    const SizedBox(height: 6),
                                    Text(
                                      '考试 · ${entry.exam}',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodyMedium,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Entry {
  final Course course;
  late final String title, information, keywords, exam;
  CourseOccurrence? meeting, thisWeek;
  late final int rank;
  DateTime? get nextDate => meeting?.start ?? meeting?.date;

  _Entry(this.course, List<CourseOccurrence> items, DateTime now, int week) {
    final facts = SavedCourseFacts.fromCourse(course);
    title = course.name ?? '未命名课程';
    information = [
      facts.classroomLabel,
      if (facts.teacher != null) facts.teacher!,
      if (facts.courseCode != null) facts.courseCode!,
      ScreenshotSchedule.formatWeeks(CourseWeeks.forCourse(course)),
    ].join(' · ');
    exam = [course.testTime, course.testLocation]
        .whereType<String>()
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .join(' · ');
    keywords = [
      title,
      information,
      facts.section,
      course.info,
      course.link,
      if (exam.isNotEmpty) '考试 $exam',
    ].whereType<String>().join(' ').toLowerCase();
    final today = PersonalSchedule.day(now);
    for (final item in items) {
      if (item.week == week) thisWeek = item;
      if (item.end?.isAfter(now) ?? !item.date.isBefore(today)) {
        meeting ??= item;
      }
    }
    rank = meeting != null
        ? 0
        : items.isEmpty
        ? 1
        : 2;
    if (items.isNotEmpty) meeting ??= items.last;
  }
}
