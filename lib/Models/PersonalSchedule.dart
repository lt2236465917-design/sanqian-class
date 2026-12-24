import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'CourseModel.dart';
import 'CourseTableModel.dart';
import '../Utils/ClassTimeUtil.dart';
import '../Utils/CourseWeeks.dart';
import '../Resources/Config.dart';

class CourseOccurrence {
  final Course course;
  final DateTime date;
  final int week;
  final String period;
  final String? clockRange;
  final DateTime? start;
  final DateTime? end;

  CourseOccurrence(
    this.course,
    this.date,
    this.week,
    this.period,
    this.clockRange,
    this.start,
    this.end,
  );

  bool isOngoing(DateTime now) =>
      start != null &&
      end != null &&
      !now.isBefore(start!) &&
      now.isBefore(end!);
}

class PersonalSchedule {
  final int tableId;
  final String name;
  final DateTime firstMonday;
  final List<Map> periods;
  final List<Course> courses;

  PersonalSchedule({
    required this.tableId,
    required this.name,
    required this.firstMonday,
    required this.periods,
    required this.courses,
  });

  // Sharing a timetable should not copy the owner's import history, account
  // bindings or deleted rows into the recipient's independent timetable.
  String exportTableData() => jsonEncode({
    'semester_start_monday': firstMonday.toIso8601String().split('T').first,
    'class_time_list': CourseTable.portablePeriods(periods),
  });

  static DateTime day(DateTime value) =>
      DateTime(value.year, value.month, value.day);
  static bool sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  int weekAt(DateTime value) {
    final date = DateTime.utc(value.year, value.month, value.day);
    final first = DateTime.utc(
      firstMonday.year,
      firstMonday.month,
      firstMonday.day,
    );
    return (date.difference(first).inDays / 7).floor() + 1;
  }

  DateTime dateFor(int week, int weekday) => DateTime(
    firstMonday.year,
    firstMonday.month,
    firstMonday.day + (week - 1) * 7 + weekday - 1,
  );

  // A schedule is a snapshot. Editors work on detached rows and reload after
  // a successful write. All views and native exports share the same expansion.
  late final List<Course> pending = List.unmodifiable(
    courses.where(
      (c) =>
          c.weekTime == null ||
          c.weekTime! < 1 ||
          c.weekTime! > 7 ||
          _weeks(c).isEmpty ||
          !_hasTimeSlot(c),
    ),
  );

  bool _hasTimeSlot(Course course) {
    final slot = course.startTime ?? 0, count = course.timeCount ?? 0;
    return slot >= 1 && count >= 0 && slot + count <= periods.length;
  }

  late final int pendingCourseCount = pending
      .map((course) {
        try {
          final metadata = jsonDecode(
            course.data ?? '{}',
          )['schedule_import_row'];
          if (metadata is Map && metadata['identity'] != null) {
            return jsonEncode([metadata['source_key'], metadata['identity']]);
          }
        } catch (_) {
          /* Legacy/manual rows have no import identity. */
        }
        if (course.courseId != null) {
          return jsonEncode([
            course.courseId,
            course.name,
            course.classNumber,
            course.teacher,
          ]);
        }
        return 'row:${course.id ?? identityHashCode(course)}';
      })
      .toSet()
      .length;

  static List<int> _weeks(Course course) => CourseWeeks.forCourse(course);

  late final int lastWeek = courses.fold(Config.MAX_WEEKS, (last, course) {
    final weeks = _weeks(course);
    return weeks.isNotEmpty && weeks.last > last ? weeks.last : last;
  });

  late final List<CourseOccurrence> occurrences = _expand();
  late final _byDay = _index((item) => item.date);
  late final _byWeek = _index((item) => item.week);

  Map<K, List<CourseOccurrence>> _index<K>(K Function(CourseOccurrence) key) {
    final result = <K, List<CourseOccurrence>>{};
    for (final item in occurrences) {
      (result[key(item)] ??= []).add(item);
    }
    return result.map((k, rows) => MapEntry(k, List.unmodifiable(rows)));
  }

