import 'dart:convert';
import 'package:flutter/material.dart';
import '../../Models/CourseModel.dart';
import '../../Models/PersonalSchedule.dart';
import '../../Models/ScreenshotSchedule.dart';
import '../../Resources/Constant.dart';
import '../../Utils/ClassTimeUtil.dart';
import '../../Utils/CourseWeekSelection.dart';
import '../../Utils/CourseWeeks.dart';

class AddCoursePresenter {
  Future<bool> addCourse(
    BuildContext context,
    PersonalSchedule schedule,
    String name,
    String teacher,
    String info,
    Map node, {
    String link = '',
    String testTime = '',
    String testLocation = '',
  }) async {
    final weeks = CourseWeekSelection.weeks(node);
    if (weeks.isEmpty || schedule.tableId <= 0) return false;
    final room = (node['classroom'] as String).trim();
    final course = Course(
      schedule.tableId,
      name,
      jsonEncode(weeks),
      node['weekTime'] + 1,
      node['startTime'] + 1,
      node['endTime'] - node['startTime'],
      Constant.ADD_MANUALLY,
      classroom: room.isEmpty ? null : room,
      teacher: teacher.isEmpty ? null : teacher,
      link: link.isEmpty ? null : link,
      testTime: testTime.isEmpty ? null : testTime,
      testLocation: testLocation.isEmpty ? null : testLocation,
      info: info,
    );
    return saveCourse(
      context,
      schedule,
      course,
      startClock: node['startClock'],
      endClock: node['endClock'],
    );
  }

  /// A conflict is advisory. Labs and elective classes can intentionally
  /// share a time. Adjacent sessions and unconfirmed clocks never conflict.
  static Future<bool> saveCourse(
    BuildContext context,
    PersonalSchedule schedule,
    Course course, {
    String? startClock,
    String? endClock,
    bool checkConflicts = true,
    SessionChange? replace,
  }) async {
    final selected = startClock != null && endClock != null
        ? '$startClock–$endClock'
        : ClassTimeUtil.clockRange(
            schedule.periods,
            course.startTime ?? 0,
            course.timeCount ?? 0,
          );
    if (checkConflicts && selected != null && (course.weekTime ?? 0) > 0) {
      final clocks = selected.split('–');
      final weeks = CourseWeeks.forCourse(course).toSet();
      final conflicts = <Course, List<int>>{};
      for (final item in schedule.occurrences) {
        if (course.id != null && item.course.id == course.id) continue;
        if (replace != null &&
            item.course.id == replace.source.id &&
            item.week == replace.week) {
          continue;
        }
        if (item.date.weekday != course.weekTime ||
            !weeks.contains(item.week)) {
          continue;
        }
        final other = item.clockRange?.split('–');
        if (other == null ||
            other.first.compareTo(clocks.last) >= 0 ||
            clocks.first.compareTo(other.last) >= 0) {
          continue;
        }
        (conflicts[item.course] ??= []).add(item.week);
      }
      if (conflicts.isNotEmpty) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            scrollable: true,
            title: const Text('上课时间有重叠'),
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${Constant.WEEK_WITH_BIAS[course.weekTime!]} $selected 与以下课程重叠。继续保存会保留两边的安排。',
                ),
                for (final entry in conflicts.entries) ...[
                  const SizedBox(height: 14),
                  Text(
                    entry.key.name ?? '未命名课程',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(
                    '${ScreenshotSchedule.formatWeeks(entry.value)} · ${ClassTimeUtil.clockRange(schedule.periods, entry.key.startTime!, entry.key.timeCount ?? 0)}',
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('返回调整'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text('仍然保存'),
              ),
            ],
          ),
        );
        if (!context.mounted || confirmed != true) return false;
      }
    }
    await CourseProvider().saveArrangement(
      course,
      startClock: startClock,
      endClock: endClock,
      replace: replace,
    );
    return true;
  }
}
