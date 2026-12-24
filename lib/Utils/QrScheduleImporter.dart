import 'dart:convert';

import '../Models/CourseTableModel.dart';
import '../Models/CourseModel.dart' show Course;
import '../Models/Db/DbHelper.dart';
import '../Pages/Share/qr_payload_codec.dart';
import 'ClassTimeUtil.dart';
import 'CourseWeeks.dart';

/// A QR import is always an independent table. Validate before confirming,
/// and save the very same rows that were shown in the preview.
class QrScheduleImporter {
  final String name;
  final String? firstMonday;
  final List<Map<String, dynamic>> _periods;
  final List<Map<String, dynamic>> _rows;
  int get count => _rows.length;
  Iterable<String> get courseNames =>
      _rows.map((row) => row['name'] as String).toSet();

  QrScheduleImporter._(this.name, this.firstMonday, this._periods, this._rows);

  factory QrScheduleImporter.preview(Map<String, dynamic> payload) {
    final table = payload['table'];
    final courses = payload['courses'];
    if (table is! Map || courses is! List || courses.isEmpty) {
      throw const FormatException('invalid_payload_fields');
    }
    final name = (table['name'] ?? '').toString().trim();
    if (name.isEmpty) throw const FormatException('missing_table_name');
    final settings = CourseTable(
      name,
      data: (table['data'] ?? '').toString(),
    ).settings;
    String? monday;
    final rawDate = settings['semester_start_monday']?.toString().trim() ?? '';
    if (rawDate.isNotEmpty) {
      final parsed = DateTime.tryParse(rawDate);
      if (parsed == null ||
          parsed.weekday != DateTime.monday ||
          parsed.year < 1 ||
          parsed.year > 9999 ||
          parsed.toIso8601String().split('T').first !=
              rawDate.split('T').first) {
        throw const FormatException('invalid_semester_start');
      }
      monday = rawDate.split('T').first;
    }

    final periods = CourseTable.portablePeriods(
      CourseTable.periodsFrom(settings),
    );
    for (final slot in periods) {
      final named =
          (slot['start'] ?? '') == '' &&
          (slot['end'] ?? '') == '' &&
          (slot['label'] ?? '').toString().trim().isNotEmpty;
      if (!named && !ClassTimeUtil.hasClockTimes([slot])) {
        throw const FormatException('invalid_class_time_list');
      }
    }
    final rows = <Map<String, dynamic>>[];
    for (final course in courses) {
      if (course is! Map ||
          course['name'] is! String ||
          (course['name'] as String).trim().isEmpty) {
        throw const FormatException('invalid_course');
      }
      final row = QrPayloadCodec.payloadCourseToDbMap(
        Map<String, dynamic>.from(course),
        tableId: 0,
      );
      final day = row['week_time'] as int;
      final start = row['start_time'] as int;
      final count = row['time_count'] as int;
      if (day < 0 ||
          day > 7 ||
          start < 0 ||
          count < 0 ||
          start > periods.length ||
          count > periods.length - start ||
          (start == 0 && count != 0)) {
        throw const FormatException('invalid_course_time');
      }
      final weeks = CourseWeeks.forCourse(Course.fromMap(row));
      if (weeks.isEmpty && row['weeks'] != '[]') {
        throw const FormatException('invalid_course_weeks');
      }
      row['weeks'] = jsonEncode(weeks);
      row['name'] = (row['name'] as String).trim();
      rows.add(row);
    }
    return QrScheduleImporter._(name, monday, periods, rows);
  }

  static Future<int> import(Map<String, dynamic> payload) =>
      QrScheduleImporter.preview(payload).save();

  Future<int> save({String? asName}) async {
    final targetName = (asName ?? name).trim();
    if (targetName.isEmpty) throw const FormatException('missing_table_name');
    final db = await DbHelper().open();
    return db.transaction((txn) async {
      final id = await txn.insert(DbHelper.COURSETABLE_TABLE_NAME, {
        'name': targetName,
        'data': jsonEncode({
          if (firstMonday != null) 'semester_start_monday': firstMonday,
          'class_time_list': _periods,
        }),
      });
      final max = await txn.rawQuery(
        'SELECT MAX(course_id) AS value FROM Course',
      );
      var next = (max.first['value'] as int? ?? -1) + 1;
      final courseIds = <String, int>{};
      for (final row in _rows) {
        final identity = jsonEncode([
          row['course_id'],
          row['name'],
          row['class_number'],
          row['teacher'],
        ]);
        await txn.insert(DbHelper.COURSE_TABLE_NAME, {
          ...row,
          'tableid': id,
          'course_id': courseIds.putIfAbsent(identity, () => next++),
        });
      }
      return id;
    });
  }
}
