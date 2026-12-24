import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import '../Resources/Constant.dart';
import './Db/DbHelper.dart';

const String tableName = DbHelper.COURSETABLE_TABLE_NAME;
const String columnId = DbHelper.COURSETABLE_COLUMN_ID;
const String columnName = DbHelper.COURSETABLE_COLUMN_NAME;
const String columnData = DbHelper.COURSETABLE_COLUMN_DATA;

class CourseTable {
  int? id;
  String? name;
  String? data;

  //  CourseTable(id, name){
  //    this.id = id;
  //    this.name = name;
  //  };
  CourseTable(this.name, {this.data = ''});

  Map<String, dynamic> get settings {
    if ((data ?? '').trim().isEmpty) return {};
    final decoded = jsonDecode(data!);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('invalid_table_data');
    }
    return decoded;
  }

  static List<Map> periodsFrom(Map settings) {
    final slots = settings['class_time_list'];
    if (slots == null) return Constant.CLASS_TIME_LIST;
    if (slots is! List || slots.any((item) => item is! Map)) {
      throw const FormatException('invalid_class_time_list');
    }
    return List<Map>.from(slots);
  }

  /// A shared timetable contains the time axis only, including original
  /// section labels. Never transfer account, source or reconciliation data.
  static List<Map<String, dynamic>> portablePeriods(List<Map> periods) => [
    for (final slot in periods)
      {
        for (final key in const ['start', 'end', 'label'])
          if (slot[key] is String) key: slot[key],
        for (final key in const ['source_period', 'source_period_count'])
          if (slot[key] is int) key: slot[key],
        if (const [
          'label',
          'period',
          'clock',
        ].contains(slot['import_time_kind']))
          'import_time_kind': slot['import_time_kind'],
        if (slot['manual_clock'] == true) 'manual_clock': true,
      },
  ];

  // Retain the historical fallback for reading older tables, but never
  // overwrite malformed metadata with defaults during an edit.
  Map<String, dynamic> get readableSettings {
    try {
      return settings;
    } on FormatException {
      return {};
    }
  }

  Map<String, dynamic> toMap() {
    var map = <String, dynamic>{columnName: name, columnData: data};
    if (id != null) {
      map[columnId] = id;
      map[columnData] = data;
    }
    return map;
  }

  CourseTable.fromMap(Map<String, dynamic> map) {
    id = map[columnId];
    name = map[columnName];
    data = map[columnData];
  }
}

class CourseTableProvider {
  Database? db;
  DbHelper dbHelper = DbHelper();

  Future open() async {
    db = await dbHelper.open();
  }

  Future close() async => db!.close();

  Future<CourseTable> insert(CourseTable courseTable) async {
    await open();
    courseTable.id = await db!.insert(tableName, courseTable.toMap());
    //    await close();
    return courseTable;
  }

  Future<CourseTable?> getCourseTable(int id) async {
    await open();
    List<Map<String, dynamic>> maps = await db!.query(
      tableName,
      columns: [columnId, columnName, columnData],
      where: '$columnId = ?',
      whereArgs: [id],
    );
    if (maps.isNotEmpty) {
      return CourseTable.fromMap(maps.first);
    }
    //    await close();
    return null;
  }

  Future<List> getAllCourseTable() async {
    await open();
    List<Map> rst = await db!.query(tableName, columns: [columnId, columnName]);
    //    await close();
    return rst.toList();
  }

  /// Keep empty terms visible without loading every course or import snapshot.
  Future<List<Map<String, dynamic>>> tableSummaries() async {
    await open();
    return db!.rawQuery('''
      SELECT t.$columnId, t.$columnName,
             COUNT(c.${DbHelper.COURSE_COLUMN_ID}) AS arrangement_count
      FROM $tableName t
      LEFT JOIN ${DbHelper.COURSE_TABLE_NAME} c
        ON c.${DbHelper.COURSE_COLUMN_COURSETABLEID} = t.$columnId
      GROUP BY t.$columnId, t.$columnName
      ORDER BY t.$columnId
    ''');
  }

  Future<List<Map>> getClassTimeList(int id) async {
    final table = await getCourseTable(id);
    return CourseTable.periodsFrom(table?.readableSettings ?? {});
  }

  Future<String> getSemesterStartMonday(int id) async {
    final table = await getCourseTable(id);
    return table?.readableSettings['semester_start_monday']?.toString() ?? '';
  }

  Future<void> setSemesterStart(int id, DateTime monday) async {
    if (monday.weekday != DateTime.monday) throw ArgumentError.value(monday);
    await open();
    await db!.transaction((txn) async {
      final rows = await txn.query(tableName, where: 'id = ?', whereArgs: [id]);
      final data = CourseTable.fromMap(rows.single).settings;
      data['semester_start_monday'] = monday.toIso8601String().split('T').first;
      await txn.update(
        tableName,
        {columnData: jsonEncode(data)},
        where: 'id = ?',
        whereArgs: [id],
      );
    });
  }

  Future<int> delete(int id) async {
    await open();
    return db!.transaction((txn) async {
      await txn.delete(
        DbHelper.COURSE_TABLE_NAME,
        where: 'tableid = ?',
        whereArgs: [id],
      );
      return txn.delete(tableName, where: '$columnId = ?', whereArgs: [id]);
    });
  }

  Future<int> update(CourseTable courseTable) async {
    await open();
    int rst = await db!.update(
      tableName,
      courseTable.toMap(),
      where: '$columnId = ?',
      whereArgs: [courseTable.id],
    );
    //    await close();
    return rst;
  }

  Future<void> rename(int id, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw ArgumentError('课表名称不能为空');
    await open();
    final changed = await db!.update(
      tableName,
      {columnName: trimmed},
      where: '$columnId = ?',
      whereArgs: [id],
    );
    if (changed != 1) throw StateError('课表已不存在，请重新读取');
  }
}
