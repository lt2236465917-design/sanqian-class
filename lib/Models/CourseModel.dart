import 'dart:convert';
import 'CourseTableModel.dart' show CourseTable;
import '../Utils/ClassTimeUtil.dart';
import '../Utils/CourseWeeks.dart';
import 'package:sqflite/sqflite.dart';
import '../Resources/Colors.dart';
import './Db/DbHelper.dart';

const String tableName = DbHelper.COURSE_TABLE_NAME;
const String columnId = DbHelper.COURSE_COLUMN_ID;
const String columnName = DbHelper.COURSE_COLUMN_NAME;
const String columnTableId = DbHelper.COURSE_COLUMN_COURSETABLEID;
const String columnClassroom = DbHelper.COURSE_COLUMN_CLASS_ROOM;
const String columnClassNumber = DbHelper.COURSE_COLUMN_CLASS_NUMBER;
const String columnTeacher = DbHelper.COURSE_COLUMN_TEACHER;
const String columnTestTime = DbHelper.COURSE_COLUMN_TEST_TIME;
const String columnTestLocation = DbHelper.COURSE_COLUMN_TEST_LOCATION;
const String columnLink = DbHelper.COURSE_COLUMN_INFO_LINK;
const String columnInfo = DbHelper.COURSE_COLUMN_INFO;
const String columnWeeks = DbHelper.COURSE_COLUMN_WEEKS;
const String columnWeekTime = DbHelper.COURSE_COLUMN_WEEK_TIME;
const String columnStartTime = DbHelper.COURSE_COLUMN_START_TIME;
const String columnTimeCount = DbHelper.COURSE_COLUMN_TIME_COUNT;
const String columnImportType = DbHelper.COURSE_COLUMN_IMPORT_TYPE;
const String columnColor = DbHelper.COURSE_COLUMN_COLOR;
const String columnCourseId = DbHelper.COURSE_COLUMN_COURSE_ID;

class Course {
  int? id;
  String? name;
  int? tableId;

  String? classroom;
  String? classNumber;
  String? teacher;
  String? testTime;
  String? testLocation;
  String? link;
  String? info;
  String? data;

  String? weeks; //哪些周会上这个课
  int? weekTime; //星期几
  int? startTime;
  int? timeCount;
  int? importType;
  String? color;
  int? courseId;

  Course(
    this.tableId,
    this.name,
    this.weeks,
    this.weekTime,
    this.startTime,
    this.timeCount,
    this.importType, {
    this.id,
    this.classroom,
    this.classNumber,
    this.teacher,
    this.testTime,
    this.testLocation,
    this.link,
    this.color,
    this.courseId,
    this.info,
    this.data,
  });

  Map<String, dynamic> toMap() {
    var map = <String, dynamic>{
      columnId: id,
      columnName: name,
      columnTableId: tableId,
      columnWeeks: weeks,
      columnWeekTime: weekTime,
      columnStartTime: startTime,
      columnTimeCount: timeCount,
      columnImportType: importType,
      columnColor: color,
      columnClassroom: classroom,
      columnClassNumber: classNumber,
      columnTeacher: teacher,
      columnTestTime: testTime,
      columnTestLocation: testLocation,
      columnLink: link,
      columnCourseId: courseId,
      columnInfo: info,
      if (data != null) DbHelper.COURSE_COLUMN_DATA: data,
    };
    return map;
  }

  Course.fromMap(Map<String, dynamic> map) {
    id = map[columnId];
    name = map[columnName];
    tableId = map[columnTableId];

    classroom = map[columnClassroom];
    classNumber = map[columnClassNumber];
    teacher = map[columnTeacher];
    testTime = map[columnTestTime];
    testLocation = map[columnTestLocation];
    link = map[columnLink];
    info = map[columnInfo];
    data = map[DbHelper.COURSE_COLUMN_DATA];

    weeks = map[columnWeeks].toString();
    weekTime = map[columnWeekTime];
    startTime = map[columnStartTime];
    timeCount = map[columnTimeCount];
    importType = map[columnImportType];
    color = map[columnColor];
    courseId = map[columnCourseId];
  }