  List<CourseOccurrence> _expand() {
    final result = <CourseOccurrence>[];
    for (final course in courses) {
      final weekday = course.weekTime ?? 0;
      if (weekday < 1 || weekday > 7 || !_hasTimeSlot(course)) continue;
      final slot = course.startTime ?? 0;
      final count = course.timeCount ?? 0;
      final range = ClassTimeUtil.clockRange(periods, slot, count);
      final label = ClassTimeUtil.rangeLabel(periods, slot, count) ?? '时间待定';
      final times = range?.split('–');
      DateTime at(DateTime date, String clock) => DateTime(
        date.year,
        date.month,
        date.day,
        int.parse(clock.substring(0, 2)),
        int.parse(clock.substring(3)),
      );
      for (final week in _weeks(course)) {
        final date = dateFor(week, weekday);
        result.add(
          CourseOccurrence(
            course,
            date,
            week,
            label,
            range,
            times == null ? null : at(date, times.first),
            times == null ? null : at(date, times.last),
          ),
        );
      }
    }
    result.sort((a, b) {
      final dateOrder = a.date.compareTo(b.date);
      if (dateOrder != 0) return dateOrder;
      // Custom times can be appended after older slots. Storage order is
      // independent of clock order. Undated clocks keep their period order.
      if (a.start == null && b.start != null) return 1;
      if (a.start != null && b.start == null) return -1;
      final timeOrder = a.start?.compareTo(b.start!) ?? 0;
      if (timeOrder != 0) return timeOrder;
      final slotOrder = (a.course.startTime ?? 0).compareTo(
        b.course.startTime ?? 0,
      );
      if (slotOrder != 0) return slotOrder;
      return (a.course.name ?? '').compareTo(b.course.name ?? '');
    });
    return List.unmodifiable(result);
  }

  List<CourseOccurrence> onDay(DateTime date) => _byDay[day(date)] ?? const [];

  List<CourseOccurrence> inWeek(int week) => _byWeek[week] ?? const [];

  Iterable<CourseOccurrence> conflictsFor(CourseOccurrence item) {
    if (item.start == null || item.end == null) return const [];
    return onDay(item.date).where(
      (other) =>
          !identical(item, other) &&
          other.start != null &&
          other.end != null &&
          other.start!.isBefore(item.end!) &&
          item.start!.isBefore(other.end!),
    );
  }

  bool overlaps(CourseOccurrence item) => conflictsFor(item).isNotEmpty;

  CourseOccurrence? nextConfirmed(DateTime now) {
    for (final item in occurrences) {
      if (item.start != null && item.end?.isAfter(now) == true) return item;
    }
    return null;
  }

  CourseOccurrence? next(DateTime now) {
    for (final course in occurrences) {
      if (course.end != null
          ? course.end!.isAfter(now)
          : !course.date.isBefore(day(now))) {
        return course;
      }
    }
    return null;
  }
}

Future<PersonalSchedule> loadPersonalSchedule({int? tableId}) async {
  final preferences = await SharedPreferences.getInstance();
  final provider = CourseTableProvider();
  var id = tableId ?? preferences.getInt('tableId') ?? 0;
  var table = await provider.getCourseTable(id);
  if (table == null) {
    if (tableId != null) throw StateError('table_missing');
    final tables = await provider.getAllCourseTable();
    if (tables.isNotEmpty) {
      id = tables.first['id'] as int;
      table = await provider.getCourseTable(id);
      await preferences.setInt('tableId', id);
    }
  }
  final settings = table?.readableSettings ?? {};
  final monday = settings['semester_start_monday']?.toString() ?? '';
  final now = ClassTimeUtil.schoolNow();
  final reference =
      DateTime.tryParse(preferences.getString('lastWeekMonday') ?? '') ??
      DateTime(now.year, now.month, now.day - now.weekday + 1);
  final first =
      DateTime.tryParse(monday) ??
      DateTime(
        reference.year,
        reference.month,
        reference.day - ((preferences.getInt('weekIndex') ?? 1) - 1) * 7,
      );
  return PersonalSchedule(
    tableId: id,
    name: table?.name ?? '我的课表',
    firstMonday: first,
    periods: CourseTable.periodsFrom(settings),
    courses: (await CourseProvider().getAllCourses(
      id,
    )).map((row) => Course.fromMap(row)).toList(),
  );
}