  String? getColor(List colorPool) {
    final rawColor = color?.trim();
    if (rawColor != null && rawColor.isNotEmpty) {
      final normalized = rawColor.startsWith('#')
          ? rawColor.substring(1)
          : rawColor;
      final isValidHex = RegExp(
        r'^[0-9A-Fa-f]{6}([0-9A-Fa-f]{2})?$',
      ).hasMatch(normalized);
      if (isValidHex) {
        return rawColor.startsWith('#') ? rawColor : '#$rawColor';
      }
    }
    if (courseId == null || colorPool.isEmpty) {
      return colorList.first;
    }
    return colorList[colorPool[courseId! % colorPool.length] as int];
  }
}

typedef SessionChange = ({Course source, int week});

class CourseProvider {
  Database? db;
  DbHelper dbHelper = DbHelper();

  Future open() async {
    db = await dbHelper.open();
  }

  Future close() async => db!.close();

  Future<Course> insert(Course course) async {
    await open();
    course.courseId ??= await getCourseId(course);
    //    print(course.toMap());
    course.id = await db!.insert(tableName, course.toMap());
    //    await close();
    return course;
  }

  /// A free time selected on the minute wheels must survive a round trip
  /// through the period-based database, the calendar and a shared timetable.
  /// Only append slots. Renumbering existing ones would move other classes.
  Future<void> saveArrangement(
    Course course, {
    String? startClock,
    String? endClock,
    SessionChange? replace,
  }) async {
    if (replace == null &&
        course.id != null &&
        startClock == null &&
        endClock == null) {
      if (await update(course) != 1) throw StateError('course_missing');
      return;
    }
    await open();
    final saved = await db!.transaction((txn) async {
      final rows = await txn.query(
        DbHelper.COURSETABLE_TABLE_NAME,
        where: 'id = ?',
        whereArgs: [course.tableId],
      );
      final table = CourseTable.fromMap(rows.single);
      final row = course.toMap();
      if (replace != null) {
        if (course.id != null ||
            course.tableId != replace.source.tableId ||
            CourseWeeks.forCourse(course).length != 1) {
          throw StateError('invalid_session_change');
        }
        // A one-off move, its exact time slot and the original recurrence
        // change must either all commit or all roll back.
        await _excludeWeek(txn, replace);
      }
      if (startClock != null || endClock != null) {
        final slot = {'start': startClock, 'end': endClock};
        if (!ClassTimeUtil.hasClockTimes([slot])) {
          throw const FormatException('invalid_clock');
        }
        final settings = table.settings;
        final periods = CourseTable.periodsFrom(settings);
        final start = course.startTime ?? 0;
        final count = course.timeCount ?? 0;
        final match = periods.indexWhere(
          (p) => p['start'] == startClock && p['end'] == endClock,
        );
        if (match >= 0) {
          row[columnStartTime] = match + 1;
          row[columnTimeCount] = 0;
        } else if (ClassTimeUtil.clockRange(periods, start, count) !=
                '$startClock–$endClock' ||
            periods
                .sublist(start - 1, start + count)
                .any((p) => p['manual_clock'] == true)) {
          // Manually appended clocks are independent ranges. Only ordinary
          // teaching periods may form a multi-period span for a new time.
          settings['class_time_list'] = [
            ...periods,
            {...slot, 'manual_clock': true},
          ];
          await txn.update(
            DbHelper.COURSETABLE_TABLE_NAME,
            {'data': jsonEncode(settings)},
            where: 'id = ?',
            whereArgs: [course.tableId],
          );
          row[columnStartTime] = periods.length + 1;
          row[columnTimeCount] = 0;
        }
      }
      if (course.id == null) {
        row[columnCourseId] = course.courseId ?? await getCourseId(course, txn);
        row[columnId] = await txn.insert(tableName, row);
      } else {
        final count = await txn.update(
          tableName,
          row,
          where: 'id = ? AND tableid = ?',
          whereArgs: [course.id, course.tableId],
        );
        if (count != 1) throw StateError('course_missing');
      }
      return row;
    });
    course.id = saved[columnId];
    course.courseId = saved[columnCourseId];
    course.startTime = saved[columnStartTime];
    course.timeCount = saved[columnTimeCount];
  }

  Future<void> skipSession(SessionChange change) async {
    await open();
    await db!.transaction((txn) => _excludeWeek(txn, change));
  }

  Future<void> _excludeWeek(Transaction txn, SessionChange change) async {
    final source = change.source;
    final weeks = CourseWeeks.forCourse(source).toList();
    if (source.id == null || !weeks.remove(change.week) || weeks.isEmpty) {
      throw StateError('invalid_session_change');
    }
    const predicate = '$columnId = ? AND $columnTableId = ?';
    final ids = [source.id, source.tableId];
    final rows = await txn.query(tableName, where: predicate, whereArgs: ids);
    if (rows.length != 1 ||
        source.toMap().entries.any((e) => rows.single[e.key] != e.value)) {
      throw StateError('course_changed');
    }
    final count = await txn.update(
      tableName,
      {columnWeeks: jsonEncode(weeks)},
      where: predicate,
      whereArgs: ids,
    );
    if (count != 1) throw StateError('course_missing');
  }

  Future<Course?> getCourse(int id) async {
    await open();
    List<Map<String, dynamic>> maps = await db!.query(
      tableName,
      columns: [columnId, columnName],
      where: '$columnId = ?',
      whereArgs: [id],
    );
    //    await close();
    if (maps.isNotEmpty) {
      return Course.fromMap(maps.first);
    }
    return null;
  }

  Future<List> getAllCourses(int tableId) async {
    await open();
    List<Map> rst = await db!.query(
      tableName,
      //        columns: [columnId, columnName],
      where: '$columnTableId = ?',
      whereArgs: [tableId],
    );
    //    await close();
    return rst.toList();
  }

  Future<int> getCourseNum() async {
    await open();
    List<Map> rst = await db!.query(tableName);
    return rst.length;
  }

  Future<int> delete(int id) async {
    await open();
    int rst = await db!.delete(
      tableName,
      where: '$columnId = ?',
      whereArgs: [id],
    );
    //    await close();
    return rst;
  }

  Future<int> deleteByTable(int id) async {
    await open();
    int rst = await db!.delete(
      tableName,
      where: '$columnTableId = ?',
      whereArgs: [id],
    );
    //    await close();
    return rst;
  }

  Future<int> update(Course course) async {
    await open();
    int rst = await db!.update(
      tableName,
      course.toMap(),
      where: '$columnId = ?',
      whereArgs: [course.id],
    );
    //    await close();
    return rst;
  }

  Future<bool> checkHasClassByName(int tableId, String name) async {
    await open();
    List<Map> rst = await db!.query(
      tableName,
      where: '$columnTableId = ? and $columnName = ?',
      whereArgs: [tableId, name],
    );
    return rst.isNotEmpty;
  }

  Future<int> getCourseId(
    Course course, [
    DatabaseExecutor? transaction,
  ]) async {
    final executor = transaction ?? db!;
    final rows = await executor.query(
      tableName,
      columns: [columnCourseId],
      where:
          '$columnName = ? AND $columnTableId = ? AND $columnCourseId IS NOT NULL',
      whereArgs: [course.name, course.tableId],
      limit: 1,
    );
    if (rows.isNotEmpty) return rows.first[columnCourseId] as int;
    final max = await executor.rawQuery(
      'SELECT MAX($columnCourseId) AS value FROM $tableName',
    );
    return (max.first['value'] as int? ?? -1) + 1;
  }
}
